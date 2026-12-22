//  🖥️ TUI — A Terminal UI framework for Swift
//  NavigationBindingDestinationTests.swift
//
//  `navigationDestination(isPresented:)` and `(item:)` — the destinations
//  driven by a binding rather than by a pushed value.
//
//  The whole substance is the TWO-WAY link, and the state that makes it
//  possible: "flag true, screen not on the path" is ambiguous — it is both *the
//  app just asked for this* and *the user just went Back* — so the modifier has
//  to remember whether it was the one that pushed. Without that memory a Back
//  press pushes the screen straight back on, which is the case below that would
//  otherwise never terminate.
//
//  The stack is bound to a `NavigationPath`, which such a screen never enters
//  (as in SwiftUI): the path stays empty while the screen is up, and Back is
//  Escape, as the user presses it.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIFoundation
import TUINavigation
@testable import TUITestSupport

@MainActor
@Suite("Binding-driven navigation destinations")
struct NavigationBindingDestinationTests {

    private struct Item: Hashable {
        let name: String
    }

    /// A live stack across frames: one `TUIContext`, so `@State` (and the
    /// modifier's own did-push memory) persists the way it does in the run
    /// loop.
    @MainActor
    private final class Fixture {
        let tui = TUIContext()
        var path = NavigationPath()
        var showing = false
        var item: Item?

        @discardableResult
        func frame(_ build: () -> some View) -> [String] {
            // The run loop's per-frame reset, so `back()` reaches only this
            // frame's handlers.
            tui.keyEventDispatcher.clearHandlers()
            var env = EnvironmentValues()
            env.focusManager = FocusManager()
            env.applyRuntimeServices(from: tui)
            let context = RenderContext(
                availableWidth: 40, availableHeight: 10, environment: env, tuiContext: tui)
            tui.stateStorage.beginRenderPass()
            let lines = renderToBuffer(build(), context: context).lines.map(\.stripped)
            tui.stateStorage.endRenderPass()
            return lines
        }

        /// What Back does: Escape, offered to the last frame's handlers.
        func back() {
            #expect(tui.keyEventDispatcher.dispatch(KeyEvent(key: .escape)), "nothing took Escape")
        }

        func booleanStack() -> some View {
            NavigationStack(path: Binding(get: { self.path }, set: { self.path = $0 })) {
                Text("root")
                    .navigationDestination(
                        isPresented: Binding(get: { self.showing }, set: { self.showing = $0 })
                    ) {
                        Text("pushed screen")
                    }
            }
        }

        func itemStack() -> some View {
            NavigationStack(path: Binding(get: { self.path }, set: { self.path = $0 })) {
                Text("root")
                    .navigationDestination(
                        item: Binding(get: { self.item }, set: { self.item = $0 })
                    ) { item in
                        Text("about \(item.name)")
                    }
            }
        }
    }

    @Test("Two stacked destinations keep separate screens and memories")
    func stackedDestinationsAreIndependent() {
        // Stacked modifiers render at ONE identity, so the identity path
        // alone is not unique to an instance: a shared token let the outer
        // modifier pop what the inner pushed every frame, and a shared
        // didPush box meant Back was never reported — the outer wrote false
        // before the inner read it, re-pushing forever.
        let fixture = Fixture()
        var showingB = false

        func stacked() -> some View {
            NavigationStack(path: Binding(get: { fixture.path }, set: { fixture.path = $0 })) {
                Text("root")
                    .navigationDestination(
                        isPresented: Binding(
                            get: { fixture.showing }, set: { fixture.showing = $0 })
                    ) { Text("screen A") }
                    .navigationDestination(
                        isPresented: Binding(get: { showingB }, set: { showingB = $0 })
                    ) { Text("screen B") }
            }
        }

        fixture.frame(stacked)
        fixture.showing = true
        _ = fixture.frame(stacked)
        // A second settled frame: the outer modifier must not pop A's screen
        // or report A dismissed.
        let lines = fixture.frame(stacked)
        #expect(lines.contains { $0.contains("screen A") }, "\(lines)")
        #expect(fixture.showing, "the outer modifier reported A popped")
        #expect(!showingB)

        // Both at once: each token owns its own screen; B pushed above A.
        showingB = true
        _ = fixture.frame(stacked)
        let both = fixture.frame(stacked)
        #expect(both.contains { $0.contains("screen B") }, "\(both)")
        #expect(fixture.showing && showingB)
    }

    @Test("Setting the flag pushes the screen; clearing it pops")
    func flagDrivesThePath() {
        let fixture = Fixture()

        var lines = fixture.frame(fixture.booleanStack)
        #expect(lines.contains { $0.contains("root") })
        #expect(fixture.path.isEmpty)

        fixture.showing = true
        // The frame that notices the flag pushes; the frame after it draws the
        // screen — the path is read before the modifier runs.
        fixture.frame(fixture.booleanStack)
        lines = fixture.frame(fixture.booleanStack)
        #expect(lines.contains { $0.contains("pushed screen") }, "\(lines)")
        #expect(fixture.path.isEmpty, "the screen is not one of the app's values")

        fixture.showing = false
        fixture.frame(fixture.booleanStack)
        #expect(fixture.path.isEmpty)
        lines = fixture.frame(fixture.booleanStack)
        #expect(lines.contains { $0.contains("root") }, "\(lines)")
    }

    /// The case the did-push memory exists for. A pop the modifier did not ask
    /// for has to read as "the user left", not as "the flag is still true, push
    /// it again" — and this asserts BOTH: the flag clears, and the screen stays
    /// off across the frames that follow.
    @Test("Popping the screen clears the flag instead of pushing it back")
    func poppingClearsTheFlag() {
        let fixture = Fixture()
        fixture.showing = true
        fixture.frame(fixture.booleanStack)
        let up = fixture.frame(fixture.booleanStack)
        #expect(up.contains { $0.contains("pushed screen") }, "\(up)")

        fixture.back()

        fixture.frame(fixture.booleanStack)
        #expect(!fixture.showing, "the pop was reported back to the app")
        for _ in 0..<3 { fixture.frame(fixture.booleanStack) }
        let after = fixture.frame(fixture.booleanStack)
        #expect(!after.contains { $0.contains("pushed screen") }, "and it stayed off: \(after)")
    }

    /// The did-push memory has to stay inside navigation's own reserved slot
    /// range whatever else shares the identity.
    @Test("A crowded identity does not push the did-push memory onto a neighbour")
    func didPushSurvivesACrowdedIdentity() {
        let fixture = Fixture()

        // Ten claimants of the shared per-identity counter ahead of the
        // destination, and a `.userResizable()` whose own focus-id box sits at
        // the slot the eleventh claim would reach. All at ONE identity:
        // `Renderable` modifiers push none of their own.
        func stack() -> some View {
            NavigationStack(path: Binding(get: { fixture.path }, set: { fixture.path = $0 })) {
                Text("root")
                    .navigationDestination(
                        isPresented: Binding(
                            get: { fixture.showing }, set: { fixture.showing = $0 })
                    ) { Text("pushed screen") }
                    .onChange(of: 0) { _, _ in }
                    .onChange(of: 1) { _, _ in }
                    .onChange(of: 2) { _, _ in }
                    .onChange(of: 3) { _, _ in }
                    .onChange(of: 4) { _, _ in }
                    .onChange(of: 5) { _, _ in }
                    .onChange(of: 6) { _, _ in }
                    .onChange(of: 7) { _, _ in }
                    .onChange(of: 8) { _, _ in }
                    .onChange(of: 9) { _, _ in }
                    .userResizable()
            }
        }

        fixture.showing = true
        fixture.frame(stack)
        let up = fixture.frame(stack)
        #expect(up.contains { $0.contains("pushed screen") }, "\(up)")

        fixture.back()
        fixture.frame(stack)
        #expect(!fixture.showing, "the pop was reported back to the app")
        for _ in 0..<3 { fixture.frame(stack) }
        let after = fixture.frame(stack)
        #expect(!after.contains { $0.contains("pushed screen") }, "and it stayed off: \(after)")
    }

    /// A destination written on a PUSHED screen. A pop straight to the root
    /// takes that screen off too, so its modifier stops rendering and cannot
    /// notice that its own screen went: SwiftUI still sets the flag back to
    /// false, and so must the stack. Left true, the next visit to the screen
    /// pushed the destination straight back on.
    @Test("A pop to the root clears a flag set on a pushed screen")
    func popToRootClearsAPushedScreensFlag() {
        let fixture = Fixture()
        func stack() -> some View {
            NavigationStack(path: Binding(get: { fixture.path }, set: { fixture.path = $0 })) {
                Text("root")
                    .navigationDestination(for: Item.self) { item in
                        Text("screen \(item.name)")
                            .navigationDestination(
                                isPresented: Binding(
                                    get: { fixture.showing }, set: { fixture.showing = $0 })
                            ) { Text("detail") }
                    }
            }
        }

        fixture.frame(stack)
        fixture.path.append(Item(name: "S"))
        fixture.frame(stack)
        fixture.showing = true
        fixture.frame(stack)
        #expect(fixture.path.count == 1, "the screen is not one of the app's values")
        var lines = fixture.frame(stack)
        #expect(lines.contains { $0.contains("detail") }, "\(lines)")

        // A breadcrumb to the root, or the app emptying its path.
        fixture.path = NavigationPath()
        for _ in 0..<2 { fixture.frame(stack) }
        #expect(!fixture.showing, "the pop to the root was not reported to the app")

        // Back to the screen: the destination stays down.
        fixture.path.append(Item(name: "S"))
        for _ in 0..<3 { fixture.frame(stack) }
        lines = fixture.frame(stack)
        #expect(fixture.path.count == 1, "the destination pushed itself again")
        #expect(lines.contains { $0.contains("screen S") }, "\(lines)")
    }

    @Test("A pop of one level clears a flag set on the screen below")
    func popOneLevelClearsAPushedScreensFlag() {
        let fixture = Fixture()
        func stack() -> some View {
            NavigationStack(path: Binding(get: { fixture.path }, set: { fixture.path = $0 })) {
                Text("root")
                    .navigationDestination(for: Item.self) { item in
                        Text("screen \(item.name)")
                            .navigationDestination(
                                isPresented: Binding(
                                    get: { fixture.showing }, set: { fixture.showing = $0 })
                            ) { Text("detail") }
                    }
            }
        }

        fixture.path.append(Item(name: "S"))
        fixture.frame(stack)
        fixture.showing = true
        fixture.frame(stack)
        #expect(fixture.path.count == 1, "the screen is not one of the app's values")

        // The app takes the screen's value off.
        fixture.path.removeLast()
        for _ in 0..<3 { fixture.frame(stack) }
        #expect(!fixture.showing, "the pop was not reported to the app")
        #expect(fixture.path.isEmpty)
        let lines = fixture.frame(stack)
        #expect(lines.contains { $0.contains("root") }, "the destination pushed itself again: \(lines)")
    }

    @Test("item: pushes a screen built from the value, and nil pops it")
    func itemDrivesThePath() {
        let fixture = Fixture()

        fixture.frame(fixture.itemStack)
        #expect(fixture.path.isEmpty)

        fixture.item = Item(name: "Ada")
        fixture.frame(fixture.itemStack)
        let lines = fixture.frame(fixture.itemStack)
        #expect(lines.contains { $0.contains("about Ada") }, "\(lines)")
        #expect(fixture.path.isEmpty, "the screen is not one of the app's values")

        fixture.item = nil
        fixture.frame(fixture.itemStack)
        #expect(fixture.path.isEmpty)
    }

    @Test("Popping an item screen clears the item")
    func poppingClearsTheItem() {
        let fixture = Fixture()
        fixture.item = Item(name: "Ada")
        fixture.frame(fixture.itemStack)
        let up = fixture.frame(fixture.itemStack)
        #expect(up.contains { $0.contains("about Ada") }, "\(up)")

        fixture.back()
        fixture.frame(fixture.itemStack)
        #expect(fixture.item == nil, "the pop emptied the item")
        for _ in 0..<3 { fixture.frame(fixture.itemStack) }
        let after = fixture.frame(fixture.itemStack)
        #expect(!after.contains { $0.contains("about Ada") }, "\(after)")
    }

    @Test("The screen is rebuilt each frame, so it sees current state")
    func destinationStaysFresh() {
        let fixture = Fixture()
        var caption = "first"
        func stack() -> some View {
            NavigationStack(path: Binding(get: { fixture.path }, set: { fixture.path = $0 })) {
                Text("root")
                    .navigationDestination(
                        isPresented: Binding(
                            get: { fixture.showing }, set: { fixture.showing = $0 })
                    ) {
                        Text(caption)
                    }
            }
        }

        fixture.showing = true
        fixture.frame(stack)
        var lines = fixture.frame(stack)
        #expect(lines.contains { $0.contains("first") }, "\(lines)")

        caption = "second"
        lines = fixture.frame(stack)
        #expect(lines.contains { $0.contains("second") }, "a stale screen would still say first: \(lines)")
    }

    // MARK: - Clearing the binding from a pushed screen

    /// A stack whose pushed screen "S" declares a destination of its own, by
    /// flag or by item.
    private func nestedStack(_ fixture: Fixture, byItem: Bool) -> some View {
        NavigationStack(path: Binding(get: { fixture.path }, set: { fixture.path = $0 })) {
            Text("root")
                .navigationDestination(for: Item.self) { item in
                    if byItem {
                        Text("screen \(item.name)")
                            .navigationDestination(
                                item: Binding(get: { fixture.item }, set: { fixture.item = $0 })
                            ) { Text("detail \($0.name)") }
                    } else {
                        Text("screen \(item.name)")
                            .navigationDestination(
                                isPresented: Binding(get: { fixture.showing }, set: { fixture.showing = $0 })
                            ) { Text("detail") }
                    }
                }
        }
    }

    /// A destination written on a PUSHED screen, closed by the app: a "Done"
    /// button in the detail that sets the flag to false, or the app clearing
    /// it once a save has finished. The screen the modifier is on is covered by
    /// the detail and is not rendered, so the modifier could not see the flag
    /// go: the detail stayed up, and only Back left it.
    @Test("Clearing a flag set on a pushed screen pops the screen it pushed")
    func clearingAPushedScreensFlagPops() {
        let fixture = Fixture()
        func stack() -> some View { nestedStack(fixture, byItem: false) }

        fixture.frame(stack)
        fixture.path.append(Item(name: "S"))
        fixture.frame(stack)
        fixture.showing = true
        fixture.frame(stack)
        var lines = fixture.frame(stack)
        #expect(lines.contains { $0.contains("detail") }, "\(lines)")

        fixture.showing = false
        fixture.frame(stack)
        lines = fixture.frame(stack)
        #expect(!lines.contains { $0.contains("detail") }, "the detail stayed up: \(lines)")
        #expect(lines.contains { $0.contains("screen S") }, "\(lines)")
        #expect(fixture.path.count == 1, "the screen it was pushed from stays")
        #expect(!fixture.showing)

        // And the flag pushes it again, as it did the first time.
        fixture.showing = true
        fixture.frame(stack)
        lines = fixture.frame(stack)
        #expect(lines.contains { $0.contains("detail") }, "\(lines)")
    }

    @Test("Setting an item on a pushed screen to nil pops the screen it pushed")
    func clearingAPushedScreensItemPops() {
        let fixture = Fixture()
        func stack() -> some View { nestedStack(fixture, byItem: true) }

        fixture.frame(stack)
        fixture.path.append(Item(name: "S"))
        fixture.frame(stack)
        fixture.item = Item(name: "A")
        fixture.frame(stack)
        var lines = fixture.frame(stack)
        #expect(lines.contains { $0.contains("detail A") }, "\(lines)")

        fixture.item = nil
        fixture.frame(stack)
        lines = fixture.frame(stack)
        #expect(!lines.contains { $0.contains("detail") }, "the detail stayed up: \(lines)")
        #expect(lines.contains { $0.contains("screen S") }, "\(lines)")
        #expect(fixture.path.count == 1, "the screen it was pushed from stays")
    }
}
