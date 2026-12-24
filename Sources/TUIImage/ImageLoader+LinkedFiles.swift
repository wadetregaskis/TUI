//  🖥️ TUI — A Terminal UI framework for Swift
//  ImageLoader+LinkedFiles.swift
//
//  A picture's file is the one its path leads to: what a symbolic link's own
//  attributes say, its size and its date, is about the link.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIStyling

extension PlatformImageLoader {
    /// Told of each time a file's attributes are asked for, while a task binds
    /// it: the test seam that counts how often a frame goes to the disk.
    @TaskLocal package static var attributesReporter: TaskLocalReporter<Void>?

    /// The file `path` leads to: its attributes, and its path where `path` is
    /// a symbolic link to it. `nil` for no file.
    ///
    /// The link is followed only once `path` is known to be one: this is asked
    /// each time a picture is drawn, and nearly every path is the file's own.
    static func file(atPath path: String) -> (attributes: [FileAttributeKey: Any], linkedPath: String?)? {
        attributesReporter?()
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path) else { return nil }
        guard attributes[.type] as? FileAttributeType == .typeSymbolicLink else { return (attributes, nil) }
        let target = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
        return (try? FileManager.default.attributesOfItem(atPath: target)).map { ($0, target) }
    }

    /// The size, in bytes, of the file `path` leads to, or `nil` for one that
    /// cannot be read.
    package static func byteCount(ofFileAt path: String) -> Int? {
        file(atPath: path)?.attributes[.size] as? Int
    }
}
