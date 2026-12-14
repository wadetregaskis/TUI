//  🖥️ TUI — A Terminal UI framework for Swift
//  DisabledAlertAndDialogDragTests.swift
//
//  Verifies that environment-disabled alerts and modal dialogs ignore
//  actions and pointer drag/resize regions.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIChrome
@testable import TUICore
@testable import TUIFoundation
@testable import TUIPresentation
@testable import TUIStrings
import TUITesting
@testable import TUITestSupport
@testable import TUIView

@MainActor
@Suite("Disabled alert actions and dialog drag")
struct DisabledAlertAndDialogDragTests {
    @Test("AlertActions honors .disabled(true) and .environment(\\.isEnabled, false) around buttons")
    func alertActionsHonorEnvironmentDisabled() {
        let tui = TUIContext()
        let disabledView = Group {
            Button("Cancelled", role: .cancel) {}
        }.disabled(true)
        let actions = alertActions(
            from: disabledView, in: RenderContext(availableWidth: 40, availableHeight: 10, tuiContext: tui))
        #expect(actions.count == 1)
        #expect(actions.first?.isDisabled == true)

        let envDisabled = Button("Env", role: .cancel) {}.environment(\.isEnabled, false)
        let envActions = alertActions(
            from: envDisabled, in: RenderContext(availableWidth: 40, availableHeight: 10, tuiContext: tui))
        #expect(envActions.count == 1)
        #expect(envActions.first?.isDisabled == true)
    }

    /// `.disabled(true)` written on the actions themselves was honoured
    /// before; written further out, on what presents the alert, it reaches the
    /// actions only through their context's environment, which was not read.
    @Test("AlertActions honours a .disabled(true) above the actions, one button or several")
    func alertActionsHonourDisabledAbove() {
        var disabledAbove = RenderContext(availableWidth: 40, availableHeight: 10, tuiContext: TUIContext())
        disabledAbove.environment.isEnabled = false

        let one = alertActions(from: Button("Only", role: .cancel) {}, in: disabledAbove)
        #expect(one.map(\.isDisabled) == [true] as [Bool])

        let several = alertActions(
            from: Group {
                Button("Keep") {}
                Button("Cancel", role: .cancel) {}
            }, in: disabledAbove)
        #expect(several.map(\.isDisabled) == [true, true] as [Bool])
    }

    @Test("Disabled DialogDrag ignores pointer drag/resize hit regions")
    func disabledDialogDragRegistersNoGrabRegions() {
        let modal = Text("Base")
            .modal(isPresented: .constant(true)) {
                Dialog(title: "DisabledDrag") {
                    Text("Body")
                }
                .userResizable()
            }
            .disabled(true)

        let tui = TUIContext()
        let focusManager = FocusManager()
        var environment = EnvironmentValues()
        environment.focusManager = focusManager
        environment.applyRuntimeServices(from: tui)
        environment.terminalWidth = 50
        environment.terminalHeight = 16
        environment.overlayContentHeight = 14
        let context = RenderContext(availableWidth: 50, availableHeight: 16, environment: environment, tuiContext: tui)

        tui.mouseEventDispatcher.beginRenderPass()
        tui.stateStorage.beginRenderPass()
        focusManager.beginRenderPass()
        let buffer = renderToBuffer(modal, context: context)
        let composited = buffer.compositingOverlays(maxWidth: 50, maxHeight: 16, palette: environment.palette)
        focusManager.endRenderPass()
        tui.stateStorage.endRenderPass()

        tui.mouseEventDispatcher.setRegions(composited.hitTestRegions)

        // Click on the top border (title row) and drag; disabled DialogDrag must not move.
        let topRow = composited.lines.firstIndex { $0.stripped.contains("DisabledDrag") } ?? 0
        let leftCol = composited.lines[topRow].stripped.firstIndex(of: "╭")
            .map { composited.lines[topRow].stripped.distance(from: composited.lines[topRow].stripped.startIndex, to: $0) }
            ?? 0

        _ = tui.mouseEventDispatcher.dispatch(
            MouseEvent(button: .left, phase: .pressed, x: leftCol + 1, y: topRow))
        _ = tui.mouseEventDispatcher.dispatch(
            MouseEvent(button: .left, phase: .dragged, x: leftCol + 6, y: topRow + 2))
        _ = tui.mouseEventDispatcher.dispatch(
            MouseEvent(button: .left, phase: .released, x: leftCol + 6, y: topRow + 2))

        tui.mouseEventDispatcher.beginRenderPass()
        tui.stateStorage.beginRenderPass()
        focusManager.beginRenderPass()
        let after = renderToBuffer(modal, context: context)
            .compositingOverlays(maxWidth: 50, maxHeight: 16, palette: environment.palette)
        focusManager.endRenderPass()
        tui.stateStorage.endRenderPass()
        let topRowAfter = after.lines.firstIndex { $0.stripped.contains("DisabledDrag") } ?? -1
        #expect(topRowAfter == topRow, "Disabled modal should not drag from row \(topRow) to \(topRowAfter)")
    }
}
