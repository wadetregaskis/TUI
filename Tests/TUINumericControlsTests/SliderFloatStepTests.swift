//  🖥️ TUI — A Terminal UI framework for Swift
//  SliderFloatStepTests.swift
//
//  A slider works in `Double` whatever its binding's type, so a value read
//  back from a `Float` binding carries `Float`'s rounding. The keys' step took
//  a value for on its grid only within a millionth of a step, which that
//  rounding passes after a few dozen steps: 0.27 on a grid of hundredths read
//  as just under its grid value, so a step up from it answered 0.27 again, and
//  a step down from 1 answered 1. The keys, the wheel and the arrows stopped.
//  And on the grid a step was added to the value, so its error gathered: ten
//  steps of 0.1 from 0 made 0.9999999999999999, not the upper bound.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUINumericControls
@testable import TUITestSupport

@MainActor
@Suite("A slider's keys reach both ends, whatever its binding's type")
struct SliderFloatStepTests {
    @MainActor
    private final class Box {
        var value: Float
        init(_ value: Float) { self.value = value }
    }

    /// A handler over the `Double` binding `Slider` makes of a `Float` one,
    /// stepping by `step`, or by a cell of a track `cells` wide.
    private func handler(
        over box: Box, in bounds: ClosedRange<Float>, step: Float? = nil, cells: Int = 1
    ) -> SliderHandler<Double> {
        let slider = Slider(value: Binding(get: { box.value }, set: { box.value = $0 }), in: bounds, step: step)
        let cell = (slider.bounds.upperBound - slider.bounds.lowerBound) / Double(cells)
        return SliderHandler<Double>(
            focusID: "slider", value: slider.value, bounds: slider.bounds, step: slider.step ?? cell)
    }

    /// Steps up `count` times and down `count` times, expecting every press
    /// to move the value and the last of each run to land on the bound.
    private func walk(
        _ handler: SliderHandler<Double>, _ box: Box, in bounds: ClosedRange<Float>, steps count: Int, _ label: String
    ) {
        for press in 1...count {
            let before = box.value
            handler.increment()
            #expect(box.value > before, "\(label): press \(press) up stuck at \(before)")
            guard box.value > before else { break }
        }
        #expect(box.value == bounds.upperBound, "\(label): \(count) steps up reached \(box.value)")
        box.value = bounds.upperBound
        for press in 1...count {
            let before = box.value
            handler.decrement()
            #expect(box.value < before, "\(label): press \(press) down stuck at \(before)")
            guard box.value < before else { break }
        }
        #expect(box.value == bounds.lowerBound, "\(label): \(count) steps down reached \(box.value)")
    }

    @Test("A stepped slider over a Float steps from one end to the other and back")
    func steppedFloat() {
        let grids: [(bounds: ClosedRange<Float>, step: Float, steps: Int)] = [
            (0...1, 0.01, 100), (0...10, 0.1, 100), (0...100, 0.1, 1000), (0...2, 0.05, 40), (0...1, 0.1, 10),
        ]
        for grid in grids {
            let box = Box(grid.bounds.lowerBound)
            walk(
                handler(over: box, in: grid.bounds, step: grid.step), box, in: grid.bounds, steps: grid.steps,
                "\(grid.bounds) by \(grid.step)")
        }
    }

    @Test("A step-less slider over a Float steps a cell at a time across tracks of many widths")
    func continuousFloat() {
        for cells in [10, 40, 45, 50, 60, 80, 120] {
            let box = Box(0)
            walk(handler(over: box, in: 0...1, cells: cells), box, in: 0...1, steps: cells, "\(cells) cells")
        }
    }

    @Test("Ten steps of a tenth from zero are exactly one")
    func doubleStepsGatherNoError() {
        var value = 0.0
        let handler = SliderHandler<Double>(
            focusID: "slider", value: Binding(get: { value }, set: { value = $0 }), bounds: 0...1, step: 0.1)
        for _ in 1...10 { handler.increment() }
        #expect(value == 1, "\(value)")
        for _ in 1...10 { handler.decrement() }
        #expect(value == 0, "\(value)")
    }
}
