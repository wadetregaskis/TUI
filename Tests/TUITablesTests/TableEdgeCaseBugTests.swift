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

    @Test("TableHorizontalWindow handles empty stops, negative start, and out-of-range first without trapping")
    func horizontalWindowBoundaryGuards() {
        let emptyWindow = TableHorizontalWindow(
            first: 3, widths: [], stops: [], minimums: [], extent: 0, viewport: 10,
            showsVerticalBar: false, barLines: 0)
        #expect(emptyWindow.offset == 0)

        #expect(
            TableHorizontalWindow.revealing(
                column: 0, from: -2, widths: [10, 10], spacing: 1, viewport: 10, stops: []) == 0)
        #expect(
            TableHorizontalWindow.revealing(
                column: 1, from: -1, widths: [10, 10], spacing: 1, viewport: 10, stops: [0, 11]) == 1)
        #expect(
            TableHorizontalWindow.shownWidths(from: 5, of: [10, 10], spacing: 1, viewport: 8) == [8])
        #expect(
            TableHorizontalWindow.shownWidths(from: -1, of: [10, 10], spacing: 1, viewport: 0) == [1])
    }

    @Test("Empty Table at 1-cell width with empty placeholder measures and renders without trapping")
    func emptyTableAtNarrowWidthWithEmptyPlaceholder() {
        let rows: [TreeRow] = []
        let table = Table(rows) {
            TableColumn("Name", value: \.name)
        }
        .listEmptyPlaceholder("")
        let context = RenderContext(availableWidth: 1, availableHeight: 3, tuiContext: TUIContext())
        let size = measureChild(table, proposal: ProposedViewSize(width: 1, height: 3), context: context)
        #expect(size.width >= 0)
        #expect(size.height >= 1)
        let buffer = renderToBuffer(table, context: context)
        #expect(!buffer.lines.isEmpty)
    }
}
