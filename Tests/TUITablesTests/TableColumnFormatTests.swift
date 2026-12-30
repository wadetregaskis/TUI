//  🖥️ TUI — A Terminal UI framework for Swift
//  TableColumnFormatTests.swift
//
//  `TableColumn(_:value:format:)` and `Table.onMove(_:)` with a collection
//  binding.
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
@Suite("TableColumn FormatStyle initialisers and Table binding onMove")
struct TableColumnFormatTests {
    private struct Badge: Equatable, Sendable {
        let label: String
    }

    private struct BadgeFormat: FormatStyle {
        var prefix: String
        func format(_ value: Badge) -> String { "\(prefix)\(value.label)" }
    }

    private struct NumberUnitFormat: FormatStyle {
        var unit: String
        func format(_ value: Int) -> String { "\(value) \(unit)" }
    }

    private struct MagnitudeComparator: SortComparator {
        var order: SortOrder = .forward
        func compare(_ lhs: Int, _ rhs: Int) -> ComparisonResult {
            let left = abs(lhs)
            let right = abs(rhs)
            let forward: ComparisonResult =
                if left < right {
                    .orderedAscending
                } else if left > right {
                    .orderedDescending
                } else {
                    .orderedSame
                }
            if order == .forward { return forward }
            return forward == .orderedAscending
                ? .orderedDescending
                : (forward == .orderedDescending ? .orderedAscending : .orderedSame)
        }
    }

    private struct Item: Identifiable, Equatable, Sendable {
        let id: Int
        let size: Int
        let badge: Badge
    }

    private static let sample = [
        Item(id: 1, size: -20, badge: Badge(label: "alpha")),
        Item(id: 2, size: 5, badge: Badge(label: "beta")),
        Item(id: 3, size: 12, badge: Badge(label: "gamma")),
    ]

    private static let variableTitle = "Size"

    @TableColumnBuilder<Item, KeyPathComparator<Item>>
    private var sortableComparable: some TableColumnContent<Item, KeyPathComparator<Item>> {
        TableColumn("Size", value: \.size, format: NumberUnitFormat(unit: "B"))
        TableColumn(Self.variableTitle, value: \.size, format: NumberUnitFormat(unit: "B"))
        TableColumn(Text(verbatim: "Size"), value: \.size, format: NumberUnitFormat(unit: "B"))
        // Non-Comparable FormatInput still sits cleanly inside a sortable table as an unsortable column.
        TableColumn("Badge", value: \.badge, format: BadgeFormat(prefix: "#"))
    }

    @TableColumnBuilder<Item, KeyPathComparator<Item>>
    private var sortableCustomComparator: some TableColumnContent<Item, KeyPathComparator<Item>> {
        TableColumn("Size", value: \.size, format: NumberUnitFormat(unit: "B"), comparator: MagnitudeComparator())
        TableColumn(
            Self.variableTitle, value: \.size, format: NumberUnitFormat(unit: "B"),
            comparator: MagnitudeComparator())
        TableColumn(
            Text(verbatim: "Size"), value: \.size, format: NumberUnitFormat(unit: "B"),
            comparator: MagnitudeComparator())
    }

    @TableColumnBuilder<Item, Never>
    private var unsortable: some TableColumnContent<Item, Never> {
        TableColumn("Size", value: \.size, format: NumberUnitFormat(unit: "B"))
        TableColumn(Self.variableTitle, value: \.size, format: NumberUnitFormat(unit: "B"))
        TableColumn(Text(verbatim: "Size"), value: \.size, format: NumberUnitFormat(unit: "B"))
        TableColumn("Badge", value: \.badge, format: BadgeFormat(prefix: "#"))
    }

    @Test("Formatted key-path columns mark namesAProperty, format values, and sort by the underlying property")
    func sortableFormattedColumns() {
        let columns = _TableColumnList(of: sortableComparable).specs
        #expect(columns.count == 4)
        for index in 0..<3 {
            let column = columns[index]
            #expect(column.namesAProperty)
            #expect(column.valueKeyPath == \Item.size)
            #expect(column.cellFormat == AnyHashable(NumberUnitFormat(unit: "B")))
            guard let comparator = column.sortComparator as? KeyPathComparator<Item> else {
                Issue.record("expected KeyPathComparator on column \(index)")
                continue
            }
            #expect(Self.sample.sorted(using: comparator).map(\.size) == [-20, 5, 12] as [Int])
        }
        // Fourth column has a non-Comparable value, so it takes the unsortable overload inside a sortable table.
        #expect(columns[3].namesAProperty)
        #expect(columns[3].sortComparator == nil)
    }

    @Test("Formatted key-path columns honour an explicit SortComparator")
    func explicitComparatorFormattedColumns() {
        let columns = _TableColumnList(of: sortableCustomComparator).specs
        #expect(columns.count == 3)
        for column in columns {
            #expect(column.namesAProperty)
            guard let comparator = column.sortComparator as? KeyPathComparator<Item> else {
                Issue.record("expected KeyPathComparator")
                continue
            }
            #expect(Self.sample.sorted(using: comparator).map(\.size) == [5, 12, -20] as [Int])
        }
    }

    @Test("Unsortable formatted key-path columns format values without a comparator")
    func unsortableFormattedColumns() {
        let context = makeRenderContext(width: 40, height: 10)
        let columns = _TableColumnList(of: unsortable).specs
        #expect(columns.count == 4)
        for column in columns {
            #expect(column.namesAProperty)
            #expect(column.sortComparator == nil)
        }
        let col: TableColumn<Item, Never, Text, Text> = TableColumn(
            "Size", value: \.size, format: NumberUnitFormat(unit: "KB"))
        #expect(col.value(for: Self.sample[1], context: context) == "5 KB")
    }

    @Test("Changing a column's FormatStyle invalidates the table's kept row memo")
    func changingFormatStyleInvalidatesRowMemo() {
        let tui = TUIContext()
        var env = EnvironmentValues()
        env.focusManager = FocusManager()
        env.applyRuntimeServices(from: tui)

        func draw(unit: String) -> String {
            let context = RenderContext(availableWidth: 40, availableHeight: 8, environment: env, tuiContext: tui)
            let table = Table(Self.sample) {
                TableColumn("Size", value: \.size, format: NumberUnitFormat(unit: unit))
                TableColumn("Badge", value: \.badge, format: BadgeFormat(prefix: unit == "B" ? "#" : "@"))
            }
            return renderToBuffer(table, context: context).lines.map(\.stripped).joined(separator: "\n")
        }

        let first = draw(unit: "B")
        #expect(first.contains("12 B"))
        #expect(first.contains("#gamma"))

        // Second frame with identical rows and geometry, but updated FormatStyle values:
        // must re-format rather than serving stale memoised lines.
        let second = draw(unit: "MB")
        #expect(second.contains("12 MB"))
        #expect(second.contains("@gamma"))
        #expect(!second.contains("12 B"))
    }
}
