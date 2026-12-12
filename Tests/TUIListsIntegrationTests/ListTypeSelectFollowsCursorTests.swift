//  🖥️ TUI — A Terminal UI framework for Swift
//  ListTypeSelectFollowsCursorTests.swift
//
//  Type select in a `.selectionFollowsCursor()` list, onto a row no frame has
//  drawn (HUNT-TYPESELECT, 2026-11-30). The selection follows the cursor by
//  asking the row it lands on what it refuses, drawn as a measure; type select
//  moves the cursor inside the render, and that probe was the one the LAST
//  frame left, over the last frame's rows in the last walk's context. A row
//  that measures its children (an `HStack`) then measured under the last walk's
//  volatile-read tracker while the render cache mirrored this walk's: a debug
//  build trapped (`measureChild`'s assertion), and a release build kept sizes
//  measured against counters nothing recorded to.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

import TUILists
import TUITesting

@Observable
private final class Model: @unchecked Sendable {
    var selection: String? = "row0"
    var refused: Set<String> = []
    var binding: Binding<String?> { Binding(get: { self.selection }, set: { self.selection = $0 }) }
}

/// Fifty rows, each a stack of two texts, in a list a dozen lines tall whose
/// selection follows its cursor; the rows `model.refused` names refuse to be
/// selected.
private struct Rows: View {
    let model: Model
    var body: some View {
        List((0..<50).map { "row\($0)" }, id: \.self, selection: model.binding) { name in
            HStack {
                Text(name)
                Text("›")
            }
            .selectionDisabled(model.refused.contains(name))
        }
        .selectionFollowsCursor()
    }
}

@MainActor
@Suite("Type select onto a row out of sight, in a list whose selection follows the cursor")
struct ListTypeSelectFollowsCursorTests {
    @Test("Typing a far row's name selects it")
    func selectsTheFarRow() {
        let model = Model()
        let app = TestApp(width: 30, height: 12) { Rows(model: model) }
        app.type("row40")
        app.advance(by: .milliseconds(20))
        #expect(model.selection == "row40", "\(app.screen)")
    }

    @Test("A far row that refuses the selection is not selected, though the cursor lands on it")
    func farRowRefusing() {
        let model = Model()
        model.refused = ["row40"]
        let app = TestApp(width: 30, height: 12) { Rows(model: model) }
        app.type("row40")
        app.advance(by: .milliseconds(20))
        // "row4" named row4 on the way, which was selected as the cursor came
        // to it; "row40" moved the cursor on to a row that refuses it.
        #expect(model.selection == "row4", "\(app.screen)")
        #expect(app.screen.text.contains("row40"), "the cursor's row in view: \(app.screen)")
    }
}
