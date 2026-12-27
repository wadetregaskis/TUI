//  🖥️ TUI — A Terminal UI framework for Swift
//  KeyframeCurveEdgeCaseTests.swift
//
//  Regression tests for non-finite keyframe durations and query times.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIView

@Suite("KeyframeCurve non-finite edge cases")
struct KeyframeCurveEdgeCaseTests {
    @Test(
        "Non-finite and negative keyframe durations clamp to zero without producing NaN",
        arguments: [Double.nan, Double.infinity, -Double.infinity, -1.0]
    )
    func nonFiniteDurationsStayFinite(badDuration: Double) {
        let curve = KeyframeCurve(
            from: 0.0,
            keyframes: [
                Keyframe(target: 10.0, duration: badDuration, kind: .cubic(startVelocity: nil, endVelocity: nil)),
                Keyframe(target: 20.0, duration: badDuration, kind: .linear(.linear)),
                Keyframe(target: 30.0, duration: 1.0, kind: .linear(.linear)),
            ])
        #expect(curve.duration.isFinite && curve.duration == 1.0)
        for t in [-1.0, 0.0, 0.5, 1.0, 2.0, Double.infinity, Double.nan] {
            let value = curve.value(at: t)
            #expect(value.isFinite, "value at t=\(t) must be finite, got \(value)")
        }
        #expect(curve.value(at: Double.nan) == 0.0)
        #expect(curve.value(at: 0.5) == 25.0)
        #expect(curve.value(at: 1.0) == 30.0)
    }
}
