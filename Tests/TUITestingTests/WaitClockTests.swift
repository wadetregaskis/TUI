//  🖥️ TUI — A Terminal UI framework for Swift
//  WaitClockTests.swift
//
//  How far a `TestApp`'s clock moves a turn while a test waits.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUITesting

@Suite("The clock of a TestApp's wait")
struct WaitClockTests {
    private static let second: Int64 = 1_000_000_000

    /// In a suite of hundreds of main-actor tests a turn took four seconds, so
    /// a 15 s wait had about four turns and the ten of its grace. A frame each
    /// was not enough for a toast, which takes 0.2 s to fade in.
    @Test("A few slow turns are enough for a toast to fade in, and none skips one")
    func slowTurns() {
        var clock = WaitClock(start: 0, timeout: 15 * Self.second)
        var before: Int64 = 0
        for turn in 1...11 {
            clock.turn(passed: Int64(turn) * 4 * Self.second, lastFrame: clock.now)
            #expect(clock.now > before)
            #expect(clock.now - before <= Self.second / 10, "turn \(turn)")
            before = clock.now
        }
        #expect(clock.now >= Self.second)
    }

    @Test("Quick turns leave the clock no further on than the machine's")
    func quickTurns() {
        var clock = WaitClock(start: 0, timeout: 15 * Self.second)
        for turn in 1...10_000 {
            let passed = Int64(turn) * 5_000
            clock.turn(passed: passed, lastFrame: clock.now)
            #expect(clock.now <= passed)
        }
        #expect(clock.now > 0)
    }

    @Test("The clock stops at the timeout, whatever its start")
    func timeout() {
        for start in [0, 7 * Self.second, .max - Self.second] {
            var clock = WaitClock(start: start, timeout: Self.second / 4)
            for turn in 1...40 {
                let before = clock.now
                clock.turn(passed: Int64(turn) * Self.second, lastFrame: clock.now)
                #expect(clock.now >= before)
            }
            #expect(clock.now == start + Self.second / 4)
        }
    }

    @Test("Frames drawn by hand past the clock are where it goes on from")
    func framesAhead() {
        var clock = WaitClock(start: 0, timeout: 15 * Self.second)
        clock.turn(passed: 5 * Self.second, lastFrame: 2 * Self.second)
        #expect(clock.now == 2 * Self.second + Self.second / 10)
    }
}
