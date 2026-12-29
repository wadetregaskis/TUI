//  🖥️ TUI — A Terminal UI framework for Swift
//  WaitClock.swift
//
//  How far a `TestApp`'s clock moves each time a wait looks at the screen.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

/// The clock a running app's frames would read while a test waits
/// (``TestApp/wait(for:timeout:)``).
///
/// It follows the machine's, never ahead of it and no further than the wait's
/// timeout, and by no more than ``longestStep`` a turn. All three:
///
/// - **Behind the machine's.** A turn is mostly a yield, microseconds long, and
///   a toast's own task sleeps on the machine's clock until its next fade step
///   is due on this one: a frame a turn alone ran to the timeout before the
///   task first woke, past the toast's whole life.
/// - **A step at most.** A turn on a busy main actor can take seconds: the
///   machine's clock alone jumped past a toast between two looks.
/// - **More than a frame, where the turn took more.** In a big suite whose
///   turns took four seconds, a wait of 15 seconds had 11 of them, and a toast
///   takes 12 frames to fade in.
struct WaitClock {
    /// The most the clock moves in one turn, in ticks of 1/60 s: a tenth of a
    /// second, half a toast's fade-in, and well under the shortest life of one.
    static let longestStep: Int64 = 6

    /// The instant the wait began at, and the last it may reach.
    private let start: Int64
    private let last: Int64
    /// The machine's clock at the last look, in ticks of this clock's.
    private var machine: Int64
    /// The clock's reading, in nanoseconds.
    private(set) var now: Int64

    /// A clock that starts at `start` nanoseconds and stops `timeout` nanoseconds on.
    init(start: Int64, timeout: Int64) {
        self.start = start
        now = start
        machine = AnimationClock.tick(atNanoseconds: start)
        let (last, overflow) = start.addingReportingOverflow(timeout)
        self.last = overflow ? .max : last
    }

    /// Moves the clock on for a turn that ended `passed` nanoseconds after the
    /// wait began, where the app's last frame was at `frame`.
    mutating func turn(passed: Int64, lastFrame frame: Int64) {
        let (instant, overflow) = start.addingReportingOverflow(passed)
        let reached = AnimationClock.tick(atNanoseconds: overflow ? .max : instant)
        let took = reached - machine
        machine = reached
        let from = AnimationClock.tick(atNanoseconds: max(now, frame))
        let step = from + max(1, min(Self.longestStep, took))
        now = min(last, max(now, AnimationClock.nanoseconds(atTick: min(step, reached))))
    }
}
