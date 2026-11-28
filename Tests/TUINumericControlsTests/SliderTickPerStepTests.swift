//  🖥️ TUI — A Terminal UI framework for Swift
//  SliderTickPerStepTests.swift
//
//  A stepped slider asks `tick:` for each step's value, from the low bound to
//  the high one (hunt CTRLS-5). The loop used to add the step to a running
//  sum: `0.1 + 0.1 + 0.1` is past 0.3, so `0...0.3 step 0.1` lost its top
//  tick, `tick` was handed sums such as 0.7999999999999999, and with the
//  default `tick` (no marks) its cap never bound: a `Float` slider past 2^24,
//  where adding 1 changes nothing, never left its initialiser.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUINumericControls
@testable import TUITestSupport

@MainActor
@Suite("A stepped slider asks for a tick at each step")
struct SliderTickPerStepTests {
    /// The values `tick:` is asked for, and the slider it made.
    private func asked<V: BinaryFloatingPoint>(
        _ bounds: ClosedRange<V>, step: V.Stride, marks: Bool = true
    ) -> (values: [V], slider: Slider<EmptyView, EmptyView>) where V.Stride: BinaryFloatingPoint {
        var values: [V] = []
        let slider = Slider(value: .constant(bounds.lowerBound), in: bounds, step: step) {
            EmptyView()
        } tick: { value in
            values.append(value)
            return marks ? SliderTick(value) : nil
        }
        return (values, slider)
    }

    @Test("Each step from the low bound to the high one, the high one included")
    func everyStep() {
        let tenths = asked(0.0...0.3, step: 0.1)
        #expect(tenths.values.count == 4, "\(tenths.values)")
        #expect(tenths.values.last == 0.3, "the top tick is the bound itself: \(tenths.values)")
        #expect(tenths.slider.ticks.count == 4)
        let twentieths = asked(0.0...1.0, step: 0.05)
        #expect(twentieths.values.count == 21, "\(twentieths.values)")
        #expect(twentieths.values.last == 1)
        #expect(asked(0.0...0.6, step: 0.2).values.count == 4)
        #expect(asked(0.0...1.2, step: 0.4).values.count == 4)
        // A bound that is not a whole number of steps from the low end gets
        // no step of its own.
        #expect(asked(0.0...1.0, step: 0.3).values.count == 4)
    }

    @Test("Each value is the low bound plus a whole number of steps, not a running sum")
    func noDrift() {
        let values = asked(0.0...1.0, step: 0.1).values
        #expect(values[8] == 8 * 0.1, "\(values)")
        #expect(!values.contains(0.7999999999999999), "\(values)")
    }

    @Test("Four ticks of 0...0.3 step 0.1 are drawn under the track")
    func drawn() throws {
        let rows = renderToBuffer(asked(0.0...0.3, step: 0.1).slider, context: makeRenderContext(width: 40, height: 4))
            .lines.map(\.stripped)
        try #require(rows.count == 2, "\(rows)")
        #expect(rows[1].filter { $0 == "╵" }.count == 4, "\(rows)")
    }

    @Test("A range of more steps than any track has cells is asked a bounded number of times, and ends")
    func bounded() {
        let float = asked(Float(0)...Float(20_000_000), step: 1, marks: false).values
        #expect(float.count <= 10_001, "\(float.count)")
        #expect(float.first == 0 && float.last == 20_000_000, "the range's ends: \(float.first ?? -1) \(float.last ?? -1)")
        let fine = asked(20.0...20_000.0, step: 0.001, marks: false).values
        #expect(fine.count <= 10_001, "\(fine.count)")
    }
}
