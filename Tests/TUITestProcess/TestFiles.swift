//  🖥️ TUI — A Terminal UI framework for Swift
//  TestFiles.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

#if canImport(CRT)
import CRT
#endif

/// Where the tests keep the files they make: a folder of the test run's own,
/// in the temporary folder, removed as the run ends.
///
/// Each under a new name in the temporary folder itself, many were never
/// removed, and a machine that runs the tests all day gathered tens of
/// thousands of them.
public enum TestFiles {
    /// The run's folder, made the first time a test asks for it.
    public static let folder: URL = {
        // Eight characters, not all of the UUID: Windows holds a path to 260.
        // swiftlint:disable:next temporary_directory_in_tests
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("tui-tests-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // As the process ends, however many tests ran: no test can know it is
        // the last. A run that is killed leaves its folder, one entry, for the
        // system to clear.
        atexit { try? FileManager.default.removeItem(at: Self.folder) }
        return folder
    }()

    /// ``folder``'s path, ending in a separator.
    public static let path = folder.path + "/"
}
