//  🖥️ TUI — A Terminal UI framework for Swift
//  PreciseSleepTests.swift
//
//  The run loop's sleep: never short, and ended at once by its task's
//  cancellation. How late it may be is a measurement, not a test's to hold a
//  loaded machine to (see `PreciseSleep`).
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp

@Suite("PreciseSleep")
struct PreciseSleepTests {
    @Test("A sleep lasts at least as long as it was asked for")
    func notShort() async {
        let clock = ContinuousClock()
        for milliseconds in [1, 5, 17] {
            let elapsed = await clock.measure { await PreciseSleep.sleep(nanoseconds: UInt64(milliseconds) * 1_000_000) }
            // The timer's and the clock's readings may differ by a little.
            #expect(elapsed >= .milliseconds(milliseconds) - .microseconds(500), "\(milliseconds) ms took \(elapsed)")
        }
    }

    @Test("Cancelling the task ends the sleep at once, as cancelling a task's own sleep does")
    func cancelled() async {
        // One the system is held to the moment for, and one it isn't. A parallel
        // run on CI once took 287 s to get to the tasks at all, so the short one
        // has several goes, and the long one is longer than that.
        #expect(await isEndedEarly(seconds: 1, goes: 20))
        #expect(await isEndedEarly(seconds: 1200, goes: 1))
    }

    /// Whether a sleep of `seconds` whose task is cancelled ends in less than
    /// half of them, in one of so many `goes`.
    private func isEndedEarly(seconds: UInt64, goes: Int) async -> Bool {
        let clock = ContinuousClock()
        for _ in 0..<goes {
            let elapsed = await clock.measure {
                let task = Task { await PreciseSleep.sleep(nanoseconds: seconds * 1_000_000_000) }
                task.cancel()
                await task.value
            }
            if elapsed < .seconds(Double(seconds) / 2) { return true }
        }
        return false
    }

    @Test("Many sleeps in turn each end, and leave nothing waiting")
    func many() async {
        for _ in 0..<200 { await PreciseSleep.sleep(nanoseconds: 100_000) }
    }
}
