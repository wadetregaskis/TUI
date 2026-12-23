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

@Suite("The file browsers' entries")
struct FileBrowserTests {
    /// `URL.deletingLastPathComponent()` answers "/.." for "/", so the way up
    /// never ended.
    @Test("There is no way up from the root, and one from anywhere else")
    func root() {
        let root = URL(fileURLWithPath: "/")
        #expect(!FileBrowser.entries(at: root).contains { $0.isParent })
        #expect(FileBrowser.entries(at: FileManager.default.temporaryDirectory).first?.isParent == true)
    }
}

#endif
