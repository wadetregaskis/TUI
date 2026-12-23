//  🖥️ TUI — A Terminal UI framework for Swift
//  SearchTokensTests.swift
//
//  The `searchable` forms with tokens, through the real input chain: tokens
//  draw before the text, Backspace in an empty field removes the last,
//  suggested tokens and token completions are chosen from the field's
//  suggestions menu, and an editable token's view changes its token.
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
import TUITextInput

private struct Fruit: Identifiable, Hashable {
    let id: String
    var starred = false
}

private struct EditableTag: Identifiable, Hashable {
    let id: Int
    var name: String
}

/// What the page holds, by reference so the bindings a frame built reach it.
private final class Model {
    var query = ""
    var tokens: [Fruit] = [Fruit(id: "Apple"), Fruit(id: "Pear")]
    var suggested: [Fruit] = [Fruit(id: "Apple"), Fruit(id: "Fig")]

    var text: Binding<String> { Binding(get: { self.query }, set: { self.query = $0 }) }
    var tokenBinding: Binding<[Fruit]> { Binding(get: { self.tokens }, set: { self.tokens = $0 }) }
    var suggestedBinding: Binding<[Fruit]> {
        Binding(get: { self.suggested }, set: { self.suggested = $0 })
    }
}

/// What the searchable's content reads of the search, drawn, over a control
/// for Tab to go to.
private struct SearchStatus: View {
    @Environment(\.isSearching) private var isSearching

    var body: some View {
        VStack {
            Text(isSearching ? "SEARCHING" : "IDLE")
            Button("Result") {}
        }
    }
}

@MainActor
@Suite("Search tokens", .rendersEnglishUI)
struct SearchTokensTests {
    private let backspace = KeyEvent(key: .backspace)
    /// Find, ⌃F: the keys into the search field, which the focus does not
    /// start in while the content has a control (`AutomaticFocusDeclining`).
    private let find = KeyEvent(key: .character("f"), ctrl: true)

    private func page(_ model: Model) -> some View {
        VStack { Button("Result") {} }
            .searchable(text: model.text, tokens: model.tokenBinding) { Text($0.id) }
    }

    private func line(_ buffer: FrameBuffer, containing text: String) -> String? {
        buffer.lines.map(\.stripped).first { $0.contains(text) }
    }

    /// The frame's lines with the pop-up overlays composited in — a
    /// suggestions menu is an overlay, so it is not in `buffer.lines` until
    /// that happens.
    private func screen(_ buffer: FrameBuffer) -> [String] {
        buffer.compositingOverlays(maxWidth: 50, maxHeight: 12, palette: EnvironmentValues().palette)
            .lines.map(\.stripped)
    }

    /// A page with suggested tokens, and the given search suggestions.
    private func suggestingPage(_ model: Model, @ViewBuilder suggestions: () -> some View) -> some View {
        VStack { Button("Result") {} }
            .searchable(text: model.text, tokens: model.tokenBinding, suggestedTokens: model.suggestedBinding) {
                Text($0.id)
            }
            .searchSuggestions(suggestions)
    }

    @Test("Tokens draw in the field before the text")
    func tokensDraw() throws {
        let harness = InputChainHarness(width: 50, height: 10)
        let model = Model()
        model.query = "app"
        harness.frame(page(model))
        let fieldLine = try #require(line(harness.frame(page(model)), containing: "app"))
        let apple = try #require(fieldLine.range(of: "[Apple]"))
        let pear = try #require(fieldLine.range(of: "[Pear]"))
        let query = try #require(fieldLine.range(of: "app", range: pear.upperBound..<fieldLine.endIndex))
        #expect(apple.upperBound <= pear.lowerBound && pear.upperBound <= query.lowerBound)
    }

    @Test("Backspace in an empty field removes the last token; with text it deletes text")
    func backspaceRemovesLast() {
        let harness = InputChainHarness(width: 50, height: 10)
        let model = Model()
        model.query = "a"
        harness.frame(page(model))
        harness.press(find)
        harness.frame(page(model))
        harness.press(backspace)
        harness.frame(page(model))
        #expect(model.query.isEmpty && model.tokens.count == 2, "the first Backspace takes the text")
        harness.press(backspace)
        harness.frame(page(model))
        #expect(model.tokens.map(\.id) == ["Apple"], "the next takes the last token")
    }

    @Test("Suggested tokens are offered in the suggestions menu, and choosing one adds it")
    func suggestedTokens() {
        let harness = InputChainHarness(width: 50, height: 12)
        let model = Model()
        model.tokens = []
        let page = { self.suggestingPage(model) { EmptyView() } }
        harness.frame(page())
        harness.press(find)
        let closed = screen(harness.frame(page()))
        #expect(!closed.contains { $0.contains("Fig") }, "nothing is offered until the menu opens: \(closed)")
        harness.press(KeyEvent(key: .down))  // opens the menu at its first row, Apple
        let open = screen(harness.frame(page()))
        #expect(open.contains { $0.contains("[Apple]") } && open.contains { $0.contains("[Fig]") }, "\(open)")
        harness.press(KeyEvent(key: .enter))
        harness.frame(page())
        #expect(model.tokens.map(\.id) == ["Apple"])
        harness.press(KeyEvent(key: .down))
        let again = screen(harness.frame(page()))
        #expect(again.contains { $0.contains("[Fig]") }, "\(again)")
        // Once: the chip in the field, and no row of the menu.
        #expect(
            again.joined().components(separatedBy: "[Apple]").count == 2,
            "a chosen token is not offered again: \(again)")
    }

    @Test("Suggested tokens come above the search suggestions, and only while nothing is typed")
    func suggestedTokensComeFirst() throws {
        let harness = InputChainHarness(width: 50, height: 12)
        let model = Model()
        model.tokens = []
        let page = { self.suggestingPage(model) { Text("apricot") } }
        harness.frame(page())
        harness.press(find)
        harness.frame(page())
        harness.press(KeyEvent(key: .down))
        let open = screen(harness.frame(page()))
        let fig = try #require(open.firstIndex { $0.contains("[Fig]") }, "\(open)")
        let apricot = try #require(open.firstIndex { $0.contains("apricot") }, "\(open)")
        #expect(fig < apricot, "the tokens are the first group: \(open)")

        harness.press(KeyEvent(key: .escape))
        harness.frame(page())
        harness.press(KeyEvent(key: .character("a")))
        harness.frame(page())
        harness.press(KeyEvent(key: .down))
        let typed = screen(harness.frame(page()))
        #expect(typed.contains { $0.contains("apricot") }, "\(typed)")
        #expect(!typed.contains { $0.contains("[Fig]") }, "a typed query hides the suggested tokens: \(typed)")
    }

    @Test("A token completion empties the field and adds its token; a chosen one is ticked")
    func tokenCompletion() {
        let harness = InputChainHarness(width: 50, height: 12)
        let model = Model()
        model.tokens = [Fruit(id: "Apple")]
        model.suggested = []
        let page = {
            self.suggestingPage(model) {
                Text("Apple").searchCompletion(Fruit(id: "Apple"))
                Text("Fig").searchCompletion(Fruit(id: "Fig"))
            }
        }
        harness.frame(page())
        harness.press(find)
        harness.frame(page())
        harness.press(KeyEvent(key: .character("f")))
        harness.frame(page())
        harness.press(KeyEvent(key: .down))
        let open = screen(harness.frame(page()))
        #expect(open.contains { $0.contains("✓") && $0.contains("[Apple]") }, "a chosen token is ticked: \(open)")
        harness.press(KeyEvent(key: .down))  // Apple → Fig
        harness.frame(page())
        harness.press(KeyEvent(key: .enter))
        harness.frame(page())
        #expect(model.tokens.map(\.id) == ["Apple", "Fig"])
        #expect(model.query.isEmpty, "the token replaces the partial text")
    }

    @Test("A token completion is left out where the searchable takes no tokens")
    func tokenCompletionWithoutTokens() {
        let harness = InputChainHarness(width: 50, height: 12)
        let model = Model()
        let page = {
            VStack { Button("Result") {} }
                .searchable(text: model.text)
                .searchSuggestions {
                    Text("Fig").searchCompletion(Fruit(id: "Fig"))
                    Text("figs")
                }
        }
        harness.frame(page())
        harness.press(find)
        harness.frame(page())
        harness.press(KeyEvent(key: .down))
        let open = screen(harness.frame(page()))
        #expect(open.contains { $0.contains("figs") }, "\(open)")
        #expect(!open.contains { $0.contains("[Fig]") }, "\(open)")
    }

    @Test("An editable token's view changes its token")
    func editableTokens() {
        let harness = InputChainHarness(width: 50, height: 10)
        let model = Model()
        model.tokens = [Fruit(id: "Apple")]
        let page = {
            VStack { Button("Result") {} }
                .searchable(text: model.text, editableTokens: model.tokenBinding) { $token in
                    Button(token.starred ? "*\(token.id)" : token.id) { token.starred.toggle() }
                }
        }
        harness.frame(page())
        harness.frame(page())
        // The token's button comes before the field in the ring, so it is
        // the page's first stop.
        harness.press(KeyEvent(key: .enter))
        harness.frame(page())
        #expect(model.tokens.first?.starred == true, "the token's view wrote through its binding")
    }

    @Test("Backspace edits a focused editable token TextField instead of deleting the last token, and Escape bubbles out")
    func editableTokenFieldReceivesBackspaceAndBubblesEscape() {
        let harness = InputChainHarness(width: 60, height: 10)
        var query = ""
        var tags = [EditableTag(id: 0, name: "alpha"), EditableTag(id: 1, name: "beta")]
        var escaped = false
        let queryBinding = Binding(get: { query }, set: { query = $0 })
        let tagsBinding = Binding(get: { tags }, set: { tags = $0 })
        let page = {
            Text("Results")
                .searchable(text: queryBinding, editableTokens: tagsBinding) { $token in
                    TextField("Tag", text: $token.name)
                }
                .onExitCommand { escaped = true }
        }
        harness.frame(page())
        harness.frame(page())
        harness.press(KeyEvent(key: .end))
        harness.frame(page())
        harness.press(backspace)
        harness.frame(page())
        #expect(tags.count == 2, "Backspace deleted a token instead of editing the focused token field: \(tags)")
        #expect(tags[0].name == "alph", "focused token field did not receive Backspace: \(tags)")
        harness.press(KeyEvent(key: .escape))
        harness.frame(page())
        #expect(escaped, "Escape was swallowed instead of bubbling past the token field")
    }

    // MARK: - A token is part of the query

    /// A page whose content shows whether a search is under way.
    private func statusPage(_ model: Model) -> some View {
        SearchStatus()
            .searchable(text: model.text, tokens: model.tokenBinding) { Text($0.id) }
    }

    @Test("Tab from a field that holds only tokens goes to their results, and the search goes on")
    func leavingAFieldOfTokensKeepsTheSearch() {
        let model = Model()
        model.tokens = [Fruit(id: "Apple")]
        let app = TestApp(width: 50, height: 12) { statusPage(model) }
        app.press(.character("f"), modifiers: .control)
        #expect(app.screen.contains("SEARCHING"), "sanity: Find put the keys in the field")
        app.press(.tab)
        #expect(model.query.isEmpty && model.tokens.count == 1, "sanity: nothing was typed, and the token is there")
        #expect(app.screen.contains("SEARCHING"), "leaving a field that holds a token ended its search")
    }

    @Test("A token chosen since the last frame keeps the search too")
    func aTokenChosenBetweenFramesKeepsTheSearch() {
        let model = Model()
        model.tokens = []
        let app = TestApp(width: 50, height: 12) { statusPage(model) }
        app.press(.character("f"), modifiers: .control)
        #expect(app.screen.contains("SEARCHING"), "sanity: Find put the keys in the field")
        // As a suggested token chosen and Tab pressed in one read of the
        // keyboard: no frame has drawn the token yet.
        model.tokens = [Fruit(id: "Fig")]
        app.press(.tab)
        #expect(app.screen.contains("SEARCHING"), "the field was left holding a token the last frame had not drawn")
    }

    @Test("Tab from a field with no text and no token still ends the search")
    func leavingAFieldOfNothingEndsTheSearch() {
        let model = Model()
        model.tokens = []
        let app = TestApp(width: 50, height: 12) { statusPage(model) }
        app.press(.character("f"), modifiers: .control)
        #expect(app.screen.contains("SEARCHING"), "sanity: Find put the keys in the field")
        app.press(.tab)
        #expect(app.screen.contains("IDLE"), "the focus left a field with nothing in it")
    }
}
