//  🖥️ TUI — A Terminal UI framework for Swift
//  DebuggerPresence.swift
//
//  Whether a debugger is attached to this process, and so whether the app's
//  output is left where a developer stepping through it expects it.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

#if canImport(Darwin)
    import Darwin
#elseif os(Windows)
    import WinSDK
#endif

/// Whether a debugger is attached to this process: what decides whether
/// output is captured when `TUI_CAPTURE_OUTPUT` does not say
/// (`OutputCapture.isWanted(environment:standardOutputIsTerminal:debuggerAttached:)`).
/// A debugger's console is where a developer stepping through an app expects
/// what it prints, as it is printed.
///
/// Asked of the kernel each time, at launch, never remembered: a debugger can
/// attach to a running process.
enum DebuggerPresence {
    /// Whether a debugger is attached: on macOS the process's `P_TRACED` flag
    /// (`sysctl`), on Linux a nonzero `TracerPid` in `/proc/self/status`, on
    /// Windows `IsDebuggerPresent`. `false` where it cannot be told, and on
    /// wasip1, which has no debugger to attach.
    static func isAttached() -> Bool {
        #if canImport(Darwin)
            var info = unsafe kinfo_proc()
            var size = unsafe MemoryLayout<kinfo_proc>.stride
            var name: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
            guard unsafe sysctl(&name, UInt32(name.count), &info, &size, nil, 0) == 0 else { return false }
            return unsafe info.kp_proc.p_flag & P_TRACED != 0
        #elseif os(Linux) || os(Android)
            // `/proc` reports a length of zero, so it is read to its end.
            guard let handle = FileHandle(forReadingAtPath: "/proc/self/status") else { return false }
            defer { try? handle.close() }
            guard let data = try? handle.readToEnd(), let status = String(data: data, encoding: .utf8) else {
                return false
            }
            return (tracerPID(inStatus: status) ?? 0) != 0
        #elseif os(Windows)
            return IsDebuggerPresent()
        #else
            return false
        #endif
    }

    /// The `TracerPid` a Linux `/proc/<pid>/status` names: the process tracing
    /// this one, 0 for none, or `nil` where the field is missing.
    static func tracerPID(inStatus status: String) -> Int? {
        for line in status.split(separator: "\n") where line.hasPrefix("TracerPid:") {
            return Int(line.dropFirst("TracerPid:".count).trimmingCharacters(in: .whitespaces))
        }
        return nil
    }
}

// MARK: - Whether to capture

#if !canImport(WASILibc)
extension OutputCapture {
    /// Whether `environment` and the process ask for output to be captured:
    /// never where standard output is not a terminal, since there is no frame
    /// to protect; otherwise as `TUI_CAPTURE_OUTPUT` says, `0` or `1`, and
    /// unset, unless a debugger is attached, whose console is where a developer
    /// stepping through the app expects their output.
    ///
    /// - Parameters:
    ///   - debuggerAttached: Whether a debugger is attached: asked only where
    ///     the variable does not say.
    nonisolated static func isWanted(
        environment: [String: String], standardOutputIsTerminal: Bool,
        debuggerAttached: () -> Bool = DebuggerPresence.isAttached
    ) -> Bool {
        guard standardOutputIsTerminal else { return false }
        switch environment["TUI_CAPTURE_OUTPUT"] {
        case "0": return false
        case "1": return true
        default: return !debuggerAttached()
        }
    }
}
#endif
