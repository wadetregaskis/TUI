//  🖥️ TUI — A Terminal UI framework for Swift
//  TableEdgeCaseBugTests.swift
//
//  Created by Testing
//  License: MIT

import Testing

@testable import TUIAppTestSupport
import TUICore
@testable import TUIFoundation
@testable import TUILists
@testable import TUITables
@testable import TUITestSupport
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

    /// A table an app gives no columns, which a column behind an `if` does:
    /// the horizontal window then has no stops to take its offset from.
    @Test("A table whose only column is switched off measures, draws and takes keys", arguments: [true, false])
    func tableWithNoColumns(hasRows: Bool) {
        let rows = hasRows ? [TreeRow(id: 1, name: "One", value: "v1"), TreeRow(id: 2, name: "Two", value: "v2")] : []
        let showsName = false
        let table = Table(rows) {
            if showsName {
                TableColumn("Name", value: \.name)
            }
        }
        .focusID("no-columns")
        let harness = InputChainHarness(width: 30, height: 6)
        let first = harness.frame(table)
        #expect(!first.strippedLines.joined().contains("One"), "no column, so no cell: \(first.strippedLines)")
        for key in [Key.right, .left, .down, .up, .end, .home] {
            _ = harness.press(KeyEvent(key: key))
            #expect(harness.frame(table).strippedLines == first.strippedLines, "after \(key)")
        }
        let size = measureChild(
            table, proposal: ProposedViewSize(width: 30, height: 6),
            context: RenderContext(availableWidth: 30, availableHeight: 6, tuiContext: TUIContext()))
        #expect(size.width <= 30 && size.height <= 6 && size.width >= 0 && size.height >= 0, "\(size)")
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
        #expect(size.width == 1)
        #expect(size.height == 3)
        let buffer = renderToBuffer(table, context: context)
        #expect(buffer.strippedLines == ["╭", "│", "╰"])
    }
}
