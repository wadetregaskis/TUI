//  🖥️ TUI — A Terminal UI framework for Swift
//  FatalSignalTerminalRestore+ExitEnding.swift
//
//  How an app's own `exit()` ends the capture of its output: the `atexit`
//  handler's half, shared by both platforms' handlers.
//
//  Created by Wade Tregaskis
//  License: MIT

import Synchronization

// No capture on wasip1 (OutputCapture.swift), so nothing to end.
#if !canImport(WASILibc)

extension FatalSignalTerminalRestore {
    /// What ends the capture of the app's output where the process ends by
    /// `exit()`: written out, as the quit does, and the file deleted. Set
    /// while `OutputCapture` captures, `nil` otherwise.
    ///
    /// Kept here, process-wide, as the debt is: the `atexit` handler is a C
    /// function, with nothing to reach the capture through, and only one app
    /// runs in a process.
    private static let exitEnding = Mutex<(@Sendable () -> Void)?>(nil)

    /// Notes what ends the capture at an `exit()`, or that nothing is
    /// captured (`nil`): from `OutputCapture`'s start and its finish.
    static func noteExitEnding(_ ending: (@Sendable () -> Void)?) {
        exitEnding.withLock { $0 = ending }
    }

    /// What ends the capture at an `exit()`, forgetting it, so it runs once.
    static func takeExitEnding() -> (@Sendable () -> Void)? {
        exitEnding.withLock { ending in
            defer { ending = nil }
            return ending
        }
    }
}

#endif
