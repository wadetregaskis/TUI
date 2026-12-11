//  🖥️ TUI — A Terminal UI framework for Swift
//  ColorPickerHexAndPanelStateTests.swift
//
//  Covers ignoring bare `0x`/`#` prefixes during live hex channel entry,
//  target-isolated Undo on `GradientEditorPanel`'s selected stop, and resetting
//  `_EditorPanelChrome.Session.applied` when content re-appears.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUIColorPicker
@testable import TUICore
@testable import TUIFoundation
@testable import TUIStyling
@testable import TUITestSupport

@MainActor
@Suite("ColorPicker hex entry, GradientEditorPanel undo, and panel chrome state", .rendersEnglishUI)
struct ColorPickerHexAndPanelStateTests {

    @MainActor
    private final class Harness {
        let tui = TUIContext()
        let focus = FocusManager()
        let manager: UndoManager?
        let width: Int
        let height: Int

        init(width: Int = 70, height: Int = 45, undoManager: UndoManager? = nil) {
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
            environment.lifecycle?.beginRenderPass()
            focus.beginRenderPass()
            let buffer = renderToBuffer(view, context: context)
            focus.endRenderPass()
            let composited = buffer.compositingOverlays(
                maxWidth: width, maxHeight: height, palette: environment.palette)
            tui.mouseEventDispatcher.setRegions(composited.hitTestRegions)
            environment.lifecycle?.endRenderPass()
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

        func click(_ label: String, in buffer: FrameBuffer, render: () -> FrameBuffer) -> Bool {
            guard let row = buffer.lines.firstIndex(where: { $0.stripped.contains(label) }),
                  let range = buffer.lines[row].stripped.range(of: label)
            else { return false }
            let x = buffer.lines[row].stripped.distance(from: buffer.lines[row].stripped.startIndex, to: range.lowerBound)
                + label.count / 2
            click(x: x, y: row, render: render)
            return true
        }

        func press(_ event: KeyEvent) {
            focus.dispatchKeyEvent(event)
        }
    }

    @Test("Backspacing 0xFF down to 0x in _ChannelRow's hex field does not slam the channel to 0")
    func backspacingToBarePrefixPreservesChannelValue() {
        var channel = 255.0
        let binding = Binding(get: { channel }, set: { channel = $0 })
        let harness = Harness(width: 60, height: 10)
        func view() -> some View {
            _ChannelRow(label: "R", idBase: "red", binding: binding, range: 0...255)
        }

        harness.frame(view())
        let frame = harness.frame(view())
        guard let hexRow = frame.lines.firstIndex(where: { $0.stripped.contains("0xFF") }),
              let hexRange = frame.lines[hexRow].stripped.range(of: "0xFF")
        else {
            Issue.record("No 0xFF field found in \(frame.lines.map(\.stripped))")
            return
        }
        // Click at the end of "0xFF" so the caret lands after the last 'F'.
        let endX = frame.lines[hexRow].stripped.distance(
            from: frame.lines[hexRow].stripped.startIndex, to: hexRange.upperBound) - 1
        harness.click(x: endX, y: hexRow) { harness.frame(view()) }

        // Move caret to end if needed and backspace twice: "0xFF" -> "0xF" -> "0x".
        harness.press(KeyEvent(key: .end))
        harness.frame(view())
        harness.press(KeyEvent(key: .backspace))
        harness.frame(view())
        #expect(channel == 15)

        harness.press(KeyEvent(key: .backspace))
        harness.frame(view())
        #expect(channel == 15, "Bare 0x prefix slammed channel value to \(channel)")

        // Typing "0" then commits 0 as expected.
        harness.press(KeyEvent(character: "0"))
        harness.frame(view())
        #expect(channel == 0)
    }

    @Test("Undoing a GradientEditorPanel colour edit after selecting another stop restores the edited stop")
    func gradientUndoRestoresOriginallyEditedStop() throws {
        let manager = UndoManager()
        manager.groupsByEvent = false
        var ramp = Gradient(colors: [.rgb(255, 0, 0), .rgb(0, 0, 255)])
        let harness = Harness(width: 70, height: 45, undoManager: manager)
        func view() -> some View {
            GradientEditorPanel(
                gradient: Binding(get: { ramp }, set: { ramp = $0 }),
                isPresented: .constant(true))
        }

        harness.frame(view())
        let frame = harness.frame(view())

        // Focus Red slider of stop 0 and step it down (255 -> 254).
        guard let redRow = frame.lines.firstIndex(where: { $0.stripped.contains("R") && $0.stripped.contains("0xFF") }),
              let rRange = frame.lines[redRow].stripped.range(of: "R")
        else {
            Issue.record("No Red channel row found in \(frame.lines.map(\.stripped))")
            return
        }
        let sliderX = frame.lines[redRow].stripped.distance(
            from: frame.lines[redRow].stripped.startIndex, to: rRange.upperBound) + 4
        harness.click(x: sliderX, y: redRow) { harness.frame(view()) }
        try #require(ramp.stops[0].color != .rgb(255, 0, 0))
        try #require(manager.canUndo)

        // Click stop 1's swatch in the stop strip (`Button` registers no undo step), then undo.
        guard let chipRow = frame.lines.firstIndex(where: { $0.stripped.contains("███") && !$0.stripped.contains("0x") }) else {
            Issue.record("No stop chip row found in \(frame.lines.map(\.stripped))")
            return
        }
        let chipLine = frame.lines[chipRow].stripped
        guard let secondChip = chipLine.range(of: "███", options: .backwards) else {
            Issue.record("Second stop chip not found in \(chipLine)")
            return
        }
        let chipX = chipLine.distance(from: chipLine.startIndex, to: secondChip.lowerBound) + 1
        harness.click(x: chipX, y: chipRow) { harness.frame(view()) }

        manager.undo()
        harness.frame(view())

        #expect(ramp.stops[0].color == .rgb(255, 0, 0), "Undo did not restore stop 0")
        #expect(ramp.stops[1].color == .rgb(0, 0, 255), "Undo overwrote stop 1's colour")
    }

    @Test("_EditorPanelChrome resets applied flag when content re-appears after Done")
    func editorPanelChromeResetsAppliedOnReappear() throws {
        struct ModalHost: View {
            let value: Binding<Int>
            let presented: Binding<Bool>
            var body: some View {
                Text("background")
                    .modal(isPresented: presented) {
                        _EditorPanelChrome(title: "Edit", edited: value, isPresented: presented) {
                            Text("value \(value.wrappedValue) — a body wide enough to name")
                        }
                    }
            }
        }

        var value = 10
        var presented = true
        let harness = Harness(width: 60, height: 20)
        func view() -> some View {
            ModalHost(
                value: Binding(get: { value }, set: { value = $0 }),
                presented: Binding(get: { presented }, set: { presented = $0 }))
        }

        harness.frame(view())
        let first = harness.frame(view())
        value = 42
        try #require(harness.click("Done", in: first) { harness.frame(view()) })
        #expect(presented == false)
        harness.frame(view())
        #expect(value == 42)

        // Re-present the modal, edit again, then Cancel -> must restore 42, not keep 99.
        presented = true
        harness.frame(view())
        let second = harness.frame(view())
        value = 99
        try #require(harness.click("Cancel", in: second) { harness.frame(view()) })
        #expect(presented == false)
        harness.frame(view())
        #expect(value == 42, "Cancel on second appearance left edited value \(value) instead of restoring 42")
    }
}
