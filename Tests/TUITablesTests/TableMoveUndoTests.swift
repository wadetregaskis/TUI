//  🖥️ TUI — A Terminal UI framework for Swift
//  TableMoveUndoTests.swift
//
//  `Table.onMove(_:)` with a collection binding registers undo and redo steps.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUIFoundation
@testable import TUILists
@testable import TUITables
@testable import TUITestSupport

@MainActor
@Suite("Table binding onMove undo")
struct TableMoveUndoTests {
    private struct Item: Identifiable, Equatable, Sendable {
        let id: Int
        let name: String
    }

    @Test("Table.onMove with a collection binding reorders rows and registers undo and redo steps")
    func tableBindingOnMoveRegistersUndo() {
        var rows = [Item(id: 1, name: "a"), Item(id: 2, name: "b"), Item(id: 3, name: "c")]
        let binding = Binding(get: { rows }, set: { rows = $0 })
        let tui = TUIContext()
        var env = EnvironmentValues()
        let focus = FocusManager()
        let undo = UndoManager()
        undo.groupsByEvent = false
        env.focusManager = focus
        env.undoManager = undo
        env.applyRuntimeServices(from: tui)

        let context = RenderContext(availableWidth: 40, availableHeight: 8, environment: env, tuiContext: tui)
        let table = Table(rows, selection: .constant(Int?.none)) {
            TableColumn("Name", value: \.name)
        }
        .onMove(binding)
        _ = renderToBuffer(table, context: context)

        guard let handler = focus.currentFocused as? ItemListHandler<Int> else {
            Issue.record("expected focused ItemListHandler")
            return
        }
        handler.onMove?(IndexSet(integer: 0), 3)
        #expect(rows.map(\.id) == [2, 3, 1] as [Int])
        #expect(undo.canUndo)

        undo.undo()
        #expect(rows.map(\.id) == [1, 2, 3] as [Int])
        undo.redo()
        #expect(rows.map(\.id) == [2, 3, 1] as [Int])
    }
}
