//  🖥️ TUI — A Terminal UI framework for Swift
//  SceneOverlayAndPopupModalTests.swift
//
//  Created by Testing
//  License: MIT

import Testing

@testable import TUIApp
import TUICore
@testable import TUIFoundation
@testable import TUIView

private struct DummyCyclable: Cyclable, Sendable {
    let id: String
    let name: String
}

@MainActor
@Suite("SceneOverlay background isolation and popup modal shortcut gating", .serialized)
struct SceneOverlayAndPopupModalTests {

    @Test("InputHandler does not fire page keyboard shortcuts while an escape-claiming popup grabs input")
    func popupEscapeClaimBlocksPageShortcuts() {
        let statusBar = StatusBarState()
        statusBar.escapeLabelOverride = "Close menu"
        statusBar.escapeClaimGrabsInput = true

        let shortcuts = KeyboardShortcutRegistry()
        var fired = 0
        shortcuts.register(KeyboardShortcut("n", modifiers: .control)) { fired += 1 }

        let handler = InputHandler(
            statusBar: statusBar,
            keyEventDispatcher: KeyEventDispatcher(),
            focusManager: FocusManager(),
            paletteManager: ThemeManager(items: [DummyCyclable(id: "p", name: "p")]),
            appearanceManager: ThemeManager(items: [DummyCyclable(id: "a", name: "a")]),
            keyboardShortcuts: shortcuts,
            dragAndDropSession: nil,
            onQuit: {},
            onSuspend: {}
        )

        _ = handler.handle(KeyEvent(key: .character("n"), ctrl: true))
        #expect(fired == 0, "page shortcut must not fire while an escape-claiming popup grabs input")
    }

    @Test("_SceneOverlayHost isolates background content when a SceneOverlay is presenting")
    func sceneOverlayHostIsolatesBackgroundWhenPresenting() {
        let storage = StateStorage()
        let focus = FocusManager()
        let overlay = SceneOverlay(
            key: "dialog", configuration: SceneConfiguration(), view: AnyView(Text("Dialog").focusable()))
        let host = _SceneOverlayHost(
            content: Text("Background").focusable(),
            overlays: [overlay])

        var context = RenderContext(availableWidth: 40, availableHeight: 10)
        var env = context.environment
        env.stateStorage = storage
        env.focusManager = focus
        context = context.withEnvironment(env)

        storage.beginRenderPass()
        focus.beginRenderPass()
        _ = TUIView.renderToBuffer(host, context: context)
        focus.endRenderPass()

        // Only the presenting overlay's focusable should register on the live focus manager;
        // the background content must be isolated while presenting.
        #expect(focus.registrationCount == 1, "expected only presenting overlay focusable, got \(focus.registrationCount)")
    }
}
