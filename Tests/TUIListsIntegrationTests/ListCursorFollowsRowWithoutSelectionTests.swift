//  🖥️ TUI — A Terminal UI framework for Swift
//  ListCursorFollowsRowWithoutSelectionTests.swift
//
//  A `List` with no selection keeps its focus cursor on its row when the rows
//  change under it, whatever its rows are identified by (HUNT-NAVRETURN,
//  2026-11-30). A selectionless list's selection type is `Int`, so the rows of
//  a `ForEach` over strings have no id it can hold, and the cursor, a row
//  index, stayed where it was: back from a pushed screen, over a row inserted
//  above while it was covered, Return pushed the row above the one it came
//  from. `ListCursorFollowsRowTests` has the same for a list with a selection.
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
    var numbers = [10, 20, 30, 40, 50]
}

/// A `List` with no selection of links to its rows' names, at a stack's root.
private struct Names: View {
    let model: Model
    var body: some View {
        NavigationStack(path: Binding(get: { model.path }, set: { model.path = $0 })) {
            List { ForEach(model.names, id: \.self) { NavigationLink($0, value: $0) } }
                .navigationDestination(for: String.self) { Text("screen \($0)") }
        }
    }
}

/// The same, its rows identified by `Int`s, which its selection type holds.
private struct Numbers: View {
    let model: Model
    var body: some View {
        NavigationStack(path: Binding(get: { model.path }, set: { model.path = $0 })) {
            List { ForEach(model.numbers, id: \.self) { NavigationLink("n \($0)", value: String($0)) } }
                .navigationDestination(for: String.self) { Text("screen \($0)") }
        }
    }
}

@MainActor
@Suite("A List with no selection keeps its cursor on its row as the rows change")
struct ListCursorFollowsRowWithoutSelectionTests {
    @Test("A row inserted above the cursor leaves it on its row")
    func insertAbove() {
        let model = Model()
        let app = TestApp(width: 40, height: 12) { Names(model: model) }
        app.press(.down, times: 2)
        model.names.insert("aardvark", at: 0)
        app.advance(by: .milliseconds(20))
        app.press(.enter)
        #expect(model.path == ["charlie"])
    }

    @Test("A sort takes the cursor with its row, and Down goes on from its new place")
    func sort() {
        let model = Model()
        let app = TestApp(width: 40, height: 12) { Names(model: model) }
        app.press(.down, times: 1)
        model.names.reverse()
        app.advance(by: .milliseconds(20))
        app.press(.enter)
        #expect(model.path == ["bravo"])
        app.press(.escape)
        app.press(.down)
        app.press(.enter)
        #expect(model.path == ["alpha"])
    }

    @Test("A row removed from under the cursor leaves it on the row after")
    func cursorRowRemoved() {
        let model = Model()
        let app = TestApp(width: 40, height: 12) { Names(model: model) }
        app.press(.down, times: 2)
        model.names.remove(at: 2)
        app.advance(by: .milliseconds(20))
        app.press(.enter)
        #expect(model.path == ["delta"])
    }

    @Test("Back from the screen a row pushed, over a row inserted above it meanwhile, Return pushes that row again")
    func insertedWhilePushed() {
        let model = Model()
        let app = TestApp(width: 40, height: 12) { Names(model: model) }
        app.press(.down, times: 2)
        app.press(.enter)
        #expect(model.path == ["charlie"])
        model.names.insert("aardvark", at: 0)
        app.advance(by: .milliseconds(20))
        app.press(.escape)
        #expect(model.path.isEmpty)
        app.press(.enter)
        #expect(model.path == ["charlie"])
    }

    @Test("Rows identified by Ints, which the selection type holds, did so already")
    func intIdentified() {
        let model = Model()
        let app = TestApp(width: 40, height: 12) { Numbers(model: model) }
        app.press(.down, times: 2)
        app.press(.enter)
        #expect(model.path == ["30"])
        model.numbers.insert(5, at: 0)
        app.advance(by: .milliseconds(20))
        app.press(.escape)
        app.press(.enter)
        #expect(model.path == ["30"])
    }
}
