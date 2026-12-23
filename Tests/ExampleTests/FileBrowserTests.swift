//  🖥️ TUI — A Terminal UI framework for Swift
//  FileBrowserTests.swift
//
//  What the List and Table pages' file browsers list.
//
//  Created by Wade Tregaskis
//  License: MIT

// Only where the package can depend on the app (see Package.swift).
#if canImport(Example)

import Foundation
import Testing

@testable import Example
import TUI
import TUITestProcess

@Suite("The file browsers' entries")
struct FileBrowserTests {
    /// `URL.deletingLastPathComponent()` answers "/.." for "/", so the way up
    /// never ended.
    @Test("There is no way up from the root, and one from anywhere else")
    func root() {
        let root = URL(fileURLWithPath: "/")
        #expect(!FileBrowser.entries(at: root).contains { $0.isParent })
        #expect(FileBrowser.entries(at: TestFiles.folder).first?.isParent == true)
    }

    /// Not on Windows, where making a link takes a privilege.
    #if !os(Windows)
        @Test("A link to a folder is a folder, and opens; a link to a file is a file")
        func links() throws {
            let files = FileManager.default
            let folder = TestFiles.folder.appendingPathComponent("example-links-\(UUID().uuidString)")
            defer { try? files.removeItem(at: folder) }
            let real = folder.appendingPathComponent("real")
            try files.createDirectory(at: real, withIntermediateDirectories: true)
            try Data("hello".utf8).write(to: real.appendingPathComponent("inside.txt"))
            try Data().write(to: real.appendingPathComponent(".hidden"))
            try files.createSymbolicLink(at: folder.appendingPathComponent("link"), withDestinationURL: real)
            try files.createSymbolicLink(
                at: folder.appendingPathComponent("note"), withDestinationURL: real.appendingPathComponent("inside.txt"))

            let entries = FileBrowser.entries(at: folder)
            #expect(entries.map(\.name) == ["..", "link", "real", "note"], "folders before files")
            #expect(entries.map(\.kind) == [.parent, .directory, .directory, .file])

            let link = try #require(entries.first { $0.name == "link" })
            let inside = FileBrowser.entries(at: link.url)
            #expect(inside.map(\.name) == ["..", "inside.txt"])
            #expect(inside.last?.id == link.id + "/inside.txt", "by the path the reader took")
            #expect(inside.first?.url.lastPathComponent == folder.lastPathComponent, "and back up it")
        }
    #endif
}

#endif
