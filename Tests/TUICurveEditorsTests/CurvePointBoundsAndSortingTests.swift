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

    @Test("ToneCurveEditorPanel.sorted and adding stay finite and ordered with NaN and extreme stops")
    func toneCurveSortedAndAddingHandleNaNAndExtremeStops() {
        let stops = [
            ASCIIToneCurve.Stop(at: 0.8, to: .rgb(200, 200, 200)),
            ASCIIToneCurve.Stop(at: .nan, to: .rgb(128, 128, 128)),
            ASCIIToneCurve.Stop(at: 0.2, to: .rgb(50, 50, 50)),
        ]
        let sorted = ToneCurveEditorPanel.sorted(stops)
        let finite = sorted.compactMap(\.position).filter(\.isFinite)
        #expect(finite == finite.sorted() && finite.count == 3)
        #expect(finite.first == 0 && (finite.last ?? 0) > 0.7)

        let nanAdded = ToneCurveEditorPanel.adding(to: stops, after: 1)
        let insertedNaN = nanAdded.list[nanAdded.index].position ?? .nan
        #expect(insertedNaN.isFinite && (0...1).contains(insertedNaN))

        let extremeStops = [
            ASCIIToneCurve.Stop(at: 0.9e308, to: .rgb(0, 0, 0)),
            ASCIIToneCurve.Stop(at: 1e308, to: .rgb(255, 255, 255)),
        ]
        let extremeAdded = ToneCurveEditorPanel.adding(to: extremeStops, after: 0)
        let insertedExtreme = extremeAdded.list[extremeAdded.index].position ?? .nan
        #expect(insertedExtreme.isFinite && (0...1).contains(insertedExtreme))
    }

    @Test("_CurveEditorHelpers.markerCells returns empty for non-positive width")
    func markerCellsNonPositiveWidth() {
        #expect(_CurveEditorHelpers.markerCells(width: 0, columns: [0], selected: 0).isEmpty)
        #expect(_CurveEditorHelpers.markerCells(width: -4, columns: [0], selected: 0).isEmpty)
    }
}
