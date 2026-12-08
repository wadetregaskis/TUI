//  🖥️ TUI — A Terminal UI framework for Swift
//  SearchFieldDrawerPlacementTests.swift
//
//  `.searchable(…, placement: .navigationBarDrawer(displayMode:))`, iOS's search
//  field in a drawer below the navigation bar: drawn where every placement's
//  field is, at the top of the searchable subtree, and shown in both modes,
//  since a terminal has no pull to bring back a field `.automatic` tucked away.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIApp
@testable import TUIFoundation
import TUISearch
import TUITesting
@testable import TUITestSupport

/// A searchable column of more rows than the screen holds, its field placed as
/// the test says.
private struct LongPage: View {
    let placement: SearchFieldPlacement

    var body: some View {
        ScrollView {
            VStack(alignment: .leading) {
                ForEach(0..<40, id: \.self) { Text("Row \($0)") }
            }
        }
        .searchable(text: .constant(""), placement: placement, prompt: "Find a row")
    }
}

@MainActor
@Suite("Search field in a navigation bar drawer", .rendersEnglishUI)
struct SearchFieldDrawerPlacementTests {
    private func lines(_ view: some View) -> [String] {
        renderToBuffer(view, context: makeBareRenderContext(width: 40, height: 8)).lines
    }

    @Test("The drawer's placements draw the field as the automatic placement does", arguments: [
        SearchFieldPlacement.navigationBarDrawer,
        .navigationBarDrawer(displayMode: .automatic),
        .navigationBarDrawer(displayMode: .always),
    ])
    func drawsAsTheAutomaticPlacement(placement: SearchFieldPlacement) {
        func page(_ placement: SearchFieldPlacement) -> some View {
            Text("CONTENT").searchable(text: .constant(""), placement: placement, prompt: "Find")
        }
        let drawer = lines(page(placement))
        #expect(drawer == lines(page(.automatic)))
        #expect(drawer.first?.stripped.contains("Find") == true, "the field is on the first line: \(drawer)")
    }

    @Test("A placement keeps the display mode it was made with")
    func keepsItsDisplayMode() {
        #expect(SearchFieldPlacement.navigationBarDrawer == .navigationBarDrawer(displayMode: .automatic))
        #expect(SearchFieldPlacement.navigationBarDrawer != .navigationBarDrawer(displayMode: .always))
        #expect(SearchFieldPlacement.navigationBarDrawer(displayMode: .always) != .automatic)
    }

    @Test("In either mode, the field stays on screen as the content scrolls", arguments: [
        SearchFieldPlacement.NavigationBarDrawerDisplayMode.automatic, .always,
    ])
    func staysWhileScrolling(mode: SearchFieldPlacement.NavigationBarDrawerDisplayMode) throws {
        let app = TestApp(width: 40, height: 12) { LongPage(placement: .navigationBarDrawer(displayMode: mode)) }
        app.advance(by: .zero)
        #expect(app.screen.contains("Find a row") && app.screen.contains("Row 0"))
        try app.scroll(.down, by: 10, over: "Row 3")
        #expect(!app.screen.contains("Row 0 "), "the content scrolled: \(app.screen)")
        #expect(app.screen.contains("Find a row"), "and the field is still there: \(app.screen)")
    }

    @Test("Find takes the focus to the field in the drawer", arguments: [
        SearchFieldPlacement.NavigationBarDrawerDisplayMode.automatic, .always,
    ])
    func findReachesTheField(mode: SearchFieldPlacement.NavigationBarDrawerDisplayMode) {
        final class Probe {
            var text = ""
            var pressed = 0
        }
        let probe = Probe()
        let binding = Binding(get: { probe.text }, set: { probe.text = $0 })
        let app = TestApp(width: 40, height: 12) {
            VStack { Button("Result") { probe.pressed += 1 } }
                .searchable(text: binding, placement: .navigationBarDrawer(displayMode: mode))
        }
        app.advance(by: .zero)
        app.press(.character("f"), modifiers: .control)
        app.type("pear")
        #expect(probe.text == "pear", "the field took the typing")
        #expect(probe.pressed == 0)
    }

    @Test("The field in the drawer takes the foreground style and the disabled state written on it")
    func takesTheEnvironment() {
        func page() -> some View {
            Text("CONTENT").searchable(text: .constant("query"), placement: .navigationBarDrawer(displayMode: .always))
        }
        let plain = lines(page())
        let styled = lines(page().foregroundStyle(.red))
        let disabled = lines(page().disabled(true))
        #expect(styled.first != plain.first && styled.first?.stripped == plain.first?.stripped)
        #expect(disabled.first != plain.first, "a disabled field is drawn faint")
    }
}
