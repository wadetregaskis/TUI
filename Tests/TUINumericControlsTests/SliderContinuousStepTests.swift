//  🖥️ TUI — A Terminal UI framework for Swift
//  SliderContinuousStepTests.swift
//
//  A slider with no `step:` is continuous, and its keys, its wheel and its
//  ◀/▶ arrows move it by one cell of its track, however wide the track is;
//  Shift moves it by a twentieth of its range, or a cell where a cell is more
//  (owner, 2026-11-28; deviation V10). macOS SwiftUI's arrow keys move a
//  step-less `Slider` a twentieth (Tools/SwiftUIProbes/Slider keyboard and
//  wheel increment (H-28)), which on a track of a few dozen cells jumps
//  several at once. They used to move it by an absolute 0.01 whatever the
//  range (hunt CTRLS-4), and then by that twentieth (H-28).
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUINumericControls
@testable import TUITestSupport

@MainActor
@Suite("A step-less slider's keys move it one cell of its track")
struct SliderContinuousStepTests {
    final class Box {
        var value: Double
        init(_ value: Double) { self.value = value }
        var binding: Binding<Double> { Binding(get: { self.value }, set: { self.value = $0 }) }
    }

    /// The chrome around the track at `.regular` with the value shown:
    /// `"◀ "`, `" ▶ "` and the four-cell read-out.
    private static let chromeWidth = 9

    /// The column the knob (`●`) is drawn in, in cells.
    private func knobColumn(_ buffer: FrameBuffer) -> Int? {
        let line = buffer.lines[0].stripped
        guard let mark = line.firstIndex(of: "●") else { return nil }
        return String(line[line.startIndex..<mark]).strippedLength
    }

    /// Renders `slider` focused at `width` columns, sends it `events`, renders
    /// it again, and returns the knob's column before and after.
    private func drive(
        _ slider: some View, width: Int, _ events: [KeyEvent]
    ) -> (before: Int?, after: Int?) {
        let context = makeRenderContext(width: width, height: 1)
        let focus = context.environment.focusManager!
        focus.beginRenderPass()
        let before = renderToBuffer(slider, context: context)
        focus.endRenderPass()
        for event in events { _ = focus.dispatchKeyEvent(event) }
        focus.beginRenderPass()
        let after = renderToBuffer(slider, context: context)
        focus.endRenderPass()
        return (knobColumn(before), knobColumn(after))
    }

    @Test(
        "One Right moves the knob one cell, at every width and range",
        arguments: [20, 40, 120, 400],
        [(0.0...100.0, 50.0), (0.0...1.0, 0.5), (20.0...20_000.0, 10_010.0)])
    func oneCell(width: Int, range: (ClosedRange<Double>, Double)) throws {
        let (bounds, start) = range
        let box = Box(start)
        let slider = Slider(value: box.binding, in: bounds)
        let span = bounds.upperBound - bounds.lowerBound
        // The default `.knob` track draws its knob on one of `track` cells, so
        // a cell is a `track - 1`th of the range, as a click on it maps.
        let track = width - Self.chromeWidth
        let cell = span / Double(track - 1)

        let right = drive(slider, width: width, [KeyEvent(key: .right)])
        #expect(abs(box.value - (start + cell)) < 1e-9 * span, "\(width) \(bounds): \(box.value)")
        let before = try #require(right.before)
        #expect(right.after == before + 1, "\(width) \(bounds): knob \(before) to \(String(describing: right.after))")

        let left = drive(slider, width: width, [KeyEvent(key: .left)])
        #expect(abs(box.value - start) < 1e-9 * span, "\(width) \(bounds): Left left \(box.value)")
        #expect(left.after == before, "\(width) \(bounds): Left put the knob at \(String(describing: left.after))")
    }

    @Test("A track so wide that a cell is a sliver still moves one cell, far less than a twentieth")
    func wideTrack() {
        let box = Box(50)
        let moved = drive(Slider(value: box.binding, in: 0...100), width: 1_000, [KeyEvent(key: .right)])
        #expect(abs(box.value - (50 + 100.0 / 990)) < 1e-9, "\(box.value)")
        #expect(moved.after.map { $0 - (moved.before ?? 0) } == 1)
    }

    @Test(
        "Shift moves a twentieth of the range, or a cell where a cell is more",
        arguments: [(40, 55.0), (400, 55.0), (20, 60.0)])
    func shift(width: Int, expected: Double) {
        // A twentieth of 0...100 is 5. At 40 columns a cell is 100 / 30, at
        // 400 100 / 390: Shift takes the twentieth. At 20 columns a cell is
        // 100 / 10, more than a twentieth: Shift takes the cell.
        let box = Box(50)
        _ = drive(Slider(value: box.binding, in: 0...100), width: width, [KeyEvent(key: .right, shift: true)])
        #expect(abs(box.value - expected) < 1e-9, "\(width): \(box.value)")
        _ = drive(Slider(value: box.binding, in: 0...100), width: width, [KeyEvent(key: .left, shift: true)])
        #expect(abs(box.value - 50) < 1e-9, "\(width): Shift+Left left \(box.value)")
    }

    @Test("The ends still clamp")
    func ends() {
        let box = Box(99.9)
        _ = drive(Slider(value: box.binding, in: 0...100), width: 40, [KeyEvent(key: .right)])
        #expect(box.value == 100)
        _ = drive(Slider(value: box.binding, in: 0...100), width: 40, [KeyEvent(key: .end), KeyEvent(key: .home)])
        #expect(box.value == 0)
    }

    @Test("A fill track's cell is a `track`th of the range: one Right fills one more cell")
    func fillTrack() {
        let box = Box(0)
        let slider = Slider(value: box.binding, in: 0...100).trackStyle(.block)
        _ = drive(slider, width: 40, [KeyEvent(key: .right)])
        #expect(abs(box.value - 100.0 / 31) < 1e-9, "\(box.value)")
    }

    /// Sends one wheel notch to a step-less `0...100` slider at 40 columns,
    /// from 50, and returns where it left the value.
    private func wheelNotch(shift: Bool) throws -> Double {
        let box = Box(50)
        let context = makeRenderContext(width: 40, height: 1)
        let dispatcher = context.environment.mouseEventDispatcher!
        dispatcher.setActiveSupport(.standard)
        let buffer = renderToBuffer(Slider(value: box.binding, in: 0...100), context: context)
        dispatcher.setRegions(buffer.hitTestRegions)
        let region = try #require(buffer.hitTestRegions.max(by: { (a: HitTestRegion, b: HitTestRegion) -> Bool in a.width < b.width }))
        _ = dispatcher.dispatch(
            MouseEvent(
                button: .scrollDown, phase: .scrolled, x: region.offsetX + region.width / 2, y: region.offsetY,
                shift: shift))
        return box.value
    }

    @Test("A wheel notch moves one cell, and a Shift notch a twentieth")
    func wheel() throws {
        let plain = try wheelNotch(shift: false)
        #expect(abs(plain - (50 + 100.0 / 30)) < 1e-9, "\(plain)")
        let shifted = try wheelNotch(shift: true)
        #expect(abs(shifted - 55) < 1e-9, "\(shifted)")
    }

    @Test("A press on ▶ moves one cell")
    func arrowPress() async {
        let box = Box(50)
        let context = makeRenderContext(width: 40, height: 1)
        let dispatcher = context.environment.mouseEventDispatcher!
        dispatcher.setActiveSupport(.full)
        let buffer = renderToBuffer(Slider(value: box.binding, in: 0...100), context: context)
        dispatcher.setRegions(buffer.hitTestRegions)
        // "◀ " + 31 cells of track + " " puts ▶ at column 34.
        let arrow = 2 + (40 - Self.chromeWidth) + 1
        _ = dispatcher.dispatch(MouseEvent(button: .left, phase: .pressed, x: arrow, y: 0))
        await TUITestSupport.settle(until: { box.value != 50 })
        _ = dispatcher.dispatch(MouseEvent(button: .left, phase: .released, x: arrow, y: 0))
        #expect(abs(box.value - (50 + 100.0 / 30)) < 1e-9, "\(box.value)")
    }

    @Test("A slider given a step keeps it, across cells too, and Shift still takes five")
    func stepped() {
        let box = Box(50)
        _ = drive(Slider(value: box.binding, in: 0...100, step: 1), width: 40, [KeyEvent(key: .right)])
        #expect(box.value == 51)
        _ = drive(
            Slider(value: box.binding, in: 0...100, step: 1), width: 40, [KeyEvent(key: .right, shift: true)])
        #expect(box.value == 56)
        // A step of 30 is nine cells of a 31-cell track: the code asked for it.
        box.value = 30
        _ = drive(Slider(value: box.binding, in: 0...100, step: 30), width: 40, [KeyEvent(key: .right)])
        #expect(box.value == 60)
    }
}
