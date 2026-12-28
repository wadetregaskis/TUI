//  🖥️ TUI — A Terminal UI framework for Swift
//  StatusBarSystemItemsModifierTests.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import Testing

import TUIChrome
@testable import TUIFoundation
@testable import TUITestSupport

@Suite("StatusBarSystemItemsModifier")
struct StatusBarSystemItemsModifierTests {
    @Test("Default shows only quit item")
    func defaultShowsOnlyQuit() {
        let statusBar = StatusBarState()
        #expect(statusBar.showSystemItems == true)
        #expect(statusBar.showThemeItem == false)
        #expect(statusBar.showAppearanceItem == false)

        let items = statusBar.currentSystemItems
        #expect(items.count == 1)
        #expect(items.first?.shortcut == Shortcut.quit)
    }

    @Test("Theme item can be enabled")
    func themeItemEnabled() {
        let statusBar = StatusBarState()
        statusBar.showThemeItem = true

        let items = statusBar.currentSystemItems
        #expect(items.count == 2)
        #expect(items.contains { $0.shortcut == Shortcut.quit })
        #expect(items.contains { $0.shortcut == "t" })
    }

    @Test("Appearance item can be enabled")
    func appearanceItemEnabled() {
        let statusBar = StatusBarState()
        statusBar.showAppearanceItem = true

        let items = statusBar.currentSystemItems
        #expect(items.count == 2)
        #expect(items.contains { $0.shortcut == Shortcut.quit })
        #expect(items.contains { $0.shortcut == "a" })
    }

    @Test("Both theme and appearance can be enabled")
    func bothItemsEnabled() {
        let statusBar = StatusBarState()
        statusBar.showThemeItem = true
        statusBar.showAppearanceItem = true

        let items = statusBar.currentSystemItems
        #expect(items.count == 3)
        #expect(items.contains { $0.shortcut == Shortcut.quit })
        #expect(items.contains { $0.shortcut == "t" })
        #expect(items.contains { $0.shortcut == "a" })
    }

    /// The four tests above mutate a bare `StatusBarState`, so they cover the
    /// state's consumption of the flags and say nothing about the modifier.
    /// The test that stood here asserted `view is
    /// StatusBarSystemItemsModifier<Text>`, which the extension guarantees by
    /// construction — so the modifier's whole `Renderable` body was
    /// unexecuted, and swapping the theme and appearance assignments left
    /// every test in this file green.
    @MainActor
    @Test("Rendering the modifier publishes all four flags to the status bar")
    func renderingPublishesTheFlags() {
        let statusBar = StatusBarState()
        let context = makeRenderContext { environment, _ in
            environment.statusBar = statusBar
        }

        _ = renderToBuffer(
            Text("Test").statusBarSystemItems(
                theme: true, appearance: false, returnKey: false, escapeKey: true),
            context: context)

        // Asserted one flag at a time, and with the two pairs disagreeing:
        // a transposition inside either pair is invisible to any test that
        // turns them all on together. `returnKey`/`escapeKey` had never been
        // passed by any test at all.
        #expect(statusBar.showThemeItem)
        #expect(!statusBar.showAppearanceItem)
        #expect(!statusBar.showReturnItem)
        #expect(statusBar.showEscapeItem)
    }

    @MainActor
    @Test("The other assignment of each pair lands too")
    func flagsArePublishedInBothDirections() {
        let statusBar = StatusBarState()
        let context = makeRenderContext { environment, _ in
            environment.statusBar = statusBar
        }

        _ = renderToBuffer(
            Text("Test").statusBarSystemItems(
                theme: false, appearance: true, returnKey: true, escapeKey: false),
            context: context)

        #expect(!statusBar.showThemeItem)
        #expect(statusBar.showAppearanceItem)
        #expect(statusBar.showReturnItem)
        #expect(!statusBar.showEscapeItem)
    }

    @MainActor
    @Test("Leaving out the quit item, or undo's, hides it and leaves the key")
    func quitAndUndoHidden() {
        let statusBar = StatusBarState()
        let undoManager = UndoManager()
        undoManager.registerUndo(withTarget: undoManager) { _ in }
        statusBar.undoManager = undoManager
        let context = makeRenderContext { environment, _ in
            environment.statusBar = statusBar
        }
        func orders() -> [StatusBarItemOrder] { statusBar.currentSystemItems.map(\.order) }
        #expect(orders() == [.quit, .undo])

        statusBar.beginSceneRender()
        _ = renderToBuffer(Text("Page").statusBarSystemItems(quit: false), context: context)
        #expect(orders() == [.undo])
        #expect(statusBar.isQuitAllowed, "the key still quits")

        statusBar.beginSceneRender()
        _ = renderToBuffer(Text("Page").statusBarSystemItems(undo: false), context: context)
        #expect(orders() == [.quit])

        statusBar.beginSceneRender()
        _ = renderToBuffer(
            Text("Page").statusBarSystemItems(returnKey: false, escapeKey: false, quit: false, undo: false),
            context: context)
        #expect(!statusBar.hasItems, "and the bar goes")

        statusBar.beginSceneRender()
        #expect(orders() == [.quit, .undo], "back with the page")
    }

    @MainActor
    @Test("The choice goes with the view, and what the app set itself stays")
    func choiceGoesWithTheView() {
        let statusBar = StatusBarState()
        statusBar.showAppearanceItem = true
        let context = makeRenderContext { environment, _ in
            environment.statusBar = statusBar
        }
        statusBar.beginSceneRender()
        _ = renderToBuffer(Text("Settings").statusBarSystemItems(theme: true, returnKey: false), context: context)
        #expect(statusBar.showThemeItem)
        #expect(!statusBar.showAppearanceItem)
        #expect(!statusBar.showReturnItem)

        statusBar.beginSceneRender()
        _ = renderToBuffer(Text("Editor"), context: context)
        #expect(!statusBar.currentSystemItems.contains { $0.shortcut == "t" })
        #expect(statusBar.showAppearanceItem, "the app's own")
        #expect(statusBar.showReturnItem)
    }

    @MainActor
    @Test("The content renders through the modifier, with or without a status bar")
    func contentPassesThrough() {
        let context = makeRenderContext { environment, _ in
            environment.statusBar = StatusBarState()
        }
        let plain = renderToBuffer(Text("Test"), context: context)
        #expect(
            renderToBuffer(Text("Test").statusBarSystemItems(theme: true), context: context).lines
                == plain.lines)

        // The `guard let statusBar` fallback: no bar in the environment is not
        // an error, and the content must still draw.
        var barless = EnvironmentValues()
        barless.focusManager = FocusManager()
        let barlessContext = RenderContext(
            availableWidth: 80, availableHeight: 24, environment: barless,
            tuiContext: TUIContext())
        #expect(barlessContext.environment.statusBar == nil)
        #expect(
            renderToBuffer(Text("Test").statusBarSystemItems(theme: true), context: barlessContext)
                .lines == plain.lines)
    }

    @MainActor
    @Test("Measuring the modifier changes no flags")
    func measuringHasNoSideEffects() {
        // What the `sizeThatFits` comment claims — "the toggle side-effects
        // stay render-only". A measure pass draws nothing, so a flag set
        // during one would publish a bar the frame never showed. The
        // protection is that `sizeThatFits` measures the child rather than
        // calling `renderToBuffer`, which is exactly the line a refactor
        // would collapse.
        let statusBar = StatusBarState()
        var context = makeRenderContext { environment, _ in
            environment.statusBar = statusBar
        }
        context.isMeasuring = true

        let modified = Text("Test").statusBarSystemItems(
            theme: true, appearance: true, returnKey: false, escapeKey: false)
        let size = measureChild(
            modified, proposal: ProposedViewSize(width: 80, height: 24), context: context)

        #expect(!statusBar.showThemeItem)
        #expect(!statusBar.showAppearanceItem)
        #expect(statusBar.showReturnItem, "the defaults are untouched, not merely unset")
        #expect(statusBar.showEscapeItem)
        // And it measures as its content, which is why it may skip the render.
        #expect(
            size == measureChild(
                Text("Test"), proposal: ProposedViewSize(width: 80, height: 24), context: context))
    }
}
