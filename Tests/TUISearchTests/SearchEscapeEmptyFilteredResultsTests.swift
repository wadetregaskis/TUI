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
}
