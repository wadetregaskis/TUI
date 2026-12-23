//  🖥️ TUI — A Terminal UI framework for Swift
//  ImageFileChangesTests.swift
//
//  The image cache tells a file that has changed from the one it decoded:
//  through a symbolic link, and while the file is being decoded.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing
import TUITestProcess

@testable import TUIImage

@Suite("A picture's file that changes")
struct ImageFileChangesTests {
    /// Runs `body` with a folder of its own, removed after.
    private func withFolder(_ body: (URL) throws -> Void) throws {
        let folder = TestFiles.folder.appendingPathComponent("image-changes-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try body(folder)
    }

    /// A picture `side` pixels wide, in a file of a size no other's is.
    private func write(side: Int, to path: String) throws {
        let pixels = Array(repeating: RGBA(r: 200, g: 30, b: 30), count: side * 8)
        var data = RGBAImage(width: side, height: 8, pixels: pixels).pngData()
        // After the file's end, which no decoder reads.
        data.append(Data(repeating: 0, count: side * 200))
        #if canImport(WASILibc)
            let options: Data.WritingOptions = []  // it has no temporary files, which an atomic write needs
        #else
            let options: Data.WritingOptions = .atomic
        #endif
        try data.write(to: URL(fileURLWithPath: path), options: options)
    }

    #if !os(Windows)
        @Test("Behind a symbolic link, the file's change is seen, and so is another file's place in it")
        func throughALink() throws {
            try withFolder { folder in
                let cache = URLImageCache()
                let loader = PlatformImageLoader()
                let plot = folder.appendingPathComponent("plot.png").path
                let other = folder.appendingPathComponent("other.png").path
                let link = folder.appendingPathComponent("latest.png").path
                try write(side: 8, to: plot)
                try write(side: 12, to: other)
                try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: plot)
                #expect(try loader.loadImage(from: link, cache: cache, maxPixelCount: nil).width == 8)
                try write(side: 9, to: plot)
                #expect(try loader.loadImage(from: link, cache: cache, maxPixelCount: nil).width == 9)
                try FileManager.default.removeItem(atPath: link)
                try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: other)
                #expect(try loader.loadImage(from: link, cache: cache, maxPixelCount: nil).width == 12)
            }
        }
    #endif

    #if !canImport(WASILibc)  // no threads to write and decode at once
        /// Which of the two comes first is chance, so a cache that files old
        /// pixels as the new file's is caught in some of many tries, and one that
        /// doesn't never fails.
        @Test("Written while it is decoded, its old pixels are not filed as the new file's")
        func writtenWhileDecoding() throws {
            try withFolder { folder in
                let path = folder.appendingPathComponent("chart.png").path
                let loader = PlatformImageLoader()
                try write(side: 8, to: path)
                for side in 9..<160 {
                    let cache = URLImageCache()
                    DispatchQueue.concurrentPerform(iterations: 2) { index in
                        if index == 0 {
                            _ = try? loader.loadImage(from: path, cache: cache, maxPixelCount: nil)
                        } else {
                            try? write(side: side, to: path)
                        }
                    }
                    let held = try loader.cachedImage(fromFile: path, cache: cache, maxPixelCount: nil)
                    #expect(held == nil || held?.width == side)
                }
            }
        }
    #endif
}
