//  🖥️ TUI — A Terminal UI framework for Swift
//  SearchTokenLifecycleTests.swift
//
//  Created by Testing
//  License: MIT

import Testing

import TUICore
@testable import TUIFoundation
@testable import TUISearch
@testable import TUIView

private struct TagToken: Identifiable, Equatable {
    let id: String
    let label: String
}

@MainActor
@Suite(".searchable token lifecycle with clear button and dismissSearch", .serialized)
struct SearchTokenLifecycleTests {

    @Test("Clear button renders when tokens are present even if search text is empty")
    func clearButtonShowsWhenTokensPresentWithEmptyText() {
        var text = ""
        var tokens = [TagToken(id: "a", label: "Swift")]
        let view = Text("Content")
            .searchable(
                text: Binding(get: { text }, set: { text = $0 }),
                tokens: Binding(get: { tokens }, set: { tokens = $0 })
            ) { token in
                Text(token.label)
            }

        let storage = StateStorage()
        let focus = FocusManager()
        var context = RenderContext(availableWidth: 40, availableHeight: 6)
        var env = context.environment
        env.stateStorage = storage
        env.focusManager = focus
        context = context.withEnvironment(env)

        storage.beginRenderPass()
        focus.beginRenderPass()
        let buffer = TUIView.renderToBuffer(view, context: context)
        focus.endRenderPass()

        let rendered = buffer.lines.map(\.stripped).joined(separator: "\n")
        #expect(rendered.contains(Shortcut.cross), "clear button must appear when tokens are non-empty: \(rendered)")
    }

    @Test("dismissSearch clears tokens as well as search text")
    func dismissSearchClearsTokensAsWellAsText() {
        var text = "query"
        var tokens = [TagToken(id: "a", label: "Swift")]
        var capturedDismiss: DismissSearchAction?

        struct Reader: View {
            @Environment(\.dismissSearch) private var dismissSearch
            let capture: (DismissSearchAction) -> Void
            var body: some View {
                capture(dismissSearch)
                return Text("Content")
            }
        }

        let view = Reader { capturedDismiss = $0 }
            .searchable(
                text: Binding(get: { text }, set: { text = $0 }),
                tokens: Binding(get: { tokens }, set: { tokens = $0 })
            ) { token in
                Text(token.label)
            }

        let storage = StateStorage()
        let focus = FocusManager()
        var context = RenderContext(availableWidth: 40, availableHeight: 6)
        var env = context.environment
        env.stateStorage = storage
        env.focusManager = focus
        context = context.withEnvironment(env)

        storage.beginRenderPass()
        focus.beginRenderPass()
        _ = TUIView.renderToBuffer(view, context: context)
        focus.endRenderPass()

        capturedDismiss?()
        #expect(text.isEmpty)
        #expect(tokens.isEmpty, "dismissSearch() must clear tokens as well as text; got \(tokens)")
    }
}
