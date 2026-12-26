//  🖥️ TUI — A Terminal UI framework for Swift
//  AnimationCycle.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

import TUICore

/// A repeating animation sampled onto the clock the run loop can replay.
///
/// A ``Animation/repeatForever(autoreverses:)`` animation is the one shape that
/// does not end, so serving it by re-rendering costs a render pass *for as long
/// as the view is on screen* — the exact pathology ``AnimatedCellRun`` exists to
/// remove. But a cycle is finite and small: at the animation clock's 50 ms step,
/// a 0.8 s breath is sixteen distinct values. Small enough to compute all of
/// them, draw all of them, and hand the loop the finished frames.
///
/// ``values`` is indexed **by clock step**, not from the animation's start, so
/// `values[step % count]` is what to draw at that step — which is precisely how
/// ``AnimatedCellRun`` indexes its frames. The phase offset is baked in at
/// construction, so an animation that started at an arbitrary moment is not
/// snapped to a global grid: it keeps its own phase, and the array is simply
/// rotated to match.
///
/// A step is ``AnimationClock/standardFrameTicks`` ticks of 1/60 s, 50 ms: a
/// step, not a tick, because a tick is the 1/60 s unit and a step is three.
package struct AnimationCycle<Value: VectorArithmetic>: Sendable where Value: Sendable {
    /// One value per step of the cycle, indexed by `step % count`.
    package let values: [Value]

    /// The index of the value to draw in the frame being rendered now.
    package let currentIndex: Int

    /// The value to draw now.
    package var current: Value { values[currentIndex] }

    /// The clock these are indexed against.
    package let clock: AnimationClock

    /// The longest cycle that is worth pre-rendering, in steps.
    ///
    /// Six seconds. Past that the frames outweigh what they save — a run holds
    /// one finished string per step per row — and an animation slow enough to
    /// need it is one whose re-renders are rare anyway.
    package static var maximumSteps: Int { 120 }

    /// Samples `animation` onto `clock`, or `nil` if it does not repeat forever
    /// or its cycle is too long to be worth holding.
    ///
    /// - Parameters:
    ///   - animation: The animation. Must repeat forever.
    ///   - from: The value the animation started at.
    ///   - to: The value it is heading for.
    ///   - startNanos: When it began, on the frame clock.
    ///   - nowNanos: This frame's timestamp.
    ///   - step: The clock's step count for this frame. See
    ///     ``AnimationFrame/step``.
    ///   - clock: Which clock will replay it.
    package init?(
        animation: Animation,
        from: Value,
        to: Value,
        startNanos: Int64,
        nowNanos: Int64,
        step: Int,
        clock: AnimationClock = .cursor
    ) {
        guard let period = animation.cyclePeriod, period > 0 else { return nil }
        // A DELAY breaks the pure periodicity this whole optimisation assumes:
        // `fraction(at:)` pins to 0 for the first `effectiveDelay` seconds, so
        // sampling one period from time zero folds the delay's zeros into the
        // cycle and replays them forever — and a delay >= the period samples
        // ALL zeros, building no runs while the caller has already marked the
        // fade served, freezing it. A delayed repeat renders per frame
        // instead (the caller falls back when this returns nil), which honours
        // the delay correctly; the one-time delay is not worth a cycle anyway.
        // A delay written BEFORE the repeat is part of every pass, so it is
        // inside the period and samples like the rest of it.
        guard animation.effectiveDelay <= 0 else { return nil }
        // One value per standard animation frame, 50 ms, on either clock.
        let frame = AnimationClock.seconds(forTicks: AnimationClock.standardFrameTicks)
        // Counted in `Double` until it is known to fit: a period of 10^18 s,
        // or an infinite one, is more steps than `Int(_:)` takes.
        let steps = (period / frame).rounded()
        guard steps >= 2, steps <= Double(Self.maximumSteps) else { return nil }
        let count = Int(steps)

        // Which step the animation began on. The current step is `step`, so
        // counting back the steps since the start gives it — and every value
        // below is then a function of the step alone, which is what makes them
        // replayable.
        //
        // Steps on both clocks begin at whole multiples of 50 ms (the cursor's
        // epoch is floored to one, `CursorTimer/focusEpochNanos`), so the steps
        // counted are those that begin after the start and by now: the same
        // however far into its step this frame is. Counted from the time
        // elapsed, rounded, the count went up part way through every step, and
        // each step drew two values, one before that and one after.
        let stepNanos = AnimationClock.nanoseconds(atTick: Int64(AnimationClock.standardFrameTicks))
        let stepsSinceStart = Self.step(at: nowNanos, of: stepNanos) - Self.step(at: startNanos, of: stepNanos)
        let startStep = (step.modulo(count) - Int(stepsSinceStart % Int64(count))).modulo(count)

        var values: [Value] = []
        values.reserveCapacity(count)
        for index in 0..<count {
            // The step at or after `startStep` whose index is `index`, so the
            // array reads correctly under `step % count` at every step.
            let offset = (index - startStep).modulo(count)
            let fraction = animation.fraction(at: Double(offset) * frame)
            values.append(from.interpolated(towards: to, amount: fraction))
        }
        self.values = values
        self.currentIndex = step.modulo(count)
        self.clock = clock
    }

    /// The step of `length` nanoseconds that `nanos` is in, counted from zero.
    private static func step(at nanos: Int64, of length: Int64) -> Int64 {
        let (steps, remainder) = nanos.quotientAndRemainder(dividingBy: length)
        return remainder < 0 ? steps - 1 : steps
    }
}

extension Int {
    /// A non-negative remainder. `%` keeps the sign of the dividend, and a step
    /// count that has been counted backwards past zero is negative.
    fileprivate func modulo(_ divisor: Int) -> Int {
        guard divisor > 0 else { return 0 }
        let remainder = self % divisor
        return remainder < 0 ? remainder + divisor : remainder
    }
}
