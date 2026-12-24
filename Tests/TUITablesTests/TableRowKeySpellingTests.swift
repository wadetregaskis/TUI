//  🖥️ TUI — A Terminal UI framework for Swift
//  TableRowKeySpellingTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
import TUITables
@testable import TUITestSupport

/// A row's cells that are rendered share the row's place, which its id is spelled
/// for: once a row, however many columns it has.
@MainActor
@Suite("A table row's id is spelled once for all its cells")
struct TableRowKeySpellingTests {
    /// How many times ids were spelled.
    private final class Spellings {
        var count = 0
    }

    /// An id of an app's own, which says how often it's described.
    private struct ID: Hashable, CustomStringConvertible {
        let number: Int
        let spellings: Spellings

        var description: String {
            spellings.count += 1
            return "row \(number)"
        }

        static func == (left: Self, right: Self) -> Bool { left.number == right.number }
        func hash(into hasher: inout Hasher) { hasher.combine(number) }
    }

    private struct Row: Identifiable {
        let id: ID
    }

    /// The cells of one table, and the ids spelled to draw it.
    private func drawn(@TableColumnBuilder<Row, Never> _ columns: () -> some TableColumnContent<Row, Never>) -> (text: String, spelled: Int) {
        let spellings = Spellings()
        let rows = (1...3).map { Row(id: ID(number: $0, spellings: spellings)) }
        var environment = EnvironmentValues()
        environment.focusManager = FocusManager()
        let context = RenderContext(
            availableWidth: 60, availableHeight: 12, environment: environment, tuiContext: TUIContext()
        ).isolatingRenderCache()
        let buffer = renderToBuffer(Table(rows, columns: columns), context: context)
        return (buffer.lines.map(\.stripped).joined(separator: "\n"), spellings.count)
    }

    /// A column of rendered cells: a styled text or, `asView`, a view.
    private func column(_ title: String, lines: Int, asView: Bool) -> some TableColumnContent<Row, Never> {
        TableColumn(title) { (row: Row) in
            if asView {
                HStack { Text(verbatim: title + String(row.id.number)).bold() }
            } else {
                Text(verbatim: title + String(row.id.number)).bold()
            }
        }
        .lineLimit(lines)
        .width(6)
    }

    @Test("Three more columns spell no more ids", arguments: [1, 2], [false, true])
    func oncePerRow(lines: Int, asView: Bool) {
        let one = drawn { column("a", lines: lines, asView: asView) }
        let four = drawn {
            column("a", lines: lines, asView: asView)
            column("b", lines: lines, asView: asView)
            column("c", lines: lines, asView: asView)
            column("d", lines: lines, asView: asView)
        }
        #expect(one.spelled > 0)
        #expect(four.spelled == one.spelled)
        for cell in ["a1", "b1", "c1", "d1", "a3", "d3"] { #expect(four.text.contains(cell)) }
    }
}
