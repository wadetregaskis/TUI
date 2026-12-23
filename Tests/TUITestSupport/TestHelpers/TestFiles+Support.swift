//  🖥️ TUI — A Terminal UI framework for Swift
//  TestFiles+Support.swift
//
//  Created by Wade Tregaskis
//  License: MIT

// Built for tests only: a plain `swift build -c release` compiles this file empty (see TUITestSupport in Package.swift).
#if TUI_TEST_SUPPORT && canImport(Testing)

import Foundation
import TUITestProcess

/// The test run's own folder, for the targets that link this module and not
/// the one it is in.
///
/// Not a typealias: a file would then have to import that module for the
/// members (`MemberImportVisibility`).
public enum TestFiles {
    /// The run's folder.
    public static var folder: URL { TUITestProcess.TestFiles.folder }

    /// ``folder``'s path, ending in a separator.
    public static var path: String { TUITestProcess.TestFiles.path }
}

#endif
