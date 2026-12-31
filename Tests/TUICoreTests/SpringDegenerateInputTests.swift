//  🖥️ TUI — A Terminal UI framework for Swift
//  SpringDegenerateInputTests.swift
//
//  Regression coverage for non-finite, negative, and infinite inputs to
//  ``Spring`` initializers and motion queries.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore

@Suite("Spring degenerate and non-finite inputs")
struct SpringDegenerateInputTests {
    @Test("Evaluating a damped spring at infinite time settles cleanly at target without NaN")
    func infiniteTimeSettlesCleanly() {
        for spring in [
            Spring(duration: 0.5, bounce: 0.3),
            Spring(duration: 0.5, bounce: 0.0),
            Spring(duration: 0.5, bounce: -0.5),
        ] {
            let value = spring.value(target: 10.0, initialVelocity: 2.0, time: .infinity)
            let velocity = spring.velocity(target: 10.0, initialVelocity: 2.0, time: .infinity)
            #expect(value == 10.0, "expected settled target, got \(value)")
            #expect(velocity == 0.0, "expected zero velocity, got \(velocity)")
        }
    }

    @Test("Negative or NaN damping ratios never produce NaN motion")
    func negativeOrNaNDampingRatioProducesFiniteMotion() {
        for ratio in [-2.0, -0.5, 0.0, Double.nan, Double.infinity] {
            let spring = Spring(response: 0.5, dampingRatio: ratio)
            let value = spring.value(target: 1.0, initialVelocity: 0.5, time: 0.25)
            let velocity = spring.velocity(target: 1.0, initialVelocity: 0.5, time: 0.25)
            #expect(value.isFinite, "ratio \(ratio) produced non-finite value \(value)")
            #expect(velocity.isFinite, "ratio \(ratio) produced non-finite velocity \(velocity)")
        }
    }

    @Test("init(settlingDuration:dampingRatio:epsilon:) handles degenerate parameters without NaN")
    func settlingDurationInitHandlesDegenerateInputs() {
        let cases: [(Double, Double, Double)] = [
            (0.5, 0.0, 0.001),
            (0.5, -1.0, 0.001),
            (0.5, .nan, 0.001),
            (0.5, 0.5, 0.0),
            (0.5, 0.5, -0.1),
            (0.5, 0.5, .nan),
            (0.5, 0.5, 1.0),
            (0.0, 0.5, 0.001),
            (-0.5, 0.5, 0.001),
            (.nan, 0.5, 0.001),
        ]
        for (duration, ratio, epsilon) in cases {
            let spring = Spring(settlingDuration: duration, dampingRatio: ratio, epsilon: epsilon)
            #expect(spring.duration.isFinite, "(\(duration), \(ratio), \(epsilon)) -> duration \(spring.duration)")
            #expect(spring.dampingRatio.isFinite, "(\(duration), \(ratio), \(epsilon)) -> ratio \(spring.dampingRatio)")
            let value = spring.value(target: 1.0, time: 0.2)
            #expect(value.isFinite, "(\(duration), \(ratio), \(epsilon)) -> value \(value)")
        }
    }

    @Test("settlingDuration handles non-positive and non-finite epsilon without spinning or returning 0")
    func settlingDurationHandlesDegenerateEpsilon() {
        let springs = [
            Spring(duration: 0.5, bounce: 0.3),  // underdamped (ratio < 1)
            Spring(duration: 0.5, bounce: 0.0),  // critically damped (ratio == 1)
        ]
        for spring in springs {
            #expect(spring.settlingDuration(target: 1.0, epsilon: 0.0) == .infinity)
            #expect(spring.settlingDuration(target: 1.0, epsilon: -0.01) == .infinity)
            #expect(spring.settlingDuration(target: 1.0, epsilon: .nan) == .infinity)
            #expect(spring.settlingDuration(target: 1.0, epsilon: -.infinity) == .infinity)
            #expect(spring.settlingDuration(target: 1.0, epsilon: .infinity) == 0.0)
        }
    }
}
