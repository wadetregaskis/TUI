//  🖥️ TUI — A Terminal UI framework for Swift
//  CurveEditorDragAndUndoTests.swift
//
//  Covers dragging a grabbed ToneCurveEditorPanel stop leftward into the
//  caption gutter (`x < gutter`), undo registration in ChannelCurveEditorPanel,
//  and target-isolated undo when switching stops or channels before undoing.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing
@testable import TUICurveEditors
import TUIImage

@testable import TUIApp
@testable import TUIFoundation
@testable import TUITestSupport

@MainActor
@Suite("Curve editor drag clamping and targeted undo")
struct CurveEditorDragAndUndoTests {

    private typealias ToneStop = ASCIIToneCurve.Stop
    private typealias RampPoint = ASCIIToneCurve.Ramp.Point

    private final class ChannelsBox {
        var value: ASCIIToneCurve.Channels
        init(_ value: ASCIIToneCurve.Channels) { self.value = value }
    }

    private final class StopsBox {
        var value: [ToneStop]
        init(_ value: [ToneStop]) { self.value = value }
    }

    @MainActor
    private final class Harness {
        let tui = TUIContext()
        let focus = FocusManager()
        let manager: UndoManager?
        let width: Int
        let height: Int

        init(width: Int = 90, height: Int = 50, undoManager: UndoManager? = nil) {
            self.width = width
            self.height = height
            self.manager = undoManager
            tui.mouseEventDispatcher.setActiveSupport(.standard)
        }

        @discardableResult
        func frame(_ view: some View) -> FrameBuffer {
            var environment = EnvironmentValues()
            environment.focusManager = focus
            environment.undoManager = manager
            environment.applyRuntimeServices(from: tui)
            let context = RenderContext(
                availableWidth: width, availableHeight: height, environment: environment, tuiContext: tui)
            tui.mouseEventDispatcher.beginRenderPass()
            tui.keyEventDispatcher.clearHandlers()
            tui.stateStorage.beginRenderPass()
            tui.renderCache.beginRenderPass()
            focus.beginRenderPass()
            let buffer = renderToBuffer(view, context: context)
            focus.endRenderPass()
            let composited = buffer.compositingOverlays(
                maxWidth: width, maxHeight: height, palette: environment.palette)
            tui.mouseEventDispatcher.setRegions(composited.hitTestRegions)
            tui.stateStorage.endRenderPass()
            tui.renderCache.removeInactive()
            return composited
        }

        func click(x: Int, y: Int, render: () -> FrameBuffer) {
            _ = tui.mouseEventDispatcher.dispatch(MouseEvent(button: .left, phase: .pressed, x: x, y: y))
            _ = render()
            _ = tui.mouseEventDispatcher.dispatch(MouseEvent(button: .left, phase: .released, x: x, y: y))
            _ = render()
        }

        func press(_ event: KeyEvent) {
            focus.dispatchKeyEvent(event)
        }
    }

    @Test("Dragging a grabbed ToneCurveEditorPanel stop into the caption gutter clamps it to tone 0")
    func toneCurveDragIntoLeftGutterClampsToZero() throws {
        let box = StopsBox([
            ToneStop(at: 0.25, to: .rgb(40, 80, 120)),
            ToneStop(at: 1.0, to: .rgb(255, 255, 255)),
        ])
        let harness = Harness(width: 90, height: 60)

        func view() -> some View {
            ToneCurveEditorPanel(
                "Tone",
                stops: Binding(get: { box.value }, set: { box.value = $0 }),
                isPresented: .constant(true))
        }

        func stripOrigin() -> (originX: Int, y: Int)? {
            let lines = harness.frame(view()).lines.map(\.stripped)
            guard let row = lines.firstIndex(where: { $0.contains("in") && $0.contains("█") }),
                  let blockStart = lines[row].firstIndex(of: "█")
            else { return nil }
            return (lines[row].distance(from: lines[row].startIndex, to: blockStart), row)
        }

        let diagram = try #require(stripOrigin())
        let startX = diagram.originX + ToneCurveEditorPanel.column(forTone: 0.25)

        // Press directly on the stop in the strip (`in`), then drag into the caption gutter (`originX - 2`).
        _ = harness.tui.mouseEventDispatcher.dispatch(
            MouseEvent(button: .left, phase: .pressed, x: startX, y: diagram.y))
        _ = stripOrigin()
        _ = harness.tui.mouseEventDispatcher.dispatch(
            MouseEvent(button: .left, phase: .dragged, x: diagram.originX - 2, y: diagram.y))

        #expect(ToneCurveEditorPanel.column(forTone: ToneCurveEditorPanel.position(of: box.value[0])) == 0)
    }

    @Test("ChannelCurveEditorPanel registers + and − edits with UndoManager")
    func channelCurveButtonsRegisterUndo() {
        let manager = UndoManager()
        manager.groupsByEvent = false
        let box = ChannelsBox(.identity)
        let harness = Harness(width: 90, height: 40, undoManager: manager)
        func view() -> some View {
            ChannelCurveEditorPanel(
                "Curves",
                channels: Binding(get: { box.value }, set: { box.value = $0 }),
                isPresented: .constant(true))
        }

        harness.frame(view())
        let frame = harness.frame(view())
        guard let plusLine = frame.lines.firstIndex(where: { $0.stripped.contains("+") && $0.stripped.contains("−") }),
              let plusRange = frame.lines[plusLine].stripped.range(of: "+")
        else {
            Issue.record("No action row found")
            return
        }
        let plusX = frame.lines[plusLine].stripped.distance(
            from: frame.lines[plusLine].stripped.startIndex, to: plusRange.lowerBound)

        harness.click(x: plusX, y: plusLine) { harness.frame(view()) }

        #expect(box.value.red.points.count == 3)
        #expect(manager.canUndo, "ChannelCurveEditorPanel + did not register an undo step")

        manager.undo()
        harness.frame(view())
        #expect(box.value.red.points.count == 2)
    }

    @Test("Undoing a ChannelCurveEditorPanel output slider edit after selecting another point restores the edited point")
    func channelCurveUndoRestoresOriginallyEditedPoint() {
        let manager = UndoManager()
        manager.groupsByEvent = false
        let box = ChannelsBox(.identity)
        let harness = Harness(width: 90, height: 40, undoManager: manager)
        func view() -> some View {
            ChannelCurveEditorPanel(
                "Curves",
                channels: Binding(get: { box.value }, set: { box.value = $0 }),
                isPresented: .constant(true))
        }

        harness.frame(view())
        let frame = harness.frame(view())

        // Focus point 0's `out` slider on Red and step it up (0.0 -> 0.01).
        guard let outRow = frame.lines.firstIndex(where: { $0.stripped.contains("out") }) else {
            Issue.record("No `out` row found")
            return
        }
        let outStripped = frame.lines[outRow].stripped
        let sliderX = outStripped.distance(
            from: outStripped.startIndex, to: outStripped.range(of: "out")!.upperBound) + 4
        harness.click(x: sliderX, y: outRow) { harness.frame(view()) }
        harness.press(KeyEvent(key: .right))
        harness.frame(view())

        #expect(box.value.red != .identity)
        #expect(manager.canUndo)

        // Advance selection to point 1 (▶ does not register an undo step), then undo once.
        // In the row of buttons: a slider has a ▶ too, which changes a value.
        guard let nextRow = frame.lines.firstIndex(where: { $0.stripped.contains("−") && $0.stripped.contains("▶") }),
              let nextRange = frame.lines[nextRow].stripped.range(of: "▶")
        else {
            Issue.record("No ▶ button found")
            return
        }
        let nextX = frame.lines[nextRow].stripped.distance(
            from: frame.lines[nextRow].stripped.startIndex, to: nextRange.lowerBound)
        harness.click(x: nextX, y: nextRow) { harness.frame(view()) }

        manager.undo()
        harness.frame(view())

        #expect(box.value.red == .identity, "Undo failed to restore point 0: \(box.value.red.points)")
    }

    @Test("Switching channels via RadioButton and undoing both steps restores Red without corrupting Green")
    func channelCurveUndoAcrossChannelSwitchPreservesGreen() {
        let manager = UndoManager()
        manager.groupsByEvent = false
        let box = ChannelsBox(.identity)
        let harness = Harness(width: 90, height: 40, undoManager: manager)
        func view() -> some View {
            ChannelCurveEditorPanel(
                "Curves",
                channels: Binding(get: { box.value }, set: { box.value = $0 }),
                isPresented: .constant(true))
        }

        harness.frame(view())
        let frame = harness.frame(view())

        guard let outRow = frame.lines.firstIndex(where: { $0.stripped.contains("out") }) else {
            Issue.record("No `out` row found")
            return
        }
        let outStripped = frame.lines[outRow].stripped
        let sliderX = outStripped.distance(
            from: outStripped.startIndex, to: outStripped.range(of: "out")!.upperBound) + 4
        harness.click(x: sliderX, y: outRow) { harness.frame(view()) }
        harness.press(KeyEvent(key: .right))
        harness.frame(view())

        // Switch active channel to Green ("G") via RadioButtonGroup, then undo RadioButton + Slider.
        guard let channelRow = frame.lines.firstIndex(where: { $0.stripped.contains("R") && $0.stripped.contains("G") }),
              let gRange = frame.lines[channelRow].stripped.range(of: "G")
        else {
            Issue.record("No channel radio row found")
            return
        }
        let gX = frame.lines[channelRow].stripped.distance(
            from: frame.lines[channelRow].stripped.startIndex, to: gRange.lowerBound)
        harness.click(x: gX, y: channelRow) { harness.frame(view()) }

        // Step 1 undoes the RadioButton selection change; Step 2 undoes the Red slider edit.
        manager.undo()
        harness.frame(view())
        manager.undo()
        harness.frame(view())

        #expect(box.value.red == .identity, "Undo failed to restore the red channel: \(box.value.red.points)")
        #expect(box.value.green == .identity, "Undo corrupted the green channel: \(box.value.green.points)")
    }

    @Test("Undoing a ToneCurveEditorPanel position edit after selecting another stop restores the edited stop")
    func toneCurveUndoRestoresOriginallyEditedStop() {
        let manager = UndoManager()
        manager.groupsByEvent = false
        let box = StopsBox([
            ToneStop(at: 0.0, to: .rgb(0, 0, 0)),
            ToneStop(at: 0.8, to: .rgb(255, 255, 255)),
        ])
        let harness = Harness(width: 90, height: 50, undoManager: manager)
        func view() -> some View {
            ToneCurveEditorPanel(
                "Tone",
                stops: Binding(get: { box.value }, set: { box.value = $0 }),
                isPresented: .constant(true))
        }

        harness.frame(view())
        let frame = harness.frame(view())

        // Adjust Position slider of stop 0 (starts at tone 0.0 -> step right once).
        guard let posRow = frame.lines.firstIndex(where: { $0.stripped.contains("Position") }) else {
            Issue.record("No Position row found")
            return
        }
        let posStripped = frame.lines[posRow].stripped
        let sliderX = posStripped.distance(
            from: posStripped.startIndex, to: posStripped.range(of: "Position")!.upperBound) + 4
        harness.click(x: sliderX, y: posRow) { harness.frame(view()) }
        harness.press(KeyEvent(key: .right))
        harness.frame(view())

        #expect((box.value[0].position ?? 0) > 0)
        #expect(manager.canUndo)

        // Select stop 1 using the ▶ button, then undo.
        // In the row of buttons: a slider has a ▶ too, which changes a value.
        guard let nextRow = frame.lines.firstIndex(where: { $0.stripped.contains("−") && $0.stripped.contains("▶") }),
              let nextRange = frame.lines[nextRow].stripped.range(of: "▶")
        else {
            Issue.record("No ▶ button found")
            return
        }
        let nextX = frame.lines[nextRow].stripped.distance(
            from: frame.lines[nextRow].stripped.startIndex, to: nextRange.lowerBound)
        harness.click(x: nextX, y: nextRow) { harness.frame(view()) }

        manager.undo()
        harness.frame(view())

        #expect(ToneCurveEditorPanel.column(forTone: ToneCurveEditorPanel.position(of: box.value[0])) == 0)
        #expect(
            ToneCurveEditorPanel.column(forTone: ToneCurveEditorPanel.position(of: box.value[1]))
                == ToneCurveEditorPanel.column(forTone: 0.8),
            "Undo overwrote stop 1's position")
    }

    /// The column of the first cell of the slider on the row captioned `caption`.
    private func sliderX(captioned caption: String, row: Int, in frame: FrameBuffer) -> Int? {
        let line = frame.lines[row].stripped
        guard let range = line.range(of: caption) else { return nil }
        return line.distance(from: line.startIndex, to: range.upperBound) + 4
    }

    /// Clicks the ▶ button, which selects the next stop or point.
    private func selectNext(_ harness: Harness, in frame: FrameBuffer, render: () -> FrameBuffer) {
        guard let row = frame.lines.firstIndex(where: { $0.stripped.contains("▶") }),
              let range = frame.lines[row].stripped.range(of: "▶")
        else {
            Issue.record("No ▶ button found")
            return
        }
        let line = frame.lines[row].stripped
        harness.click(x: line.distance(from: line.startIndex, to: range.lowerBound), y: row, render: render)
    }

    @Test("Undoing a ToneCurveEditorPanel stop moved past a neighbour puts back that stop, not the neighbour")
    func toneCurveUndoAfterReorderRestoresTheMovedStop() throws {
        let manager = UndoManager()
        manager.groupsByEvent = false
        let original = [
            ToneStop(at: 0.0, to: .rgb(0, 0, 0)),
            ToneStop(at: 0.3, to: .rgb(128, 128, 128)),
            ToneStop(at: 0.8, to: .rgb(255, 255, 255)),
        ]
        let box = StopsBox(original)
        let harness = Harness(width: 90, height: 50, undoManager: manager)
        func view() -> some View {
            ToneCurveEditorPanel(
                "Tone",
                stops: Binding(get: { box.value }, set: { box.value = $0 }),
                isPresented: .constant(true))
        }

        harness.frame(view())
        let frame = harness.frame(view())
        selectNext(harness, in: frame) { harness.frame(view()) }
        let row = try #require(frame.lines.firstIndex { $0.stripped.contains("Position") })
        let x = try #require(sliderX(captioned: "Position", row: row, in: frame))
        harness.click(x: x, y: row) { harness.frame(view()) }
        // The grey stop goes to the far end, past the white one.
        harness.press(KeyEvent(key: .end))
        harness.frame(view())
        #expect(box.value.last?.to == .rgb(128, 128, 128), "\(box.value)")

        var steps = 0
        let maxUndoSteps = 100
        while manager.canUndo, steps < maxUndoSteps {
            steps += 1
            manager.undo()
            harness.frame(view())
        }
        #expect(!manager.canUndo, "undo stack did not drain within \(maxUndoSteps) steps")
        #expect(box.value == original)
    }

    @Test("Undoing a ChannelCurveEditorPanel point moved past a neighbour puts back that point, not the neighbour")
    func channelCurveUndoAfterReorderRestoresTheMovedPoint() throws {
        let manager = UndoManager()
        manager.groupsByEvent = false
        let original = ASCIIToneCurve.Channels(
            red: ASCIIToneCurve.Ramp([(0, 0), (0.3, 0.5), (0.8, 0.9)]), green: .identity, blue: .identity)
        let box = ChannelsBox(original)
        let harness = Harness(width: 90, height: 40, undoManager: manager)
        func view() -> some View {
            ChannelCurveEditorPanel(
                "Curves",
                channels: Binding(get: { box.value }, set: { box.value = $0 }),
                isPresented: .constant(true))
        }

        harness.frame(view())
        let frame = harness.frame(view())
        let outRow = try #require(frame.lines.firstIndex { $0.stripped.contains("out") })
        let x = try #require(sliderX(captioned: "in", row: outRow - 1, in: frame))
        harness.click(x: x, y: outRow - 1) { harness.frame(view()) }
        // The first point goes to the far end, past the other two.
        harness.press(KeyEvent(key: .end))
        harness.frame(view())
        #expect(box.value.red.points.last?.output == 0, "\(box.value.red.points)")

        var steps = 0
        let maxUndoSteps = 100
        while manager.canUndo, steps < maxUndoSteps {
            steps += 1
            manager.undo()
            harness.frame(view())
        }
        #expect(!manager.canUndo, "undo stack did not drain within \(maxUndoSteps) steps")
        #expect(box.value == original, "\(box.value.red.points)")
    }
}
