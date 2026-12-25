//  🖥️ TUI — A Terminal UI framework for Swift
//  InterprocessLock.swift
//
//  Keeping two running copies of an app from saving over each other.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Synchronization

#if canImport(Glibc)
    import Glibc
#elseif canImport(Musl)
    import Musl
#elseif canImport(Darwin)
    import Darwin
#elseif os(Windows)
    import WinSDK
#endif

/// A lock on a settings file that other processes honour, held from the
/// file's reading to its writing.
///
/// Advisory, and only as good as the file system: where there is no lock to be
/// had, or another process has held it for ``patience``, the work is done
/// without it, so that a stuck process can't hang another's quit.
enum InterprocessLock {
    /// How long to wait for another process's save, in seconds. One takes
    /// milliseconds, but seconds on a busy disk, and a save that gives up
    /// waiting may undo the one it waited for. Only a process stopped in the
    /// middle of its save makes another wait this long.
    private static let patience = 5

    #if os(Windows)
        /// How long between looks at a lock that is taken, in milliseconds.
        private static let pause: UInt32 = 2
    #endif

    /// Does `work` holding the lock for `file`, if it can be had.
    static func holding<Result>(for file: URL, _ work: () -> Result) -> Result {
        #if canImport(WASILibc)
            // One process, and no locks.
            return work()
        #elseif os(Windows)
            // A file beside it that no other handle may open, and that goes with
            // this one. Not the settings file itself, which each save replaces.
            let deadline = ContinuousClock.now + .seconds(patience)
            while true {
                let handle = (file.path + ".lock").withCString(encodedAs: UTF16.self) {
                    unsafe CreateFileW(
                        $0, DWORD(GENERIC_READ) | DWORD(GENERIC_WRITE), 0, nil, DWORD(OPEN_ALWAYS),
                        DWORD(FILE_FLAG_DELETE_ON_CLOSE), nil)
                }
                if let handle = unsafe handle, unsafe handle != INVALID_HANDLE_VALUE {
                    defer { unsafe _ = CloseHandle(handle) }
                    return work()
                }
                // Another holds it, or has just let it go.
                let code = GetLastError()
                guard code == DWORD(ERROR_SHARING_VIOLATION) || code == DWORD(ERROR_ACCESS_DENIED),
                    ContinuousClock.now < deadline
                else { return work() }
                Sleep(pause)
            }
        #else
            // The folder's own descriptor, so that no lock file is left in it.
            // Not the settings file itself, which each save replaces.
            let descriptor = unsafe open(file.deletingLastPathComponent().path, O_RDONLY | O_CLOEXEC)
            guard descriptor >= 0 else { return work() }
            // Closing it lets the lock go. One still waited for is the
            // waiting thread's to close.
            let isHad = flock(descriptor, LOCK_EX | LOCK_NB) == 0
            let isTaken = !isHad && (errno == EWOULDBLOCK || errno == EINTR)
            let isOurs = !isTaken || waitForLock(on: descriptor)
            defer { if isOurs { close(descriptor) } }
            return work()
        #endif
    }

    #if !os(Windows) && !canImport(WASILibc)
        /// Where a wait for the lock has got to.
        private enum Wait {
            case waiting, over, abandoned
        }

        // Looked at every 2 ms, at first, for half a second. A copy saving
        // over and over has the lock again within microseconds, and one
        // looking now and then missed the gap up to 42 saves running, where
        // one the system wakes missed 1 (2026-12-23): on a busy machine that
        // was longer than any patience, and settings were lost.
        /// Waits for the lock on `descriptor`, no longer than ``patience``, in
        /// the system's queue for it: looking at it now and then misses it
        /// each time it is let go for a moment. Linux has no such queue, and
        /// the copy that let it go may have it again first.
        ///
        /// The system's wait has no limit of its own, so a thread does it. One
        /// given up on closes the descriptor when its wait ends.
        ///
        /// - Returns: Whether the wait is over, and the descriptor the
        ///   caller's to close.
        private static func waitForLock(on descriptor: Int32) -> Bool {
            let wait = SharedWait()
            Thread.detachNewThread {
                #if os(Linux)
                    // Linux's flock wakes waiters without a FIFO queue, so a
                    // tight-looping writer that closes and re-locks within
                    // microseconds can win repeatedly over a sleeping waiter.
                    // Spin briefly with non-blocking flock + sched_yield to
                    // catch the microsecond release window before parking on a
                    // blocking flock.
                    let spinDeadline = ContinuousClock.now + .milliseconds(25)
                    var acquired = false
                    while ContinuousClock.now < spinDeadline {
                        if flock(descriptor, LOCK_EX | LOCK_NB) == 0 {
                            acquired = true
                            break
                        }
                        if errno != EWOULDBLOCK, errno != EINTR { break }
                        _ = sched_yield()
                    }
                    if !acquired {
                        while flock(descriptor, LOCK_EX) != 0, errno == EINTR {}
                    }
                #else
                    // Anything else that ends it is a lock that can't be had.
                    while flock(descriptor, LOCK_EX) != 0, errno == EINTR {}
                #endif
                let isAbandoned = wait.state.withLock { state in
                    if state == .abandoned { return true }
                    state = .over
                    return false
                }
                if isAbandoned { close(descriptor) } else { wait.ended.signal() }
            }
            if wait.ended.wait(timeout: .now() + .seconds(patience)) == .success { return true }
            return wait.state.withLock { state in
                // It may have ended just now.
                if state == .over { return true }
                state = .abandoned
                return false
            }
        }

        /// A wait, as the waiting thread and the save share it.
        private final class SharedWait: Sendable {
            let state = Mutex(Wait.waiting)
            let ended = DispatchSemaphore(value: 0)
        }
    #endif
}
