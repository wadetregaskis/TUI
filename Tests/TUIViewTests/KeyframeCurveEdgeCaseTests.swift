//  🖥️ TUI — A Terminal UI framework for Swift
//  KeyframeCurveEdgeCaseTests.swift
//
//  A keyframe whose duration is infinite.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIView

@Suite("KeyframeCurve non-finite edge cases")
struct KeyframeCurveEdgeCaseTests {
    /// Only an infinite duration: `max(0, duration)`, which the curve used
    /// before, already made NaN, a negative duration and negative infinity
    /// zero (`max(0, .nan)` is 0), so those say nothing of the clamp. An
    /// infinite one made the curve's own duration infinite, and every value
    /// after it NaN.
    @Test("A keyframe of infinite duration takes no time, and the keyframes after it are reached")
    func infiniteDurationTakesNoTime() {
        let curve = KeyframeCurve(
            from: 0.0,
            keyframes: [
                Keyframe(target: 10.0, duration: .infinity, kind: .cubic(startVelocity: nil, endVelocity: nil)),
                Keyframe(target: 20.0, duration: .infinity, kind: .linear(.linear)),
                Keyframe(target: 30.0, duration: 1.0, kind: .linear(.linear)),
            ])
        #expect(curve.duration == 1.0)
        // Both infinite keyframes are over at once: the curve is the last
        // one's second, from 20 to 30.
        #expect(curve.value(at: 0.25) == 22.5)
        #expect(curve.value(at: 0.5) == 25.0)
        #expect(curve.value(at: 1.0) == 30.0)
        #expect(curve.value(at: .infinity) == 30.0)
    }
}
