//  🖥️ TUI — A Terminal UI framework for Swift
//  TableSingleWideColumnTests.swift
//
//  A table of one column wider than the table. Two columns too wide throw to
//  the window of columns, which cuts the one drawn to the table; one column
//  never did, and was laid out at its own width: its text ran off the edge
//  with no "…", trailing text was pushed out of sight, and the scrollbar's
//  cell was drawn past the edge with it.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUICore
@testable import TUIFoundation
@testable import TUITables
import TUITesting
@testable import TUITestSupport
@testable import TUIView

@MainActor
@Suite("A table's only column, wider than the table, is cut to it")
struct TableSingleWideColumnTests {
    private struct Message: Identifiable, Sendable {
        let id: Int
        let text: String
    }

    /// A hundred cells: "0123456789" ten times.
    private static let long = String(repeating: "0123456789", count: 10)

    private static let few = [Message(id: 0, text: long), Message(id: 1, text: "short")]

    /// A table of `messages` in forty cells, its bar beside its rows.
    private func app<Columns: TableColumnContent>(
        _ messages: [Message], @TableColumnBuilder<Message, Never> columns: @escaping () -> Columns
    ) -> TestApp where Columns.TableRowValue == Message {
        TestApp(width: 40, height: 10) {
            Table(messages, columns: columns)
                .scrollIndicatorPlacement(.besideContent)
                .inRegularSizeClasses()
        }
    }

    @Test("A long value ends in an ellipsis, inside the border", arguments: [true, false])
    func cutWithAnEllipsis(fit: Bool) throws {
        let app = app(Self.few) {
            if fit {
                TableColumn("Message", value: \Message.text).width(.fit)
            } else {
                TableColumn("Message", value: \Message.text).width(60)
            }
        }
        let line = try #require(app.screen.line(containing: "0123456789"), "\(app.screen)")
        #expect(line.contains("…"), "\(app.screen)")
        #expect(app.screen.lines.allSatisfy { $0.count <= 40 })
        let border = try #require(line.last)
        #expect(border == "│" || border == "┃", "the row ends at the border: '\(line)'")
    }

    @Test("Trailing text stays in sight")
    func trailingStaysInSight() {
        let app = app(Self.few) {
            TableColumn("Message", value: \Message.text).width(.fit).alignment(.trailing)
        }
        #expect(app.screen.contains("Message"), "\(app.screen)")
        #expect(app.screen.contains("short"), "\(app.screen)")
    }

    @Test("With more rows than lines, the long row is cut before the scrollbar, which stays in sight")
    func scrollbarStaysInSight() throws {
        let many = [Message(id: 0, text: Self.long)] + (1..<50).map { Message(id: $0, text: "row \($0)") }
        let app = app(many) { TableColumn("Message", value: \Message.text).width(.fit) }
        app.press(.tab)
        let rows = app.screen.lines.filter { $0.contains("row ") || $0.contains("0123456789") }
        try #require(rows.count >= 4, "\(app.screen)")
        for row in rows {
            #expect(row.count == 40, "'\(row)' in\n\(app.screen)")
        }
        // The bar's column is inside the border, and the long value ends
        // short of it.
        let bar = try #require(app.screen.location(of: "▲") ?? app.screen.location(of: "▼"), "\(app.screen)")
        #expect(bar.x < 39, "\(app.screen)")
        let long = try #require(app.screen.line(containing: "0123456789"), "\(app.screen)")
        let cut = try #require(Array(long).firstIndex(of: "…"), "the long value is cut: \(app.screen)")
        #expect(cut < bar.x, "and ends before the bar's column: \(app.screen)")
    }

    @Test("The table measures as wide as it draws")
    func measuresAsItDraws() {
        let table = Table(Self.few) {
            TableColumn("Message", value: \Message.text).width(.fit)
        }
        let context = makeRenderContext(width: 40, height: 10)
        let measured = measureChild(table, proposal: ProposedViewSize(width: 40, height: 10), context: context)
        let drawn = renderToBuffer(table, context: context)
        #expect(measured.width == drawn.width, "measured \(measured.width), drawn \(drawn.width)")
        #expect(drawn.width <= 40)
    }

    @Test("A column that fits keeps its width: a narrow table still hugs")
    func fittingColumnKeepsItsWidth() {
        let table = Table([Message(id: 1, text: "short")]) {
            TableColumn("Message", value: \Message.text).width(.fit)
        }
        .fixedSize(horizontal: true, vertical: false)
        let drawn = renderToBuffer(table, context: makeRenderContext(width: 40, height: 10))
        #expect(drawn.width < 20, "\(drawn.lines.map(\.stripped))")
    }
}
