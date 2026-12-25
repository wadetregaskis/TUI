//  🖥️ TUI — A Terminal UI framework for Swift
//  BoundedProcess.swift
//
//  Shared subprocess launch (null-device I/O) and deadline-bounded reaping
//  used by TerminalHost, SystemClipboard, SystemNotifier, and SystemURLOpener.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore

#if !canImport(WASILibc)
/// Shared helpers for running external helper binaries without inheriting the
/// controlling terminal's stdin/stdout/stderr and without blocking past a
/// monotonic deadline.
package enum BoundedProcess {
    /// Launches `executable` with `arguments` and stdin/stdout/stderr attached
    /// to `FileHandle.nullDevice` so the child never reads the user's keys or
    /// writes into the terminal frame. Returns `true` if the process started.
    @discardableResult
    package static func launchNullIO(executable: String, arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        return (try? process.run()) != nil
    }

    /// Waits for `process` to exit before `deadline` (in monotonic clock
    /// nanoseconds). If the deadline expires while `process` is still running,
    /// terminates it and returns `false`.
    package static func waitForExit(_ process: Process, untilNanoseconds deadline: UInt64) -> Bool {
        while process.isRunning {
            if MonotonicClock.nowNanoseconds >= deadline {
                process.terminate()
                return false
            }
            Thread.sleep(forTimeInterval: 0.002)
        }
        return true
    }
}
#endif
