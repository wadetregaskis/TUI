//  🖥️ TUI — A Terminal UI framework for Swift
//  ASCIIToneCurveNaNRampTests.swift
//
//  Verifies that `ASCIIToneCurve.Ramp.value(at:)` ignores control points whose
//  `input` is `.nan` instead of letting a trailing `.nan` input short-circuit
//  `input < last.input` and overwrite the entire curve.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing
@testable import TUIImage

@Suite("ASCIIToneCurve.Ramp with NaN inputs")
struct ASCIIToneCurveNaNRampTests {

    @Test("NaN input control points are ignored during ramp evaluation")
    func ignoresNaNInputControlPoints() {
        let ramp = ASCIIToneCurve.Ramp([
            .init(input: 0.0, output: 0.0),
            .init(input: 0.5, output: 0.8),
            .init(input: 1.0, output: 1.0),
            .init(input: .nan, output: 0.25),
        ])
        #expect(ramp.value(at: 0.5) == 0.8)
        #expect(ramp.value(at: 0.0) == 0.0)
        #expect(ramp.value(at: 1.0) == 1.0)
        #expect(abs(ramp.value(at: 0.25) - 0.4) < 1e-12)
    }

    @Test("A ramp with fewer than two finite-input points evaluates as identity")
    func fewerThanTwoFinitePointsActAsIdentity() {
        let ramp = ASCIIToneCurve.Ramp([
            .init(input: 0.5, output: 0.9),
            .init(input: .nan, output: 0.25),
        ])
        #expect(ramp.value(at: 0.3) == 0.3)
        #expect(ramp.value(at: 0.8) == 0.8)
    }

    @Test("Wide finite and infinite control-point spans interpolate without NaN or zero collapse")
    func wideAndInfiniteSpans() {
        let wide = ASCIIToneCurve.Ramp([
            .init(input: -1e308, output: 0.0),
            .init(input: 1e308, output: 1.0),
        ])
        #expect(abs(wide.value(at: 0.0) - 0.5) < 1e-12)

        let negInf = ASCIIToneCurve.Ramp([
            .init(input: -.infinity, output: 0.0),
            .init(input: 1.0, output: 1.0),
        ])
        #expect(negInf.value(at: 0.5) == 1.0)

        let posInf = ASCIIToneCurve.Ramp([
            .init(input: 0.0, output: 0.0),
            .init(input: .infinity, output: 1.0),
        ])
        #expect(posInf.value(at: 0.5) == 0.0)
    }
}
