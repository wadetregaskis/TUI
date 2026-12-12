//  🖥️ TUI — A Terminal UI framework for Swift
//  NavigationStackReturnTests.swift
//
//  Coming back down a NavigationStack: the focus a level held, the root's
//  `@State`, and the ways back (Escape, `dismiss()`), including when the stack
//  is disabled or hidden. Split from NavigationStackTests.swift, which keeps
//  the path, the bar and the links.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUIFoundation
@testable import TUINavigation
@testable import TUITestSupport

/// Going back: what a level had when it was left is what it has when it is
/// shown again, and every way back pops only what it should.
@MainActor
@Suite("NavigationStack going back")
struct NavigationStackReturnTests {

    private struct Item: Hashable {
        let name: String
    }

    // MARK: - Focus across a push

    /// A frame with the run loop's own pass bracketing, so focus registration
    /// and `@State` behave as they do live.
    private func frame(
        _ view: some View, tui: TUIContext, fm: FocusManager
    ) -> [String] {
        var env = EnvironmentValues()
        env.focusManager = fm
        env.applyRuntimeServices(from: tui)
        let context = RenderContext(
            availableWidth: 40, availableHeight: 12, environment: env, tuiContext: tui)
        tui.stateStorage.beginRenderPass()
        fm.beginRenderPass()
        let lines = renderToBuffer(view, context: context).lines.map(\.stripped)
        fm.endRenderPass()
        tui.stateStorage.endRenderPass()
        return lines
    }

    @Test("Coming back from a screen restores the focus the level was holding")
    func popRestoresTheFocusOfTheLevelReturnedTo() {
        // The bug: every level's controls registered in one section, so a pop
        // put the focus on whichever registered FIRST. Walk into the second
        // planet and back, and you were on the first one.
        var path: [Item] = []
        let binding = Binding(get: { path }, set: { path = $0 })
        let view = NavigationStack(path: binding) {
            VStack(alignment: .leading, spacing: 0) {
                Button("alpha") {}.focusID("link-alpha")
                Button("beta") {}.focusID("link-beta")
            }
            .navigationDestination(for: Item.self) { item in
                Button("inside \(item.name)") {}.focusID("link-inside")
            }
        }
        let tui = TUIContext()
        let fm = FocusManager()

        _ = frame(view, tui: tui, fm: fm)
        fm.focus(id: "link-beta")
        _ = frame(view, tui: tui, fm: fm)
        #expect(fm.isFocused(id: "link-beta"), "the second link took the focus")

        // Push: the screen's own control takes the focus, in its own section.
        path = [Item(name: "one")]
        let pushed = frame(view, tui: tui, fm: fm)
        #expect(pushed.contains { $0.contains("inside one") }, "the screen is up: \(pushed)")
        #expect(fm.isFocused(id: "link-inside"), "the screen's control has the focus")

        // Pop: the level returned to gets its own focus back.
        path = []
        _ = frame(view, tui: tui, fm: fm)
        #expect(
            fm.isFocused(id: "link-beta"),
            "the pop landed somewhere else — focus memory per depth is the point")
    }

    @Test("A pushed screen does not re-take the focus from a dialog over it")
    func pushedScreenDoesNotFightAnOverlay() {
        // Activating a focus section is a TRANSITION — it remembers the section
        // it leaves, drops the focus and restores this one's memory. The stack
        // was doing it on every render pass, so an alert or sheet presented
        // from a pushed screen lost the focus again on every frame: its control
        // was focused for under a frame, a field in it was torn down and
        // restarted continuously, and the loop spun at the frame cap.
        var path: [Item] = []
        let binding = Binding(get: { path }, set: { path = $0 })
        // A sibling section stands in for the overlay: what matters is that it
        // is registered every pass (as a presented modal's is) and active.
        let view = VStack(alignment: .leading, spacing: 0) {
            NavigationStack(path: binding) {
                Button("root") {}.focusID("root")
                    .navigationDestination(for: Item.self) { _ in
                        Button("screen") {}.focusID("screen")
                    }
            }
            Button("in overlay") {}.focusID("overlay-button")
                .focusSection("overlay")
        }
        let tui = TUIContext()
        let fm = FocusManager()

        path = [Item(name: "one")]
        _ = frame(view, tui: tui, fm: fm)
        #expect(fm.isFocused(id: "screen"), "the pushed screen took the focus")

        // The overlay takes the focus, the way a presented modal does.
        fm.activateSection(id: "overlay")
        #expect(fm.isActiveSection("overlay"), "the overlay is active to begin with")

        _ = frame(view, tui: tui, fm: fm)
        #expect(
            fm.isActiveSection("overlay"),
            "the stack took the active section back on a steady frame")
    }

    // MARK: - Going back

    /// A root that counts its own renders in `@State`, so the test can tell
    /// whether the state survived a push or was rebuilt from its default.
    private struct CountingRoot: View {
        @State private var visits = 0

        var body: some View {
            Text("visits: \(visits)")
                .onAppear { visits += 1 }
        }
    }

    @Test("The root's @State survives a push and is still there on the way back")
    func rootStateSurvivesAPush() {
        // This is the whole reason the root keeps rendering while a screen is
        // pushed. `endRenderPass` prunes the state of anything that did not
        // render this frame — so a stack that simply stopped drawing its root
        // would hand back a freshly-defaulted root, losing a scroll position, a
        // selection, or a half-filled form. The counter stands in for all of
        // those: it must not restart.
        let tuiContext = TUIContext()
        let focusManager = FocusManager()
        var path = NavigationPath()
        let binding = Binding(get: { path }, set: { path = $0 })

        func frame() -> [String] {
            var environment = EnvironmentValues()
            environment.focusManager = focusManager
            environment.applyRuntimeServices(from: tuiContext)
            let context = RenderContext(
                availableWidth: 30, availableHeight: 8,
                environment: environment, tuiContext: tuiContext)

            tuiContext.preferences.beginRenderPass()
            tuiContext.stateStorage.beginRenderPass()
            tuiContext.renderCache.beginRenderPass()
            focusManager.beginRenderPass()
            let buffer = renderToBuffer(
                NavigationStack(path: binding) {
                    CountingRoot()
                        .navigationDestination(for: Item.self) { Text("detail: \($0.name)") }
                }, context: context)
            focusManager.endRenderPass()
            tuiContext.stateStorage.endRenderPass()
            tuiContext.renderCache.removeInactive()
            return buffer.lines.map(\.stripped)
        }

        // Frame 1 draws before `onAppear` runs, so the count it shows is the
        // pre-increment 0; frame 2 settles at 1.
        _ = frame()
        #expect(frame().contains { $0.contains("visits: 1") })

        path.append(Item(name: "one"))
        let pushed = frame()
        #expect(pushed.contains { $0.contains("detail: one") })

        path.removeLast()
        // Still 1: `onAppear` did not fire a second time, so the root was never
        // torn down — and the count it is showing is the one it had before.
        #expect(frame().contains { $0.contains("visits: 1") })
    }

    @Test("Escape pops the top screen")
    func escapePops() {
        var path = NavigationPath()
        path.append(Item(name: "one"))
        let binding = Binding(get: { path }, set: { path = $0 })
        let context = makeRenderContext(width: 40, height: 10)

        _ = renderToBuffer(
            NavigationStack(path: binding) {
                Text("root")
                    .navigationDestination(for: Item.self) { Text("detail: \($0.name)") }
            }, context: context)

        // The stack claims ESC for the status bar (so the bar says what the key
        // does now) and registers the handler that acts on it.
        #expect(context.environment.statusBar?.escapeLabelOverride != nil)
        // …but only lightly: a pushed screen is not a modal, so the app's other
        // shortcuts must keep working behind it.
        #expect(context.environment.statusBar?.escapeClaimGrabsInput == false)

        #expect(context.environment.keyEventDispatcher?.dispatch(KeyEvent(key: .escape)) == true)
        #expect(path.isEmpty)
    }

    @Test("dismiss() pops from inside a pushed screen")
    func dismissPops() {
        // SwiftUI's `\.dismiss` means "undo the presentation you are in". At the
        // top level of a TUI app that is quitting; here it must mean back.
        struct Screen: View {
            @Environment(\.dismiss) private var dismiss
            let onRender: (DismissAction) -> Void

            var body: some View {
                Text("screen").onAppear { onRender(dismiss) }
            }
        }

        var path = NavigationPath()
        path.append(Item(name: "one"))
        let binding = Binding(get: { path }, set: { path = $0 })
        var captured: DismissAction?

        _ = renderToBuffer(
            NavigationStack(path: binding) {
                Text("root")
                    .navigationDestination(for: Item.self) { _ in
                        Screen { captured = $0 }
                    }
            }, context: makeRenderContext(width: 40, height: 10))

        #expect(captured != nil)
        captured?()
        #expect(path.isEmpty)
    }

    @Test("A disabled or hidden NavigationStack neither claims Escape nor pops, and go-back label follows locale")
    func disabledOrHiddenStackIgnoresEscapeAndLocalizesGoBack() {
        var path = NavigationPath()
        path.append(Item(name: "one"))
        let binding = Binding(get: { path }, set: { path = $0 })

        for hide in [false, true] {
            let context = makeRenderContext(width: 40, height: 10)
            let stack = NavigationStack(path: binding) {
                Text("root").navigationDestination(for: Item.self) { Text("detail: \($0.name)") }
            }
            if hide {
                _ = renderToBuffer(stack.hidden(), context: context)
            } else {
                _ = renderToBuffer(stack.disabled(true), context: context)
            }
            #expect(context.environment.statusBar?.escapeLabelOverride == nil)
            #expect(context.environment.keyEventDispatcher?.dispatch(KeyEvent(key: .escape)) == false)
            #expect(path.count == 1, "disabled/hidden stack must not pop on Escape")
        }

        var germanContext = makeRenderContext(width: 40, height: 10)
        germanContext.environment.locale = Locale(identifier: "de")
        _ = renderToBuffer(
            NavigationStack(path: binding) {
                Text("root").navigationDestination(for: Item.self) { Text("detail: \($0.name)") }
            },
            context: germanContext)
        let expected = LocalizationService.shared.frameworkReading(
            LocalizationKey.StatusBar.goBack.rawValue, in: "de"
        ).text
        #expect(germanContext.environment.statusBar?.escapeLabelOverride == expected)
    }
}
