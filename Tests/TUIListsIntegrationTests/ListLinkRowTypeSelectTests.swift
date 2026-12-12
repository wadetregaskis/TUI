//  🖥️ TUI — A Terminal UI framework for Swift
//  ListLinkRowTypeSelectTests.swift
//
//  Type select finds a `NavigationLink` row by its label (PLAIN-LIST-IDS,
//  2026-11-30). In a `List` with no selection a link row kept its button, and
//  type select read the row's text off its drawn first line, `▐ charlie ▌`,
//  which no typed prefix matched: the cursor stayed where it was, and Return
//  followed that row's link. Such a row draws its label alone now (owner ruling
//  PL-LINKFACE (a), 2026-11-30), and these still pin the find by the label.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

import TUILists
import TUINavigation
import TUITesting

@Observable
private final class Model: @unchecked Sendable {
    var path: [String] = []
    var names = ["alpha", "bravo", "charlie", "delta", "echo"]
}

/// Links to the names, in a list with no selection at a stack's root.
private struct Links: View {
    let model: Model
    var body: some View {
        NavigationStack(path: Binding(get: { model.path }, set: { model.path = $0 })) {
            List { ForEach(model.names, id: \.self) { NavigationLink($0, value: $0) } }
                .navigationDestination(for: String.self) { Text("screen \($0)") }
        }
    }
}

/// The same links, each labelled by a stack of two texts.
private struct LabelledLinks: View {
    let model: Model
    var body: some View {
        NavigationStack(path: Binding(get: { model.path }, set: { model.path = $0 })) {
            List {
                ForEach(model.names, id: \.self) { name in
                    NavigationLink(value: name) {
                        HStack {
                            Text(name)
                            Text("›")
                        }
                    }
                }
            }
            .navigationDestination(for: String.self) { Text("screen \($0)") }
        }
    }
}

/// Links written out by hand, the list reading each as a row of its own.
private struct WrittenLinks: View {
    let model: Model
    var body: some View {
        NavigationStack(path: Binding(get: { model.path }, set: { model.path = $0 })) {
            List {
                NavigationLink("alpha", value: "alpha")
                NavigationLink("bravo", value: "bravo")
                NavigationLink("charlie", value: "charlie")
            }
            .navigationDestination(for: String.self) { Text("screen \($0)") }
        }
    }
}

@MainActor
@Suite("Type select finds a NavigationLink row by its label")
struct ListLinkRowTypeSelectTests {
    @Test("A link row with a title, in a list with no selection")
    func titled() {
        let model = Model()
        let app = TestApp(width: 40, height: 12) { Links(model: model) }
        app.type("ch")
        app.advance(by: .milliseconds(20))
        app.press(.enter)
        #expect(model.path == ["charlie"], "\(app.screen)")
    }

    @Test("A link row with a label of its own")
    func labelled() {
        let model = Model()
        let app = TestApp(width: 40, height: 12) { LabelledLinks(model: model) }
        app.type("ch")
        app.advance(by: .milliseconds(20))
        app.press(.enter)
        #expect(model.path == ["charlie"], "\(app.screen)")
    }

    @Test("Links written out as rows")
    func written() {
        let model = Model()
        let app = TestApp(width: 40, height: 12) { WrittenLinks(model: model) }
        app.type("b")
        app.advance(by: .milliseconds(20))
        app.press(.enter)
        #expect(model.path == ["bravo"], "\(app.screen)")
    }
}
