//  🖥️ TUI — A Terminal UI framework for Swift
//  SliderContinuousStepTests.swift
//
//  A slider with no `step:` is continuous, and its keys and wheel move it by
//  a twentieth of its range, as macOS SwiftUI's arrow keys move a step-less
//  `Slider` (Tools/SwiftUIProbes/Slider keyboard and wheel increment (H-28)).
//  They used to move it by an absolute 0.01 whatever the range (hunt CTRLS-4):
//  10,000 presses from end to end of `0...100`.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUINumericControls
@testable import TUITestSupport

@MainActor
@Suite("A step-less slider steps by a fraction of its range")
struct SliderContinuousStepTests {
    /// Renders `slider` focused, sends it `events`, and returns the value it
    /// left in `box`.
    private func press(
        _ events: [KeyEvent], in bounds: ClosedRange<Double>, from start: Double
    ) -> Double {
        final class Box {
            var value: Double
            init(_ value: Double) { self.value = value }
        }
        let box = Box(start)
        let context = makeRenderContext(width: 40, height: 1)
        let focus = context.environment.focusManager!
        let slider = Slider(value: Binding(get: { box.value }, set: { box.value = $0 }), in: bounds)
        focus.beginRenderPass()
        _ = renderToBuffer(slider, context: context)
        focus.endRenderPass()
        for event in events { _ = focus.dispatchKeyEvent(event) }
        return box.value
    }

    @Test("One Right moves 0...100 by 5, as macOS SwiftUI's arrow does", arguments: [
        (0.0...100.0, 50.0, 55.0), (0.0...1.0, 0.5, 0.55), (0.0...255.0, 127.5, 140.25),
        (-1.0...1.0, 0.0, 0.1), (20.0...20_000.0, 10_010.0, 11_009.0),
    ])
    func oneRight(bounds: ClosedRange<Double>, start: Double, expected: Double) {
        let value = press([KeyEvent(key: .right)], in: bounds, from: start)
        #expect(abs(value - expected) < 1e-9, "\(bounds): \(value)")
        let back = press([KeyEvent(key: .right), KeyEvent(key: .left)], in: bounds, from: start)
        #expect(abs(back - start) < 1e-9, "\(bounds): Right then Left left \(back)")
    }

    @Test("Shift takes five of those steps, and the ends still clamp")
    func shiftAndEnds() {
        let shifted = press([KeyEvent(key: .right, shift: true)], in: 0...100, from: 50)
        #expect(abs(shifted - 75) < 1e-9, "\(shifted)")
        let top = press([KeyEvent(key: .right)], in: 0...100, from: 98)
        #expect(top == 100)
    }

    @Test("A wheel notch takes the same step")
    func wheel() throws {
        var value = 50.0
        let context = makeRenderContext(width: 40, height: 1)
        let dispatcher = context.environment.mouseEventDispatcher!
        dispatcher.setActiveSupport(.standard)
        let slider = Slider(value: Binding(get: { value }, set: { value = $0 }), in: 0...100)
        let buffer = renderToBuffer(slider, context: context)
        dispatcher.setRegions(buffer.hitTestRegions)
        let region = try #require(buffer.hitTestRegions.max(by: { $0.width < $1.width }))
        _ = dispatcher.dispatch(
            MouseEvent(button: .scrollDown, phase: .scrolled, x: region.offsetX + region.width / 2, y: region.offsetY))
        #expect(abs(value - 55) < 1e-9, "\(value)")
    }

    @Test("A slider given a step keeps it")
    func stepped() {
        var value = 50.0
        let context = makeRenderContext(width: 40, height: 1)
        let focus = context.environment.focusManager!
        let slider = Slider(value: Binding(get: { value }, set: { value = $0 }), in: 0...100, step: 1)
        focus.beginRenderPass()
        _ = renderToBuffer(slider, context: context)
        focus.endRenderPass()
        _ = focus.dispatchKeyEvent(KeyEvent(key: .right))
        #expect(value == 51)
    }
}
