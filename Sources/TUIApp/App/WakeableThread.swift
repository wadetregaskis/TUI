//  🖥️ TUI — A Terminal UI framework for Swift
//  WakeableThread.swift
//
//  A thread that sleeps in `poll` and is woken by a pipe to stop: what the
//  stall watchdog and the unread quit key's watch both are.
//
//  Created by Wade Tregaskis
//  License: MIT

// Threads, `poll` and a pipe are POSIX: wasip1 and Windows have neither watch (see `StallWatchdog.swift`).
#if !canImport(WASILibc) && !os(Windows)

import Foundation

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// A named thread that runs a body until told to stop: the body is given the
/// read end of a pipe, which becomes readable at ``stop(timeout:markStopped:)``.
///
/// Not `Sendable`: it is the starting thread's handle on the thread.
final class WakeableThread {
    /// The thread's name, for a debugger and a sample.
    let name: String

    /// The pipe that wakes the thread from `poll` to stop: read end, write
    /// end; -1 before ``start(_:)``.
    private var wakeRead: Int32 = -1
    private var wakeWrite: Int32 = -1

    /// Signalled when the thread has ended.
    private let ended = DispatchSemaphore(value: 0)
    private var started = false

    init(name: String) {
        self.name = name
    }

    /// Starts the thread. Does nothing a second time, or where the pipe that
    /// stops it cannot be made.
    ///
    /// - Parameter makeBody: Makes what the thread runs, here on the starting
    ///   thread, from the read end of the wake pipe.
    func start(_ makeBody: (_ wake: Int32) -> @Sendable () -> Void) {
        guard !started else { return }
        var ends: [Int32] = [-1, -1]
        guard unsafe pipe(&ends) == 0 else { return }
        wakeRead = ends[0]
        wakeWrite = ends[1]
        started = true
        let body = makeBody(ends[0])
        let ended = ended
        let thread = Thread {
            body()
            ended.signal()
        }
        thread.name = name
        thread.start()
    }

    /// Ends the thread, waiting up to `timeout` for it, and closes its pipe
    /// once it has ended. Does nothing unless the thread was started, or a
    /// second time.
    ///
    /// The order is the point: the owner's flag first, under the owner's own
    /// lock, and then the byte that wakes the thread, so a thread that wakes
    /// finds the flag set. A thread that has not ended in time may still be in
    /// `poll` on the pipe (or behind a write the stopping thread cannot
    /// finish, which is no reason to hold up a teardown), so the pipe is then
    /// left open: closing it would hand its descriptors' numbers to whatever
    /// opens next, under a thread still waiting on them.
    ///
    /// - Parameters:
    ///   - timeout: How long to wait for the thread to end.
    ///   - markStopped: Sets the flag the thread's loop reads to end.
    func stop(timeout: DispatchTimeInterval = .seconds(1), markStopped: () -> Void) {
        guard started else { return }
        started = false
        markStopped()
        var byte: UInt8 = 0
        _ = unsafe write(wakeWrite, &byte, 1)
        if ended.wait(timeout: .now() + timeout) == .success {
            close(wakeRead)
            close(wakeWrite)
        }
    }
}

#endif
