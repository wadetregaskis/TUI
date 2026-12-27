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
    enum LinkRowForm: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case titled
        case labelled
        case written

        var testDescription: String { rawValue }
    }

    @Test(
        "Type select finds a NavigationLink row across all row forms",
        arguments: LinkRowForm.allCases
    )
    func typeSelectFindsLinkRow(_ form: LinkRowForm) {
        let model = Model()
        let app: TestApp
        let query: String
        let expected: String
        switch form {
        case .titled:
            app = TestApp(width: 40, height: 12) { Links(model: model) }
            query = "ch"
            expected = "charlie"
        case .labelled:
            app = TestApp(width: 40, height: 12) { LabelledLinks(model: model) }
            query = "ch"
            expected = "charlie"
        case .written:
            app = TestApp(width: 40, height: 12) { WrittenLinks(model: model) }
            query = "b"
            expected = "bravo"
        }
        app.type(query)
        app.advance(by: .milliseconds(20))
        app.press(.enter)
        #expect(model.path == [expected], "\(form): \(app.screen)")
    }
}
