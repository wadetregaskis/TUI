//  🖥️ TUI — A Terminal UI framework for Swift
//  TableEdgeCaseBugTests.swift
//
//  Created by Testing
//  License: MIT

import Testing

import TUICore
@testable import TUIFoundation
@testable import TUILists
@testable import TUITables
@testable import TUIView

private struct TreeRow: Identifiable, Equatable {
    let id: Int
    let name: String
    let value: String
    var children: [Self]?
}

@MainActor
@Suite("Table outline ScrollKeyLocate and column-0-only prefix stripping", .serialized)
struct TableEdgeCaseBugTests {

    @Test("ScrollKeyLocate in Table.sizeThatFits finds rows in an outline Table")
    func outlineTableScrollKeyLocateFindsRows() {
        let rows = [
            TreeRow(id: 1, name: "Root", value: "v1", children: [
                TreeRow(id: 2, name: "Child", value: "v2")
            ])
        ]
        let table = Table(rows, children: \.children) {
            TableColumn("Name", value: \.name)
            TableColumn("Value", value: \.value)
        }
        let storage = StateStorage()
        let search = ScrollKeyLocate(key: identityKey(1))
        var context = RenderContext(availableWidth: 40, availableHeight: 10)
        var env = context.environment
        env.stateStorage = storage
        env.scrollKeyLocate = search
        context = context.withEnvironment(env)
        context.isMeasuring = true

        _ = measureChild(table, proposal: ProposedViewSize(width: 40, height: 10), context: context)
        #expect(search.found, "ScrollKeyLocate must find visible root row in an outline Table")
    }
}
