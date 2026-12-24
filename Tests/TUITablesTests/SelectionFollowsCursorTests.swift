//  🖥️ TUI — A Terminal UI framework for Swift
//  SelectionFollowsCursorTests.swift
//
//  `.selectionFollowsCursor()` (the owner's APPFB-1, 2026-11-14): a key that
//  moves a list's or table's cursor selects the row it lands on, as macOS
//  does, where by default the cursor moves apart from the selection. One code
//  path in the handler every list and table keys through, so these tests reach
//  it from a `List`, a `Table` and a tree table, and check that the default is
//  unchanged.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

import TUIApp
@testable import TUICore
@testable import TUIFoundation
import TUILists
import TUITables
import TUITesting

private struct Row: Identifiable, Hashable, Sendable {
    let id: String
}

private struct Node: Identifiable, Hashable, Sendable {
    let id: String
    var children: [Self]?
}

@Observable
@MainActor
private final class Selection {
    var single: String?
    var multiple: Set<String> = []
    var pressed: [String] = []
}

@MainActor
@Suite("Selection follows the cursor")
struct SelectionFollowsCursorTests {
    private let rows = ["alpha", "bravo", "charlie", "delta", "echo"].map(Row.init)

    private func list(_ selection: Selection, follows: Bool?) -> TestApp {
        let app = TestApp(width: 40, height: 12) {
            let list = List(selection: Binding(get: { selection.single }, set: { selection.single = $0 })) {
                ForEach(rows) { Text($0.id) }
            }
            if let follows {
                list.selectionFollowsCursor(follows)
            } else {
                list
            }
        }
        app.press(.tab)
        return app
    }

    private func table(_ selection: Selection) -> TestApp {
        let app = TestApp(width: 40, height: 12) {
            Table(rows, selection: Binding(get: { selection.single }, set: { selection.single = $0 })) {
                TableColumn("Name", value: \Row.id)
            }
            .selectionFollowsCursor()
        }
        app.press(.tab)
        return app
    }

    @Test("By default the arrows move a cursor and leave the selection alone")
    func defaultKeepsTheCursorApart() {
        let selection = Selection()
        let app = list(selection, follows: nil)
        app.press(.down)
        app.press(.down)
        #expect(selection.single == nil)
        app.press(.space)
        #expect(selection.single == "charlie")
    }

    @Test("A list's arrows, Home, End and paging keys select the row the cursor lands on")
    func listMovementSelects() {
        let selection = Selection()
        let app = list(selection, follows: true)
        // From nothing selected the first Down selects the first row, as on
        // macOS ("The first key from an empty selection", 2026-11-16).
        app.press(.down)
        #expect(selection.single == "alpha")
        app.press(.down)
        #expect(selection.single == "bravo")
        app.press(.end)
        #expect(selection.single == "echo")
        app.press(.up)
        #expect(selection.single == "delta")
        app.press(.home)
        #expect(selection.single == "alpha")
        app.press(.pageDown)
        #expect(selection.single == "echo")
    }

    @Test("In extend mode Space lets the cursor go on alone, to pick rows that aren't together", arguments: [false, true])
    func picksSeparateRows(inTable: Bool) {
        let selection = Selection()
        let chosen = Binding(get: { selection.multiple }, set: { selection.multiple = $0 })
        let app = TestApp(width: 40, height: 12) {
            if inTable {
                Table(rows, selection: chosen) { TableColumn("Name", value: \Row.id) }.selectionFollowsCursor()
            } else {
                List(selection: chosen) { ForEach(rows) { Text($0.id) } }.selectionFollowsCursor()
            }
        }
        app.press(.tab)
        app.press(.down)
        app.press(.character("v"), modifiers: .control)
        app.press(.down)
        #expect(selection.multiple == ["alpha", "bravo"])
        app.press(.space)
        #expect(selection.multiple == ["alpha", "bravo"])
        app.press(.down)
        app.press(.down)
        #expect(selection.multiple == ["alpha", "bravo"])
        app.press(.space)
        #expect(selection.multiple == ["alpha", "bravo", "delta"])
        // Shift moves faster and extends nothing, or it would drop those picked.
        app.press(.up, modifiers: .shift)
        #expect(selection.multiple == ["alpha", "bravo", "delta"])
        app.press(.space)
        #expect(selection.multiple == ["bravo", "delta"])
        // Escape ends it and keeps them, and the selection follows again.
        app.press(.escape)
        #expect(selection.multiple == ["bravo", "delta"])
        app.press(.down)
        #expect(selection.multiple == ["bravo"])
    }

    @Test("`false` keeps the cursor apart below a `true`")
    func nearestWins() {
        let selection = Selection()
        let app = TestApp(width: 40, height: 12) {
            VStack {
                List(selection: Binding(get: { selection.single }, set: { selection.single = $0 })) {
                    ForEach(rows) { Text($0.id) }
                }
                .selectionFollowsCursor(false)
            }
            .selectionFollowsCursor()
        }
        app.press(.tab)
        app.press(.down)
        #expect(selection.single == nil)
    }

    @Test("Type select selects the row it finds")
    func typeSelectSelects() {
        let selection = Selection()
        let app = table(selection)
        app.press(.character("d"))
        app.advance(by: .milliseconds(20))
        #expect(selection.single == "delta")
    }

    @Test("A table's arrows select, and Space on the selected row leaves it selected")
    func tableMovementSelectsAndSpaceKeeps() {
        let selection = Selection()
        let app = table(selection)
        // From nothing selected the first Down selects the first row, as on
        // macOS ("The first key from an empty selection", 2026-11-16).
        app.press(.down)
        #expect(selection.single == "alpha")
        app.press(.down)
        #expect(selection.single == "bravo")
        // A single selection can't be emptied from the keyboard, as on macOS
        // (tuitop's G4, 2026-12-09; SPACE-UNDER-FOLLOW (b), owner, 2026-12-12).
        app.press(.space)
        #expect(selection.single == "bravo")
        app.press(.down)
        #expect(selection.single == "charlie")
    }

    @Test("A list's Space on the selected row leaves it selected; after the app's clear it selects nothing")
    func listSpaceKeepsTheSelection() {
        let selection = Selection()
        let app = list(selection, follows: true)
        app.press(.down)
        app.press(.down)
        #expect(selection.single == "bravo")
        app.press(.space)
        #expect(selection.single == "bravo")
        // The app's clear forgets the position, as on macOS: Space has no row
        // to act on, and Down selects the first.
        selection.single = nil
        app.press(.space)
        #expect(selection.single == nil)
        app.press(.down)
        #expect(selection.single == "alpha")
    }

    @Test("Without the modifier, Space and Return on the selected row still empty the selection")
    func defaultSpaceEmpties() {
        let selection = Selection()
        let app = list(selection, follows: nil)
        app.press(.space)
        #expect(selection.single == "alpha")
        app.press(.space)
        #expect(selection.single == nil)
        app.press(.enter)
        #expect(selection.single == "alpha")
        app.press(.enter)
        #expect(selection.single == nil)
    }

    @Test("Return on the selected row leaves it selected, and still presses the row's button")
    func returnKeepsTheSelection() {
        let selection = Selection()
        let app = TestApp(width: 40, height: 12) {
            List(selection: Binding(get: { selection.single }, set: { selection.single = $0 })) {
                ForEach(rows) { row in
                    Button(row.id) { selection.pressed.append(row.id) }
                }
            }
            .selectionFollowsCursor()
        }
        // The list of buttons has the focus from the start.
        app.press(.down, times: 2)
        #expect(selection.single == "bravo")
        app.press(.enter)
        #expect(selection.single == "bravo")
        #expect(selection.pressed == ["bravo"])
        app.press(.enter)
        #expect(selection.single == "bravo")
        #expect(selection.pressed == ["bravo", "bravo"])
    }

    @Test("A table's Return on the selected row leaves it selected")
    func tableReturnKeepsTheSelection() {
        let selection = Selection()
        let app = table(selection)
        app.press(.down)
        app.press(.enter)
        #expect(selection.single == "alpha")
    }

    @Test("A multiple selection becomes the cursor's row alone; Space and Shift still build one")
    func multipleSelection() {
        let selection = Selection()
        let app = TestApp(width: 40, height: 12) {
            Table(rows, selection: Binding(get: { selection.multiple }, set: { selection.multiple = $0 })) {
                TableColumn("Name", value: \Row.id)
            }
            .selectionFollowsCursor()
        }
        app.press(.tab)
        // From nothing selected the first Down selects the first row, as on
        // macOS ("The first key from an empty selection", 2026-11-16).
        app.press(.down)
        #expect(selection.multiple == ["alpha"])
        app.press(.down)
        #expect(selection.multiple == ["bravo"])
        app.press(.down, modifiers: .shift)
        #expect(selection.multiple == ["bravo", "charlie"])
        app.press(.down)
        #expect(selection.multiple == ["delta"])
        app.press(.up, modifiers: .shift)
        #expect(selection.multiple == ["charlie", "delta"])
        // Ctrl-A selects them all, and a plain arrow then narrows it to one.
        app.press(.character("a"), modifiers: .control)
        #expect(selection.multiple.count == rows.count)
        app.press(.down)
        #expect(selection.multiple == ["delta"])
        // Space keeps its toggle here, the keyboard's Command-click.
        app.press(.space)
        #expect(selection.multiple.isEmpty)
    }

    @Test("An outline's Space on the selected row leaves it selected, a branch's and a leaf's")
    func outlineSpaceKeepsTheSelection() {
        let selection = Selection()
        let tree = [Node(id: "root", children: [Node(id: "leaf")]), Node(id: "other")]
        let app = TestApp(width: 40, height: 12) {
            List(tree, children: \.children, selection: Binding(get: { selection.single }, set: { selection.single = $0 })) {
                Text($0.id)
            }
            .selectionFollowsCursor()
        }
        app.press(.tab)
        app.press(.down)
        #expect(selection.single == "root")
        app.press(.space)
        #expect(selection.single == "root")
        app.press(.right)  // opens root; the cursor stays on it
        app.press(.down)
        #expect(selection.single == "leaf")
        app.press(.space)
        #expect(selection.single == "leaf")
    }

    @Test("A tree table's Left onto the parent selects the parent")
    func treeLeftSelectsParent() {
        let selection = Selection()
        let tree = [Node(id: "root", children: [Node(id: "leaf")]), Node(id: "other")]
        let app = TestApp(width: 40, height: 12) {
            Table(tree, children: \.children, selection: Binding(get: { selection.single }, set: { selection.single = $0 })) {
                TableColumn("Name", value: \Node.id)
            }
            .selectionFollowsCursor()
        }
        app.press(.tab)
        // From nothing selected Down selects the first row, root ("The first
        // key from an empty selection", 2026-11-16), and Right opens it.
        app.press(.down)
        #expect(selection.single == "root")
        app.press(.right)  // opens root; the cursor stays on it
        app.press(.down)
        #expect(selection.single == "leaf")
        app.press(.left)
        #expect(selection.single == "root")
    }
}
