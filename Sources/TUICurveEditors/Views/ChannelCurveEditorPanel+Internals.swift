//  🖥️ TUI — A Terminal UI framework for Swift
//  ChannelCurveEditorPanel+Internals.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFoundation
import TUIImage

extension ChannelCurveEditorPanel {
    // MARK: Internals

    /// The input a plot column stands for: `0` at the left edge, `1` at the
    /// right, so the plot and the markers agree.
    @MainActor static func input(atColumn column: Int) -> Double {
        plotWidth > 1 ? Double(column) / Double(plotWidth - 1) : 0
    }

    // Bug hunt 11-20, CTRLS-3.
    /// The inverse of ``input(atColumn:)``, clamped into the plot.
    ///
    /// `Int(clamping:)` before the clamp: a ramp's points are whatever the
    /// binding holds, and a point at NaN or 1e308 trapped `Int(_:)`, which ran
    /// first, as the editor opened. It sits at an end.
    @MainActor static func column(forInput input: Double) -> Int {
        min(plotWidth - 1, max(0, Int(clamping: (input * Double(plotWidth - 1)).rounded())))
    }

    // CTRLS-3: `1e308 * 100` trapped `Int(_:)`.
    /// `value`, a point's input or output, as the whole percent its slider
    /// shows: held to `0...100` as the slider and the plot hold it, with NaN
    /// as none.
    static func percent(_ value: Double) -> Int {
        min(100, max(0, Int(clamping: (value * 100).rounded())))
    }

    private static func sameValue(_ lhs: Double, _ rhs: Double) -> Bool {
        lhs == rhs || (lhs.isNaN && rhs.isNaN)
    }

    static func index(
        of point: ASCIIToneCurve.Ramp.Point, in points: [ASCIIToneCurve.Ramp.Point]
    ) -> Int? {
        points.firstIndex { sameValue($0.input, point.input) && sameValue($0.output, point.output) }
    }

    /// `points` with one added beside the point at `index`, at the value the
    /// ramp already has where it lands — so adding one changes nothing until
    /// you move it, and a curve can be refined rather than restarted.
    ///
    /// Halfway to the next point where there is room, and halfway back to the
    /// previous one where there is not, for the reason
    /// ``ToneCurveEditorPanel/adding(to:after:)`` gives: the last point is
    /// almost always at the far end, and "+" there must not stack a second one
    /// on top of it.
    @MainActor static func adding(to points: [ASCIIToneCurve.Ramp.Point], after index: Int) -> (
        points: [ASCIIToneCurve.Ramp.Point], index: Int
    ) {
        guard !points.isEmpty else {
            return ([ASCIIToneCurve.Ramp.Point(input: 0, output: 0)], 0)
        }
        func clampedUnit(_ value: Double) -> Double {
            value.isNaN ? 0 : min(1, max(0, value))
        }
        let at = min(max(0, index), points.count - 1)
        let here = clampedUnit(points[at].input)
        let next = at + 1 < points.count ? clampedUnit(points[at + 1].input) : 1
        let previous = at > 0 ? clampedUnit(points[at - 1].input) : 0
        let landing =
            if here < next {
                here + (next - here) / 2
            } else if previous < here {
                previous + (here - previous) / 2
            } else {
                here / 2
            }
        let sampledOutput = ASCIIToneCurve.Ramp(points).value(at: landing)
        let added = ASCIIToneCurve.Ramp.Point(
            input: landing, output: sampledOutput.isNaN ? 0 : sampledOutput)
        let updated = ASCIIToneCurve.Ramp(points + [added]).points
        return (updated, Self.index(of: added, in: updated) ?? at)
    }
}
