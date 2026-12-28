//  🖥️ TUI — A Terminal UI framework for Swift
//  WakeableThreadTests.swift
//
//  The thread the stall watchdog and the unread quit key's watch run on: woken
//  by its pipe to stop, and given up on, its pipe left open, when it does not.
//
//  Created by Wade Tregaskis
//  License: MIT

#if !canImport(WASILibc) && !os(Windows)  // Windows and wasip1 have no watch thread (see StallWatchdog.swift)

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

import Foundation
import Synchronization
import Testing

@testable import TUIApp

@Suite("A wakeable thread")
struct WakeableThreadTests {

    @Test("Stopping sets the owner's flag, then wakes the body, which ends")
    func stopWakesTheBody() {
        let thread = WakeableThread(name: "test wakeable thread")
        let flagWhenWoken = Mutex<Bool?>(nil)
        let flag = Atomic<Bool>(false)
        thread.start { wake in
            {
                // Blocks until the wake byte is written.
                var byte: UInt8 = 0
                _ = unsafe read(wake, &byte, 1)
                flagWhenWoken.withLock { $0 = flag.load(ordering: .sequentiallyConsistent) }
            }
        }
        // Long enough never to be met: the body ends at the wake byte, and the wait with it.
        thread.stop(timeout: .seconds(60)) { flag.store(true, ordering: .sequentiallyConsistent) }
        #expect(flagWhenWoken.withLock { $0 } == true, "the body ended, and found the flag set when it woke")
    }

    @Test("Stopping a body that does not end comes back at the timeout; a second stop does nothing")
    func stopGivesUpOnABodyThatDoesNotEnd() {
        let thread = WakeableThread(name: "test wakeable thread")
        let release = DispatchSemaphore(value: 0)
        let finished = DispatchSemaphore(value: 0)
        thread.start { _ in
            {
                release.wait()
                finished.signal()
            }
        }
        var marks = 0
        thread.stop(timeout: .milliseconds(1)) { marks += 1 }
        thread.stop(timeout: .milliseconds(1)) { marks += 1 }
        #expect(marks == 1)
        // Let the body go, so the test leaves no thread behind.
        release.signal()
        finished.wait()
    }

    @Test("Starting twice runs one body; stopping before a start does nothing")
    func startsOnce() {
        let thread = WakeableThread(name: "test wakeable thread")
        var marks = 0
        thread.stop { marks += 1 }
        #expect(marks == 0)
        let bodies = Atomic<Int>(0)
        for _ in 0..<2 {
            thread.start { wake in
                bodies.add(1, ordering: .sequentiallyConsistent)
                return {
                    var byte: UInt8 = 0
                    _ = unsafe read(wake, &byte, 1)
                }
            }
        }
        thread.stop(timeout: .seconds(60)) { marks += 1 }
        #expect(bodies.load(ordering: .sequentiallyConsistent) == 1)
        #expect(marks == 1)
    }
}

#endif
