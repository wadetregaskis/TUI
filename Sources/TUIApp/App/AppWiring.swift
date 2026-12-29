//  🖥️ TUI — A Terminal UI framework for Swift
//  AppWiring.swift
//
//  Shared collaborator assembly for AppRunner and HeadlessApp so the real app
//  and the headless harness wire the same services, overlays, undo manager,
//  and five-layer input chain.
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUICore
import TUIFoundation
import TUIView

// MARK: - App Wiring

/// Collaborators shared by `AppRunner` and `HeadlessApp`.
///
/// Centralises construction of the status bar, focus manager, theme managers,
/// built-in overlays (`QuitPrompt`, `KeyboardShortcutOverlay`, `SettingsPanel`),
/// undo wiring, and `InputHandler` assembly so the live runner and the headless
/// harness cannot drift.
@MainActor
internal struct AppWiring {
    let statusBar: StatusBarState
    let focusManager: FocusManager
    let paletteManager: ThemeManager<any Palette>
    let appearanceManager: ThemeManager<Appearance>
    let quitPrompt: QuitPrompt
    let shortcutOverlay: KeyboardShortcutOverlay
    let settingsPanel: SettingsPanel

    /// - Parameters:
    ///   - appState: The app's render-invalidation state.
    ///   - triggersThemeRenders: Whether palette and appearance changes ask
    ///     `appState` for a new frame (`true` for a live runner, `false` for a
    ///     headless harness whose frames are driven explicitly).
    init(appState: AppState, triggersThemeRenders: Bool) {
        let requestFrame: @Sendable () -> Void = { [appState] in appState.setNeedsRender() }
        let noOp: @Sendable () -> Void = {}
        let themeRenderTrigger = triggersThemeRenders ? requestFrame : noOp
        // No style assignment on `statusBar`: the bars' default lives on the
        // window's chrome state, and an app picks another with
        // `Scene.windowToolbarStyle(_:)`.
        self.statusBar = StatusBarState(appState: appState)
        self.focusManager = FocusManager()
        self.paletteManager = ThemeManager(items: PaletteRegistry.all, renderTrigger: themeRenderTrigger)
        self.appearanceManager = ThemeManager(items: AppearanceRegistry.all, renderTrigger: themeRenderTrigger)
        self.quitPrompt = QuitPrompt(requestFrame: requestFrame)
        self.shortcutOverlay = KeyboardShortcutOverlay(requestFrame: requestFrame)
        self.settingsPanel = SettingsPanel(requestFrame: requestFrame)
    }

    /// Hands `undoManager` to everything that uses it: the environment
    /// (`\.undoManager`, through `tuiContext`), the input chain's undo and redo
    /// keys, and the status bar's undo and redo items.
    func attachUndoManager(_ undoManager: UndoManager, to tuiContext: TUIContext) {
        tuiContext.undoManager = undoManager
        statusBar.undoManager = undoManager
        statusBar.undoKeys = tuiContext.undoKeys
    }

    /// Attaches the shared quit prompt, shortcut overlay, and settings panel to
    /// `scenes`.
    func attachOverlays(to scenes: ScenePresenter) {
        scenes.quitPrompt = quitPrompt
        scenes.shortcutOverlay = shortcutOverlay
        scenes.settingsPanel = settingsPanel
    }

    /// Builds the five-layer key-dispatch chain over this wiring's
    /// collaborators and `tuiContext`.
    func makeInputHandler(
        tuiContext: TUIContext,
        onQuit: @escaping @MainActor () -> Void,
        onSuspend: @escaping @MainActor () -> Void = {},
        quitKey: @escaping @MainActor () -> UInt8?,
        onQuitKey: @escaping @MainActor () -> Void,
        quitByteAliasing: @escaping @MainActor () -> TerminalClient.QuitByteAliases = { .all },
        onShowOutput: @escaping @MainActor () -> Void = {}
    ) -> InputHandler {
        InputHandler(
            statusBar: statusBar,
            keyEventDispatcher: tuiContext.keyEventDispatcher,
            focusManager: focusManager,
            paletteManager: paletteManager,
            appearanceManager: appearanceManager,
            keyboardShortcuts: tuiContext.keyboardShortcuts,
            dragAndDropSession: tuiContext.dragAndDropSession,
            tooltipState: tuiContext.tooltipState,
            mouseEventDispatcher: tuiContext.mouseEventDispatcher,
            unhandledKeyBell: tuiContext.terminalBell,
            shortcutOverlay: shortcutOverlay,
            settingsPanel: settingsPanel,
            onQuit: onQuit,
            onSuspend: onSuspend,
            undoManager: tuiContext.undoManager,
            undoKeys: tuiContext.undoKeys,
            screenSelection: tuiContext.screenSelection,
            quitKey: quitKey,
            onQuitKey: onQuitKey,
            quitPrompt: quitPrompt,
            quitByteAliasing: quitByteAliasing,
            onRedraw: { [appState = tuiContext.appState] in appState.setNeedsScreenRepaint() },
            onShowOutput: onShowOutput
        )
    }
}
