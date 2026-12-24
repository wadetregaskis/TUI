//  🖥️ TUI — A Terminal UI framework for Swift
//  TableInSidewaysScrollViewTests.swift
//
//  A table laid out wider than the window, in a scroll view that scrolls
//  sideways: ⇧→ and ⇧← scroll that, with the focus still in the table. A flat
//  table's ⇧→ moved the focus out of it, and a tree's did nothing. (Found by
//  remora, whose outline is such a table, 2026-12-24.)
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

import TUIApp
import TUIFoundation
@testable import TUITables
import TUITesting

@MainActor
@Suite("⇧→ and ⇧← in a table, in a scroll view that scrolls sideways")
struct TableInSidewaysScrollViewTests {
    struct Row: Identifiable {
        let id: Int
        var children: [Self]?
    }

    @Observable @MainActor
    final class Model {
        var selection: Int?
        var open: Set<Int> = []
        var pressed = 0
    }

    struct Page: View {
        let isTree: Bool
        @Bindable var model: Model
        var width = 70
        @FocusState private var isFocused: Bool

        private var rows: [Row] {
            (0..<4).map { id in Row(id: id, children: isTree && id == 0 ? [Row(id: 10)] : nil) }
        }

        var body: some View {
            VStack(alignment: .leading) {
                ScrollView([.horizontal, .vertical]) {
                    table
                        .focused($isFocused)
                        .frame(width: width, height: 8)
                }
                Button("After") { model.pressed += 1 }
            }
            .defaultFocus($isFocused, true)
        }

        @ViewBuilder private var table: some View {
            if isTree {
                Table(rows, children: \.children, expansion: $model.open, selection: $model.selection) { columns }
            } else {
                Table(rows, selection: $model.selection) { columns }
            }
        }

        @TableColumnBuilder<Row, Never> private var columns: some TableColumnContent<Row, Never> {
            TableColumn("One") { (row: Row) in Text(verbatim: "one \(row.id)") }.width(20)
            TableColumn("Two") { (row: Row) in Text(verbatim: "two \(row.id)") }.width(20)
            TableColumn("Three") { (row: Row) in Text(verbatim: "three \(row.id)") }.width(20)
        }
    }

    @Test("They scroll it both ways and stop at its edges, the focus staying where it is", arguments: [false, true])
    func scroll(isTree: Bool) {
        let model = Model()
        let app = TestApp(width: 40, height: 14) { Page(isTree: isTree, model: model) }
        let focused = app.focusedID
        #expect(!app.screen.text.contains("three 1"))
        for _ in 0..<12 { app.press(.right, modifiers: .shift) }
        #expect(app.screen.text.contains("three 1"))
        #expect(!app.screen.text.contains("one 1"))
        #expect(app.focusedID == focused)
        for _ in 0..<12 { app.press(.left, modifiers: .shift) }
        #expect(app.screen.text.contains("one 1"))
        #expect(app.focusedID == focused)
        #expect(model.open.isEmpty)
    }

    @Test("A tree keeps them where nothing around it scrolls sideways")
    func treeAlone() {
        let model = Model()
        let app = TestApp(width: 90, height: 14) { Page(isTree: true, model: model) }
        let focused = app.focusedID
        app.press(.down)
        for _ in 0..<3 { app.press(.right, modifiers: .shift) }
        #expect(app.focusedID == focused)
    }

    @Test("→ alone still moves the focus on from a flat table")
    func plainArrow() {
        let model = Model()
        let app = TestApp(width: 40, height: 14) { Page(isTree: false, model: model) }
        let focused = app.focusedID
        app.press(.right)
        #expect(app.focusedID != focused)
    }
}
