//  🖥️ TUI — A Terminal UI framework for Swift
//  SearchPresentationTests.swift
//
//  `searchFocused(_:)` / `searchFocused(_:equals:)` and
//  `searchable(text:isPresented:…)`, through the real input chain: the
//  search field's focus and presentation follow the bindings both ways.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
import TUISearch
import TUITesting
@testable import TUITestSupport

/// What the page holds, by reference so the bindings a frame built reach it.
private final class Probe {
    var query = "hello"
    var presented = false
    var focus: FocusState<Bool>.Binding?
    var pressed = 0

    var text: Binding<String> { Binding(get: { self.query }, set: { self.query = $0 }) }
    var isPresented: Binding<Bool> { Binding(get: { self.presented }, set: { self.presented = $0 }) }
}

private enum Area: Hashable { case search, list }

/// A searchable page whose field's focus is bound with `searchFocused`.
private struct FocusedPage: View {
    @FocusState private var searchFocused: Bool
    let probe: Probe

    var body: some View {
        probe.focus = $searchFocused
        return VStack { Button("Result") { probe.pressed += 1 } }
            .searchable(text: probe.text)
            .searchFocused($searchFocused)
    }
}

/// The same with a focus state of several values.
private struct ValuedPage: View {
    @FocusState private var area: Area?
    let seen: (Area?) -> Void

    var body: some View {
        seen(area)
        return VStack { Button("Result") {}.focused($area, equals: .list) }
            .searchable(text: .constant(""))
            .searchFocused($area, equals: .search)
    }
}

/// A searchable page and nothing more: a button for content, or text alone.
private struct PlainPage: View {
    let probe: Probe
    var hasControl = true

    var body: some View {
        VStack {
            if hasControl {
                Button("Result") { probe.pressed += 1 }
            } else {
                Text("Results")
            }
        }
        .searchable(text: probe.text)
    }
}

/// A button that opens a ``PlainPage`` in its own place, as an app's menu
/// opens a page: the focused button leaves as the page arrives.
private struct OpeningPage: View {
    @State private var opened = false
    let probe: Probe

    var body: some View {
        if opened {
            PlainPage(probe: probe)
        } else {
            Button("Open") { opened = true }
        }
    }
}

/// A searchable page presented through `isPresented`.
private struct PresentedPage: View {
    let probe: Probe

    var body: some View {
        VStack { Button("Result") { probe.pressed += 1 } }
            .searchable(text: probe.text, isPresented: probe.isPresented)
    }
}

/// What the searchable's content reads of the search, drawn, and a button
/// that ends it.
private struct SearchStatus: View {
    @Environment(\.isSearching) private var isSearching
    @Environment(\.dismissSearch) private var dismissSearch

    var body: some View {
        VStack {
            Text(isSearching ? "SEARCHING" : "IDLE")
            Button("Done") { dismissSearch() }
        }
    }
}

private enum Produce: Hashable { case fruit, vegetable }

/// A searchable page presented through `isPresented`, with scopes, whose
/// content shows `isSearching` and can end the search.
private struct ScopedPage: View {
    let probe: Probe
    @State private var scope = Produce.fruit

    var body: some View {
        SearchStatus()
            .searchable(text: probe.text, isPresented: probe.isPresented)
            .searchScopes($scope) {
                Text("Fruit").tag(Produce.fruit)
                Text("Vegetable").tag(Produce.vegetable)
            }
    }
}

@MainActor
@Suite("Search focus and presentation", .rendersEnglishUI)
struct SearchPresentationTests {
    @Test("searchFocused reads the field's focus and moves it")
    func searchFocusedBool() {
        let probe = Probe()
        let app = TestApp(width: 40, height: 12) { FocusedPage(probe: probe) }
        app.advance(by: .zero)
        #expect(probe.focus?.wrappedValue == false, "the focus starts in the content, not the field above it")

        probe.focus?.wrappedValue = true
        app.advance(by: .zero)
        #expect(probe.focus?.wrappedValue == true, "setting it moved the focus to the field")
        app.press(.tab)
        #expect(probe.focus?.wrappedValue == false, "Tab took the focus to the result")

        probe.focus?.wrappedValue = true
        app.advance(by: .zero)
        #expect(probe.focus?.wrappedValue == true, "setting it moved the focus back to the field")
        app.type("!")
        #expect(probe.query == "hello!", "and the field takes the typing")
    }

    /// The owner, 2026-10-28: Ctrl-F in a searchable context focuses the field.
    @Test("Find, ⌃F under the default command key, puts the keys in the search field from the content")
    func findFocusesTheField() {
        let probe = Probe()
        let app = TestApp(width: 40, height: 12) { FocusedPage(probe: probe) }
        app.advance(by: .zero)
        #expect(probe.focus?.wrappedValue == false, "sanity: the focus is on the result")
        app.press(.character("f"), modifiers: .control)
        #expect(probe.focus?.wrappedValue == true, "Find moved the focus to the field")
        app.type("!")
        #expect(probe.query == "hello!", "and the field takes the typing")
        #expect(probe.pressed == 0)
    }

    @Test("searchFocused(_:equals:) gives the field its value in a shared focus state")
    func searchFocusedEquals() {
        var last: Area?
        let app = TestApp(width: 40, height: 12) { ValuedPage { last = $0 } }
        app.advance(by: .zero)
        #expect(last == .list, "the focus starts in the content")
        app.press(.character("f"), modifiers: .control)
        #expect(last == .search)
        app.press(.tab)
        #expect(last == .list)
    }

    @Test("isPresented starts with the field's focus, and presenting from the app focuses the field")
    func isPresentedBothWays() async {
        let probe = Probe()
        let app = TestApp(width: 40, height: 12) { PresentedPage(probe: probe) }
        app.advance(by: .zero)
        #expect(!probe.presented, "the focus starts in the content, so search is not presented")
        app.press(.character("f"), modifiers: .control)
        #expect(probe.presented, "Find put the focus in the field, so search is presented")

        app.press(.tab)
        #expect(probe.presented, "the focus went to the results with a query: the search goes on, as on macOS")
        #expect(probe.query == "hello", "leaving the field is not cancelling the search")
        probe.presented = false
        app.advance(by: .zero)
        await Task.yield()
        app.advance(by: .zero)

        probe.presented = true
        app.advance(by: .zero)
        await Task.yield()
        app.advance(by: .zero)
        app.type("!")
        #expect(probe.query == "hello!", "presenting moved the focus to the field")
    }

    /// As macOS's does (`Tools/SwiftUIProbes/Search presentation past the
    /// field (Q-C)`): the app writing `false` ends the search and takes the
    /// focus out of the field, and the query stays.
    @Test("Ending the search from the app keeps the query and moves the focus on")
    func endingFromTheApp() async {
        let probe = Probe()
        let app = TestApp(width: 40, height: 12) { PresentedPage(probe: probe) }
        app.press(.character("f"), modifiers: .control)
        #expect(probe.presented)

        probe.presented = false
        app.advance(by: .zero)
        await Task.yield()
        app.advance(by: .zero)
        #expect(!probe.presented, "the search stays ended")
        #expect(probe.query == "hello", "the query stays")
        app.press(.enter)
        #expect(probe.pressed == 1, "and the focus moved on to the content")
    }

    // MARK: - Presented past the field (Q-C)

    // Each as measured on macOS 15.8.3: `Tools/SwiftUIProbes/Search
    // presentation past the field (Q-C)/`.

    @Test("With a query, the search stays presented with the focus in the results and in the scopes")
    func presentedPastTheField() {
        let probe = Probe()
        let app = TestApp(width: 50, height: 12) { ScopedPage(probe: probe) }
        app.press(.character("f"), modifiers: .control)
        #expect(probe.presented)
        #expect(app.screen.contains("SEARCHING"))

        app.press(.tab)
        #expect(app.screen.contains("Vegetable"), "sanity: the scopes show")
        #expect(probe.presented, "the focus is in the scopes")
        #expect(app.screen.contains("SEARCHING"))

        app.press(.tab)
        #expect(probe.presented, "the focus is in the results")
        #expect(app.screen.contains("SEARCHING"), "and isSearching says so")
        #expect(app.screen.contains("Vegetable"), "the scopes show while the search goes on")
        #expect(probe.query == "hello")
    }

    @Test("The focus leaving an empty field ends the search")
    func leavingAnEmptyFieldEnds() {
        let probe = Probe()
        probe.query = ""
        let app = TestApp(width: 50, height: 12) { ScopedPage(probe: probe) }
        app.press(.character("f"), modifiers: .control)
        #expect(probe.presented)
        app.press(.tab, times: 2)
        #expect(!probe.presented, "the focus left the field with nothing typed")
        #expect(app.screen.contains("IDLE"))
        #expect(!app.screen.contains("Vegetable"), "and the scopes went with the search")
    }

    @Test("Emptying the field by keys keeps the search until the focus leaves")
    func emptyingByKeysKeepsTheSearch() {
        let probe = Probe()
        let app = TestApp(width: 50, height: 12) { ScopedPage(probe: probe) }
        app.press(.character("f"), modifiers: .control)
        app.press(.character("u"), modifiers: .control)
        #expect(probe.query.isEmpty, "sanity: Ctrl-U emptied the field")
        #expect(probe.presented, "the field still has the focus")
        #expect(app.screen.contains("SEARCHING"))
        app.press(.tab, times: 2)
        #expect(!probe.presented, "the focus left the empty field")
    }

    @Test("Escape in the field empties it and ends the search")
    func escapeEndsThePresentation() {
        let probe = Probe()
        let app = TestApp(width: 50, height: 12) { ScopedPage(probe: probe) }
        app.press(.character("f"), modifiers: .control)
        app.press(.escape)
        #expect(probe.query.isEmpty)
        #expect(!probe.presented)
        #expect(app.screen.contains("IDLE"))
    }

    @Test("Escape in the results leaves the search alone")
    func escapeInTheResults() {
        let probe = Probe()
        let app = TestApp(width: 50, height: 12) { ScopedPage(probe: probe) }
        app.press(.character("f"), modifiers: .control)
        app.press(.tab, times: 2)
        #expect(probe.presented, "sanity: the focus is in the results, the search going on")
        app.press(.escape)
        #expect(probe.presented)
        #expect(probe.query == "hello")
        #expect(app.screen.contains("SEARCHING"))
    }

    @Test("The ✗ empties the field and ends the search, as macOS's cancel button does")
    func clearButtonEnds() throws {
        let probe = Probe()
        let app = TestApp(width: 50, height: 12) { ScopedPage(probe: probe) }
        app.press(.character("f"), modifiers: .control)
        #expect(probe.presented)
        try app.click("✗")
        #expect(probe.query.isEmpty)
        #expect(!probe.presented)
        #expect(app.screen.contains("IDLE"))
        #expect(!app.screen.contains("Vegetable"))
    }

    @Test("dismissSearch from the results empties the field and ends the search")
    func dismissSearchEnds() {
        let probe = Probe()
        let app = TestApp(width: 50, height: 12) { ScopedPage(probe: probe) }
        app.press(.character("f"), modifiers: .control)
        app.press(.tab, times: 2)
        #expect(probe.presented, "sanity: the focus is on Done, the search going on")
        app.press(.space)
        #expect(probe.query.isEmpty)
        #expect(!probe.presented)
        #expect(app.screen.contains("IDLE"))
        #expect(!app.screen.contains("Vegetable"))
    }

    @Test("The app ending the search from the results keeps the query and hides the scopes")
    func endingFromTheAppInTheResults() async {
        let probe = Probe()
        let app = TestApp(width: 50, height: 12) { ScopedPage(probe: probe) }
        app.press(.character("f"), modifiers: .control)
        app.press(.tab, times: 2)
        #expect(probe.presented)
        probe.presented = false
        app.advance(by: .zero)
        await Task.yield()
        app.advance(by: .zero)
        #expect(!probe.presented)
        #expect(probe.query == "hello")
        #expect(app.screen.contains("IDLE"))
        #expect(!app.screen.contains("Vegetable"), "the scopes show only while the search is under way")
    }

    /// The guarantee `searchPresentationToolbarBehavior(.avoidHidingContent)`
    /// asks for, asserted rather than the modifier's return: with search
    /// presented, what is above the field and the content below it are still
    /// drawn.
    @Test("Presenting search hides nothing around the field")
    func presentingHidesNothing() {
        let probe = Probe()
        let app = TestApp(width: 50, height: 12) {
            VStack {
                Text("Notes")
                VStack { Text("first result") }
                    .searchable(text: probe.text, isPresented: probe.isPresented, placement: .toolbarPrincipal)
                    .searchToolbarBehavior(.automatic)
            }
            .searchPresentationToolbarBehavior(.avoidHidingContent)
        }
        #expect(app.screen.contains("Notes"), "what is above the field is still drawn")
        #expect(app.screen.contains("first result"), "and so is the content")
        #expect(probe.presented, "search is presented: the field holds the focus")
    }

    // MARK: - Where the focus starts

    /// As on macOS, where a window's search field is in its toolbar
    /// (`Tools/SwiftUIProbes/Search field focus and Escape/`): the content's
    /// List or Table holds the focus as the window opens.
    @Test("The focus starts in the content, not in the search field above it")
    func focusStartsInTheContent() {
        let probe = Probe()
        let app = TestApp(width: 40, height: 12) { PlainPage(probe: probe) }
        app.press(.space)
        #expect(probe.pressed == 1, "Space pressed the content's button")
        #expect(probe.query == "hello", "and typed nothing into the field")
    }

    /// The focus that the opening button held goes on to the page that took
    /// its place, and the manager chooses where: the content, as at launch,
    /// not the field, which stood where the button did. The Example's Lists
    /// page, opened from its menu, started with the focus in its search field,
    /// which took the first Escape for itself (HUNT-ESCAPE).
    @Test("A page that takes the focused control's place gets the focus in its content, not its search field")
    func focusGoesToTheContentOfAPageInTheFocusedPlace() {
        let probe = Probe()
        let app = TestApp(width: 40, height: 12) { OpeningPage(probe: probe) }
        app.press(.space)
        #expect(app.screen.contains("Result"), "sanity: Space opened the page")
        app.press(.space)
        #expect(probe.pressed == 1, "Space pressed the content's button")
        #expect(probe.query == "hello", "and typed nothing into the field")
    }

    /// Where macOS opens such a window with no view focused, for a click on the
    /// field: a terminal has no pointer to count on (``AutomaticFocusDeclining``).
    @Test("With nothing to focus in the content, the search field takes the focus")
    func fieldFocusedWithoutContentControls() {
        let probe = Probe()
        let app = TestApp(width: 40, height: 12) { PlainPage(probe: probe, hasControl: false) }
        app.type("x")
        #expect(probe.query == "hellox")
    }

    // MARK: - Escape

    /// As macOS's search field's cancel operation does
    /// (`Tools/SwiftUIProbes/Search field focus and Escape/`), but for where
    /// the keyboard goes: to the content, where macOS leaves no view focused.
    @Test("Escape in the search field empties it and ends the search, the keyboard going to the content")
    func escapeEndsTheSearch() {
        let probe = Probe()
        let app = TestApp(width: 40, height: 12) { PlainPage(probe: probe) }
        app.press(.character("f"), modifiers: .control)
        app.type("x")
        #expect(probe.query == "hellox")
        app.press(.escape)
        #expect(probe.query.isEmpty)
        app.press(.space)
        #expect(probe.pressed == 1, "the content's button holds the keyboard")
    }

    @Test("Escape in an empty search field ends the search too")
    func escapeInAnEmptyField() {
        let probe = Probe()
        probe.query = ""
        let app = TestApp(width: 40, height: 12) { PlainPage(probe: probe) }
        app.press(.character("f"), modifiers: .control)
        app.press(.escape)
        app.press(.space)
        #expect(probe.pressed == 1, "the content's button holds the keyboard")
        #expect(probe.query.isEmpty, "and nothing was typed into the field")
    }

    @Test("Dismissing search with scopes and no content controls terminates cleanly")
    func dismissWithScopesAndNoContentControls() {
        enum Kind: Hashable { case fruit, veg }
        struct ScopedEmptyPage: View {
            let probe: Probe
            @State private var scope: Kind = .fruit
            var body: some View {
                Text("No focusable content")
                    .searchable(
                        text: Binding(get: { probe.query }, set: { probe.query = $0 }))
                    .searchScopes($scope) {
                        Text("Fruit").tag(Kind.fruit)
                        Text("Veg").tag(Kind.veg)
                    }
            }
        }
        let probe = Probe()
        let app = TestApp(width: 40, height: 12) { ScopedEmptyPage(probe: probe) }
        app.press(.character("f"), modifiers: .control)
        app.press(.escape)
        #expect(probe.query.isEmpty, "dismissal cleared the query and terminated cleanly")
    }
}
