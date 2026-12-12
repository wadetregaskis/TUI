//  🖥️ TUI — A Terminal UI framework for Swift
//  ListTypeSelectRowTextTests.swift
//
//  What type select finds a list row by (HUNT-TYPESELECT, 2026-11-30), as a
//  macOS list finds it (measured,
//  `Tools/SwiftUIProbes/Type select by a row's text (HUNT-TYPESELECT)/typeselect.swift`):
//  a `Button`, a `Label` with an icon, a `Toggle` and a stack that begins with
//  an `Image` by their words, not by what draws ahead of them; and a name by
//  its letters with accents set aside, so `é` finds "echo" and `o` "Ölberg".
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

import TUILists
import TUITesting

@Observable
private final class Model: @unchecked Sendable {
    var selection: String? = "zero"
    var on = false
    var binding: Binding<String?> { Binding(get: { self.selection }, set: { self.selection = $0 }) }
}

/// Rows of several kinds, each tagged with its name, in a list whose selection
/// follows its cursor; "zero" first, so a letter's match is found after it.
private struct Rows: View {
    let model: Model
    var body: some View {
        List(selection: model.binding) {
            Text("zero").tag("zero")
            Button("bravo") {}.tag("bravo")
            Label("charlie", systemImage: "star").tag("charlie")
            Toggle("delta", isOn: Binding(get: { model.on }, set: { model.on = $0 })).tag("delta")
            HStack {
                Image(systemName: "folder")
                Text("echo")
            }
            .tag("echo")
            Text("#general").tag("general")
            Text("émile").tag("emile")
            Text("Ölberg").tag("olberg")
        }
        .selectionFollowsCursor()
    }
}

@MainActor
@Suite("Type select finds a list row by its words")
struct ListTypeSelectRowTextTests {
    /// The row `keys` select, typed from the first row in one breath.
    private func selected(by keys: String) -> String? {
        let model = Model()
        let app = TestApp(width: 40, height: 14) { Rows(model: model) }
        app.type(keys)
        app.advance(by: .milliseconds(20))
        return model.selection
    }

    @Test(
        "A row that draws something ahead of its words is found by its words",
        arguments: [("b", "bravo"), ("c", "charlie"), ("d", "delta"), ("e", "echo"), ("ech", "echo")])
    func wordsAfterAMark(keys: String, row: String) {
        #expect(selected(by: keys) == row)
    }

    @Test("A name that begins with a mark is found by the mark, and by its words")
    func leadingMark() {
        #expect(selected(by: "#") == "general")
        #expect(selected(by: "gen") == "general")
    }

    @Test(
        "Accents are set aside, in what is typed and in the rows",
        arguments: [("é", "echo"), ("o", "olberg"), ("Ö", "olberg"), ("em", "emile"), ("ÉMI", "emile")])
    func accentsSetAside(keys: String, row: String) {
        #expect(selected(by: keys) == row)
    }
}
