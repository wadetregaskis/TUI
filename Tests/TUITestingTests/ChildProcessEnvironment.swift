//  🖥️ TUI — A Terminal UI framework for Swift
//  ChildProcessEnvironment.swift
//
//  Sets a variable in an exit test's child, as a client's test of what its
//  app does under an environment would.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

#if os(Windows)
    import ucrt
#endif

/// The environment of an exit test's child: a process of its own, where no
/// other test runs, so a variable set here is read by this test alone and
/// needs no putting back.
///
/// Only from inside `#expect(processExitsWith:)`. Set in the test process, it
/// would be read by every test running beside it (see the framework's own
/// `ProcessWideState`, which this module's client-style tests cannot reach).
enum ChildProcessEnvironment {
    /// Sets `name` to `value`, or removes it where `value` is `nil`.
    static func set(_ name: String, to value: String?) {
        #if os(Windows)
            // An empty value removes the variable.
            _ = unsafe _putenv_s(name, value ?? "")
        #else
            if let value {
                // swiftlint:disable:next process_wide_write_in_tests
                unsafe setenv(name, value, 1)
            } else {
                // swiftlint:disable:next process_wide_write_in_tests
                unsafe unsetenv(name)
            }
        #endif
    }
}
