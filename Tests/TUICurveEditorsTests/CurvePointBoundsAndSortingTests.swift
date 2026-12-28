//  🖥️ TUI — A Terminal UI framework for Swift
//  CurvePointBoundsAndSortingTests.swift
//
//  Verifies ChannelCurveEditorPanel.adding and ASCIIToneCurve.Ramp sorting
//  handle NaN and extreme points safely.
//
//  Created by Wade Tregaskis
//  License: MIT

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
        #expect(finiteInputs == [0.2, 0.5] as [Double], "expected sorted finite inputs, got \(ramp.points)")
    }

    /// Where the guard for a stop's position is: `Stop(at:to:)` keeps a grey
    /// level, a byte, so no stop has a position outside 0...1 or one that is
    /// not a number, and what sorts and adds stops needs no guard of its own.
    @Test("A tone curve stop made at NaN, an infinity or far outside 0...1 has a position in 0...1")
    func stopPositionIsAlwaysInTheUnitRange() {
        func position(at input: Double) -> Double? {
            ASCIIToneCurve.Stop(at: input, to: .rgb(128, 128, 128)).position
        }
        #expect(position(at: .nan) == 0)
        #expect(position(at: -.infinity) == 0)
        #expect(position(at: -1e308) == 0)
        #expect(position(at: 1e308) == 1)
        #expect(position(at: .infinity) == 1)
        // 0.2 is grey level 51, to within the division's last bit.
        #expect(abs((position(at: 0.2) ?? .nan) - 0.2) < 1e-12)

        // So a list made with such stops sorts and takes a new stop as any other does.
        let stops = [
            ASCIIToneCurve.Stop(at: 0.8, to: .rgb(200, 200, 200)),
            ASCIIToneCurve.Stop(at: .nan, to: .rgb(128, 128, 128)),
            ASCIIToneCurve.Stop(at: 0.2, to: .rgb(50, 50, 50)),
        ]
        let sorted = ToneCurveEditorPanel.sorted(stops).compactMap(\.position)
        #expect(sorted.count == 3 && zip(sorted, [0, 0.2, 0.8]).allSatisfy { abs($0 - $1) < 1e-12 }, "\(sorted)")
        let added = ToneCurveEditorPanel.adding(to: stops, after: 1)
        #expect(added.list.count == 4)
        #expect(added.list[added.index].position.map { (0...1).contains($0) } == true)
    }

    @Test("_CurveEditorHelpers.markerCells returns empty for non-positive width")
    func markerCellsNonPositiveWidth() {
        #expect(_CurveEditorHelpers.markerCells(width: 0, columns: [0], selected: 0).isEmpty)
        #expect(_CurveEditorHelpers.markerCells(width: -4, columns: [0], selected: 0).isEmpty)
    }
}
