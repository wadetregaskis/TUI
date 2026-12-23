//  🖥️ TUI — A Terminal UI framework for Swift
//  SearchEscapeEmptyFilteredResultsTests.swift
//
//  Verifies that pressing Escape in a searchable query field after filtering
//  all focusable results out clears the query and moves focus onto the first
//  restored result once the unfiltered content re-renders, rather than staying
//  trapped on the search field.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIApp
@testable import TUIFoundation
import TUISearch
import TUITesting

@testable import TUITestSupport

@MainActor
@Suite("Search Escape with empty filtered results", .rendersEnglishUI)
struct SearchEscapeEmptyFilteredResultsTests {

    private final class Probe {
        var tapped = 0
        var query = ""
        var presented = false

        var text: Binding<String> { Binding(get: { self.query }, set: { self.query = $0 }) }
        var isPresented: Binding<Bool> { Binding(get: { self.presented }, set: { self.presented = $0 }) }
    }

    /// A searchable page with nothing to focus but its field, which shows
    /// whether a search is under way.
    private struct StaticPage: View {
        let probe: Probe
        var bindsPresentation = false

        var body: some View {
            let content = VStack {
                StatusIndicator()
                Text("Static")
            }
            if bindsPresentation {
                content.searchable(text: probe.text, isPresented: probe.isPresented)
            } else {
                content.searchable(text: probe.text)
            }
        }
    }

    private struct FilteredResultsView: View {
        let probe: Probe
        @State private var query = ""

        private var filtered: [String] {
            let items = ["Alpha", "Beta"]
            guard !query.isEmpty else { return items }
            return items.filter { $0.localizedCaseInsensitiveContains(query) }
        }

        var body: some View {
            probe.query = query
            return VStack {
                StatusIndicator()
                ForEach(filtered, id: \.self) { item in
                    Button(item) { probe.tapped += 1 }
                }
            }
            .searchable(text: $query)
        }
    }

    private struct StatusIndicator: View {
        @Environment(\.isSearching) private var isSearching
        var body: some View {
            Text(isSearching ? "SEARCHING" : "IDLE")
        }
    }

    @Test("Escape after filtering results to empty moves focus to the restored content")
    func escapeOnEmptyFilteredResultsMovesFocusToRestoredResults() {
        let probe = Probe()
        let app = TestApp(width: 45, height: 12) { FilteredResultsView(probe: probe) }

        app.press(.character("f"), modifiers: .control)
        #expect(app.screen.contains("SEARCHING"))

        app.type("zzzz")
        #expect(!app.screen.contains("Alpha"))
        #expect(probe.query == "zzzz")

        app.press(.escape)
        #expect(probe.query.isEmpty, "Escape must clear the search query")
        #expect(app.screen.contains("Alpha"), "restored results must render")
        #expect(app.screen.contains("IDLE"), "search field kept focus after Escape cleared empty results")

        app.press(.space)
        #expect(probe.tapped == 1, "Space should press restored button, not type into search field")
    }

    @Test("Escape on static non-focusable content clears query without losing fallback focus")
    func escapeOnStaticContentKeepsFallbackFocusOnField() {
        let probe = Probe()
        let app = TestApp(width: 45, height: 10) {
            VStack {
                StatusIndicator()
                Text("Static")
            }
            .searchable(text: Binding(get: { probe.query }, set: { probe.query = $0 }))
        }

        app.type("zzzz")
        #expect(probe.query == "zzzz")

        app.press(.escape)
        #expect(probe.query.isEmpty)

        // With no focusable controls in content, focus stays in the search field cleanly.
        app.type("x")
        #expect(probe.query == "x")
    }

    // MARK: - The field is all there is to focus

    // As measured on macOS (`Tools/SwiftUIProbes/Search field focus and
    // Escape/searchfocus.out`, "content: text"): `isSearching` is false after
    // Escape, with text or without, and true once the field is used again.
    // The field keeping the keys is TUI's own (the deviations document).

    @Test("Escape ends the search where the field is the only control, and typing starts the next")
    func escapeEndsTheSearchWhereTheFieldKeepsTheKeys() {
        let probe = Probe()
        let app = TestApp(width: 45, height: 10) { StaticPage(probe: probe) }

        app.type("abc")
        #expect(probe.query == "abc")
        #expect(app.screen.contains("SEARCHING"), "sanity: typing in the field is searching")

        app.press(.escape)
        #expect(probe.query.isEmpty, "Escape must clear the search query")
        #expect(app.screen.contains("IDLE"), "the field being handed the keys back started the search again")

        app.type("a")
        #expect(probe.query == "a", "the field kept the keys")
        #expect(app.screen.contains("SEARCHING"), "typing into the field did not start a search")
    }

    @Test("A second Escape, in the empty field, leaves a search that typing starts again")
    func typingAfterEscapeInTheEmptyFieldSearches() {
        let probe = Probe()
        let app = TestApp(width: 45, height: 10) { StaticPage(probe: probe) }

        app.type("abc")
        app.press(.escape)
        app.press(.escape)
        #expect(probe.query.isEmpty)
        #expect(app.screen.contains("IDLE"), "Escape in the empty field ends the search")

        app.type("x")
        #expect(probe.query == "x", "the field kept the keys")
        #expect(app.screen.contains("SEARCHING"), "no results show however much is typed")
    }

    @Test("The app's isPresented follows: false after Escape, true again with the next thing typed")
    func isPresentedFollowsWhereTheFieldKeepsTheKeys() {
        let probe = Probe()
        let app = TestApp(width: 45, height: 10) { StaticPage(probe: probe, bindsPresentation: true) }

        app.type("abc")
        #expect(probe.presented, "sanity: the field holds the keys, so search is presented")

        app.press(.escape)
        #expect(!probe.presented, "the app was told the search was presented again")
        #expect(app.screen.contains("IDLE"))

        app.type("x")
        #expect(probe.presented, "typing into the field presents the search")
        #expect(app.screen.contains("SEARCHING"))
    }

    @Test("A search the app ended, the field keeping the keys, starts again with the next thing typed")
    func typingAfterTheAppEndedTheSearch() async {
        let probe = Probe()
        let app = TestApp(width: 45, height: 10) { StaticPage(probe: probe, bindsPresentation: true) }

        app.type("abc")
        #expect(probe.presented)
        probe.presented = false
        app.advance(by: .zero)
        await Task.yield()
        app.advance(by: .zero)
        #expect(!probe.presented, "the search stays ended")
        #expect(probe.query == "abc", "the query stays, as on macOS")
        #expect(app.screen.contains("IDLE"))

        app.type("d")
        #expect(probe.query == "abcd", "the field kept the keys")
        #expect(probe.presented, "typing into the field presents the search")
        #expect(app.screen.contains("SEARCHING"))
    }

    @Test("The app writing the query starts no search")
    func theAppWritingTheQueryStartsNoSearch() {
        let probe = Probe()
        let app = TestApp(width: 45, height: 10) { StaticPage(probe: probe) }

        app.press(.escape)
        #expect(app.screen.contains("IDLE"), "sanity: Escape in the empty field ended the search the opening focus started")

        probe.query = "from the app"
        app.advance(by: .zero)
        #expect(app.screen.contains("from the app"), "sanity: the field shows what the app wrote")
        #expect(app.screen.contains("IDLE"), "only the person's typing starts a search")
    }
}
