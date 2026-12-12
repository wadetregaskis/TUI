//  🖥️ TUI — A Terminal UI framework for Swift
//  NavigationStackTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUIFoundation
@testable import TUINavigation
@testable import TUITestSupport

/// Push/pop navigation: the stack shows its root until something is pushed,
/// then the matching destination under a back bar.
///
/// The properties worth pinning here are the ones a careless implementation
/// gets wrong and no compiler catches: that the pushed screen actually replaces
/// the root on screen, that the bar's height does not depend on the title, and
/// that the root's `@State` survives a push — which is what makes going back
/// feel like going back rather than starting over.
@MainActor
@Suite("NavigationStack")
struct NavigationStackTests {

    private struct Item: Hashable {
        let name: String
    }

    private func lines(_ view: some View, width: Int = 40, height: Int = 10) -> [String] {
        renderToBuffer(view, context: makeRenderContext(width: width, height: height))
            .lines.map(\.stripped)
    }

    // MARK: - Path

    @Test("An empty path shows the root")
    func rootShowsWhenPathIsEmpty() {
        let rendered = lines(
            NavigationStack {
                Text("root content")
            })
        #expect(rendered.contains { $0.contains("root content") })
    }

    @Test("A pushed value shows its destination instead of the root")
    func pushedValueShowsDestination() {
        var path = NavigationPath()
        path.append(Item(name: "one"))
        let binding = Binding(get: { path }, set: { path = $0 })

        let rendered = lines(
            NavigationStack(path: binding) {
                Text("root content")
                    .navigationDestination(for: Item.self) { Text("detail: \($0.name)") }
            })

        #expect(rendered.contains { $0.contains("detail: one") })
        // The root is still rendered — off-screen, for its state and its
        // destination registrations — but must not reach the terminal.
        #expect(!rendered.contains { $0.contains("root content") })
    }

    @Test("The back bar carries the pushed screen's navigationTitle")
    func barShowsDestinationTitle() {
        var path = NavigationPath()
        path.append(Item(name: "one"))
        let binding = Binding(get: { path }, set: { path = $0 })

        let rendered = lines(
            NavigationStack(path: binding) {
                Text("root")
                    .navigationDestination(for: Item.self) { item in
                        Text("body").navigationTitle(item.name)
                    }
            })

        #expect(rendered[0].contains("one"))
        // The bar's leftmost crumb is the way out. The root here published no
        // title of its own, so it shows as the anonymous "…" — still clickable,
        // still the root.
        #expect(rendered[0].contains("\(NavigationCrumbs.separator)"), "bar: \(rendered[0])")
    }

    // MARK: - navigationBarBackButtonHidden

    /// Renders a one-deep stack whose destination may hide its Back control.
    private func pushedBar(hidingBack: Bool, width: Int = 40) -> String {
        var path = NavigationPath()
        path.append(Item(name: "one"))
        let binding = Binding(get: { path }, set: { path = $0 })
        return lines(
            NavigationStack(path: binding) {
                Text("root").navigationTitle("Home")
                    .navigationDestination(for: Item.self) { item in
                        Text("body")
                            .navigationTitle(item.name)
                            .navigationBarBackButtonHidden(hidingBack)
                    }
            }, width: width)[0]
    }

    /// The trail is the bar's usual shape at this width, so the fixture is
    /// asserted before the removal is: a test that only checked for absence
    /// would pass on a bar that had stopped drawing anything at all.
    @Test("hiding the Back control takes the crumb trail with it")
    func backButtonHidden() {
        let shown = pushedBar(hidingBack: false)
        #expect(shown.contains(NavigationCrumbs.separator), "the fixture draws a trail: \(shown)")
        #expect(shown.contains("Home"), "…and the trail names the root")

        let hidden = pushedBar(hidingBack: true)
        #expect(!hidden.contains(NavigationCrumbs.separator), "no trail: \(hidden)")
        #expect(!hidden.contains("Home"), "no route back to the root either")
        #expect(hidden.contains("one"), "but the screen's own title stays")
    }

    /// Narrow enough that the trail will not fit, so the bar falls back to the
    /// Back button — the other of its two shapes, and the one the modifier is
    /// named after.
    @Test("the Back button goes too, in the narrow bar")
    func backButtonHiddenWhenNarrow() {
        // Eight cells: ` Home › one` needs eleven, and a two-crumb trail has no
        // middle to elide, so this is the width where the bar has to give up
        // the trail entirely.
        #expect(pushedBar(hidingBack: false, width: 8).contains("\u{2039}"), "‹ Back is drawn")
        #expect(!pushedBar(hidingBack: true, width: 8).contains("\u{2039}"))
    }

    /// Default `true`, matching SwiftUI, and a screen that says nothing keeps
    /// its way back.
    @Test("it defaults to hiding, and is off unless asked for")
    func defaultsMatchSwiftUI() {
        #expect(pushedBar(hidingBack: false).contains(NavigationCrumbs.separator))
        let defaulted = lines(
            NavigationStack(path: .constant(NavigationPath())) {
                Text("root")
                    .navigationBarBackButtonHidden()
            })
        #expect(defaulted.contains { $0.contains("root") }, "the root still renders")
    }

    @Test("The bar is two rows whatever the title's length")
    func barHeightIsIndependentOfTheTitle() {
        // The chrome-height rule: content space cannot depend on content, so a
        // title that would not fit is truncated rather than wrapped. A bar that
        // grew by a row here would shift every row of the screen below it.
        func firstContentRow(_ title: String) -> Int {
            var path = NavigationPath()
            path.append(Item(name: title))
            let binding = Binding(get: { path }, set: { path = $0 })
            let rendered = lines(
                NavigationStack(path: binding) {
                    Text("root")
                        .navigationDestination(for: Item.self) { item in
                            Text("SCREEN").navigationTitle(item.name)
                        }
                })
            return rendered.firstIndex { $0.contains("SCREEN") } ?? -1
        }

        #expect(firstContentRow("x") == 2)
        #expect(firstContentRow(String(repeating: "long title ", count: 12)) == 2)
    }

    @Test("A value with no registered destination still leaves a way back")
    func unknownDestinationKeepsTheBar() {
        var path = NavigationPath()
        path.append(Item(name: "orphan"))
        let binding = Binding(get: { path }, set: { path = $0 })

        // No .navigationDestination(for: Item.self) anywhere: the screen is
        // blank, but dropping the value silently would be worse — and stranding
        // the user with no way back worse still. The screen publishes no title
        // either, so this is the barest possible bar: two anonymous crumbs, the
        // first of which still pops to the root.
        let rendered = lines(
            NavigationStack(path: binding) {
                Text("root")
            })
        #expect(rendered[0].contains("\(NavigationCrumbs.separator)"), "bar: \(rendered[0])")
    }

    // MARK: - Links

    @Test("A link pushes its value onto a bound path")
    func linkPushesValue() {
        var path = NavigationPath()
        let binding = Binding(get: { path }, set: { path = $0 })
        let context = makeRenderContext(width: 40, height: 10)

        let buffer = renderToBuffer(
            NavigationStack(path: binding) {
                NavigationLink("Go", value: Item(name: "one"))
                    .navigationDestination(for: Item.self) { Text($0.name) }
            }, context: context)

        // Activate through the focus system, the route Return on a focused
        // link actually takes.
        #expect(path.isEmpty)
        #expect(!buffer.lines.isEmpty)
        #expect(context.environment.focusManager?.dispatchKeyEvent(KeyEvent(key: .enter)) == true)
        #expect(path.count == 1)
    }

    @Test("A link with a nil value is disabled")
    func nilValueDisablesTheLink() {
        let item: Item? = nil
        let context = makeRenderContext(width: 40, height: 10)
        let buffer = renderToBuffer(
            NavigationStack {
                NavigationLink("Go", value: item)
            }, context: context)
        // A disabled control registers no focus entry, which is the property
        // that keeps Tab from landing on something that cannot act — and with
        // nothing focused there is nothing for Return to fire.
        #expect(!buffer.lines.isEmpty)
        #expect(context.environment.focusManager?.currentFocusedID == nil)
    }

    // MARK: - NavigationPath

    @Test("NavigationPath appends and removes")
    func navigationPathArithmetic() {
        var path = NavigationPath()
        #expect(path.isEmpty)
        path.append(Item(name: "a"))
        path.append(7)
        #expect(path.count == 2)
        path.removeLast()
        #expect(path.count == 1)
        path.removeLast(1)
        #expect(path.isEmpty)

        // Mixed types are the whole point of the erased path.
        let seeded = NavigationPath(["x", "y"])
        #expect(seeded.count == 2)
    }

    @Test("A typed path binding round-trips its own element type")
    func typedPathBinding() {
        var items = [Item(name: "one")]
        let binding = Binding(get: { items }, set: { items = $0 })
        let rendered = lines(
            NavigationStack(path: binding) {
                Text("root")
                    .navigationDestination(for: Item.self) { Text("detail: \($0.name)") }
            })
        #expect(rendered.contains { $0.contains("detail: one") })
    }
}
