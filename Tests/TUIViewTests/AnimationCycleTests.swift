//  🖥️ TUI — A Terminal UI framework for Swift
//  AnimationCycleTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIView

/// `AnimationCycle` pre-renders a repeating animation onto the clock so the
/// run loop can replay it without re-rendering. It assumes pure periodicity —
/// which a delay breaks.
@Suite("AnimationCycle")
struct AnimationCycleTests {

    private let clock = AnimationClock.cursor

    @Test("A delay-free repeating fade builds a cycle")
    func delayFreeBuildsACycle() {
        let animation = Animation.linear(duration: 0.4).repeatForever(autoreverses: true)
        let cycle = AnimationCycle<Double>(
            animation: animation, from: 0, to: 1,
            startNanos: 0, nowNanos: 0, step: 0, clock: clock)
        #expect(cycle != nil, "a delay-free forever fade should pre-render")
        #expect(cycle?.values.contains { $0 > 0.5 } == true, "the cycle moves")
    }

    @Test("A delayed repeating fade refuses the cycle, falling back to per-frame")
    func delayedRefusesTheCycle() {
        // fraction(at:) pins to 0 through the delay, so sampling one period
        // from zero folds the delay's zeros into the cycle (replaying wrong
        // frames), and a delay >= the period samples ALL zeros — no runs
        // built while the caller already marked the fade served, a freeze.
        let animation = Animation.linear(duration: 0.4)
            .repeatForever(autoreverses: true)
            .delay(1.0)
        let cycle = AnimationCycle<Double>(
            animation: animation, from: 0, to: 1,
            startNanos: 0, nowNanos: 0, step: 0, clock: clock)
        #expect(cycle == nil, "a delayed forever fade must not pre-render")
    }

    @Test("A cycle is the same cycle whenever in a step a frame is drawn, and begins at its start", arguments: [0, 17, 49])
    func sameCycleThroughoutAStep(startMilliseconds: Int64) {
        let animation = Animation.linear(duration: 0.4).repeatForever(autoreverses: false)
        /// The cycle as a frame `milliseconds` past ten seconds lays it out.
        func cycle(at milliseconds: Int64) -> AnimationCycle<Double>? {
            let now = 10_000_000_000 + milliseconds * 1_000_000
            return AnimationCycle<Double>(
                animation: animation, from: 0, to: 1, startNanos: 10_000_000_000 + startMilliseconds * 1_000_000,
                nowNanos: now, step: Int(now / 50_000_000), clock: .content)
        }
        let first = cycle(at: startMilliseconds)
        // Not the end of a pass, which the step before the first is.
        #expect(first?.current == 0)
        for milliseconds in stride(from: startMilliseconds, to: 1200, by: 7) {
            #expect(cycle(at: milliseconds)?.values == first?.values, "at \(milliseconds) ms")
        }
    }

    @Test("Extreme startNanos-to-nowNanos deltas do not overflow or trap")
    func hugeElapsedDoesNotTrap() {
        let animation = Animation.linear(duration: 0.4).repeatForever(autoreverses: true)
        let cycle = AnimationCycle<Double>(
            animation: animation, from: 0, to: 1,
            startNanos: -10, nowNanos: Int64.max, step: 42, clock: clock)
        #expect(cycle != nil)
        #expect(cycle?.values.isEmpty == false)
    }
}
