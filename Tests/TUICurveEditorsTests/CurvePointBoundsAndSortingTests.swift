//  🖥️ TUI — A Terminal UI framework for Swift
//  CurvePointBoundsAndSortingTests.swift
//
//  Verifies ChannelCurveEditorPanel.adding and ASCIIToneCurve.Ramp sorting
//  handle NaN and extreme points safely.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUICurveEditors
@testable import TUIFoundation
import TUIImage
@testable import TUITestSupport

@MainActor
@Suite("Curve point bounds and NaN sorting")
struct CurvePointBoundsAndSortingTests {
    private typealias Point = ASCIIToneCurve.Ramp.Point

    @Test("ChannelCurveEditorPanel.adding stays finite and in bounds on extreme and NaN points")
    func addingHandlesExtremeAndNaNInputs() {
        let overflowPair = ChannelCurveEditorPanel.adding(
            to: [Point(input: 0.9e308, output: 0), Point(input: 1e308, output: 1)], after: 0)
        #expect(overflowPair.points.allSatisfy { $0.input.isFinite || $0.input == 0.9e308 || $0.input == 1e308 })
        let addedOverflow = overflowPair.points[overflowPair.index]
        #expect(addedOverflow.input.isFinite && (0...1).contains(addedOverflow.input), "got \(addedOverflow)")

        let nanPair = ChannelCurveEditorPanel.adding(
            to: [Point(input: .nan, output: 0), Point(input: 1, output: 1)], after: 0)
        let addedNaN = nanPair.points[nanPair.index]
        #expect(addedNaN.input.isFinite && addedNaN.output.isFinite, "got \(addedNaN)")
    }

    @Test("ASCIIToneCurve.Ramp sorts finite points monotonically even when NaN is present")
    func rampSortEstablishesTotalOrderWithNaN() {
        let ramp = ASCIIToneCurve.Ramp([
            Point(input: 0.5, output: 0.5),
            Point(input: .nan, output: 0),
            Point(input: 0.2, output: 0.2),
        ])
        let finiteInputs = ramp.points.map(\.input).filter(\.isFinite)
        #expect(finiteInputs == [0.2, 0.5], "expected sorted finite inputs, got \(ramp.points)")
    }
}
