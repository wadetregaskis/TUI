//  🖥️ TUI — A Terminal UI framework for Swift
//  TableRowBackgroundTests.swift
//
//  `.listRowBackground(_:)` on a table cell's view fills the cell's whole row:
//  its selection gutter, every column and the gaps between them, under the
//  selection and the focus and over the stripe (TABLE-ROW-BG).
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUILists
@testable import TUITables
@testable import TUITestSupport

@MainActor
@Suite("Table row backgrounds")
struct TableRowBackgroundTests {

    private struct Row: Identifiable, Sendable, Equatable {
        let id: Int
        let name: String
        var children: [Self]?
    }

    private static let rows = (0..<5).map { Row(id: $0, name: "row\($0)") }
    private static let tint = Color.rgb(200, 30, 30)
    private static let tintCells = SGRState.Colour.rgb(200, 30, 30)

    /// Two columns, the first cell of each row in `tinted` asking for the tint.
    private func table(tinting tinted: Set<Int>, selection: Int?, notesLines: Int = 1) -> some View {
        Table(Self.rows, selection: .constant(selection)) {
            TableColumn("Name") { (row: Row) in
                Text(verbatim: row.name).listRowBackground(tinted.contains(row.id) ? Self.tint : nil)
            }
            TableColumn("Notes") { (row: Row) in
                Text(verbatim: notesLines > 1 ? "a\nb" : "n\(row.id)")
            }
            .lineLimit(notesLines)
        }
    }

    private func render(_ view: some View, width: Int = 30, height: Int = 12) -> FrameBuffer {
        ColorDepth.withCurrent(.truecolor) {
            renderToBuffer(view, context: makeRenderContext(width: width, height: height))
        }
    }

    /// The lines holding `needle`, in order.
    private func lines(_ needle: String, in buffer: FrameBuffer) -> [String] {
        buffer.lines.filter { $0.stripped.contains(needle) }
    }

    /// The background of every column of `line`.
    private func grounds(_ line: String) -> [SGRState.Colour?] {
        paintedCells(line).map(\.state.backgroundColour)
    }

    @Test("A tinted row is the tint from its gutter across every column and gap", arguments: [1, 2])
    func tintedRowIsFilled(row: Int) throws {
        // Row 1 is striped and row 2 is not: the tint is drawn over the stripe.
        let buffer = render(table(tinting: [row], selection: 4).tableStyle(.inset))
        let line = try #require(lines("row\(row)", in: buffer).first)
        let shown = grounds(line)
        try #require(shown.count >= 20, "\(line.debugDescription)")
        #expect(shown.allSatisfy { $0 == Self.tintCells }, "\(line.debugDescription)")
    }

    @Test("A tinted row in a bordered table is the tint between its borders")
    func borderedTintedRowIsFilled() throws {
        let buffer = render(table(tinting: [1], selection: 4).tableStyle(.bordered))
        let line = try #require(lines("row1", in: buffer).first)
        let cells = paintedCells(line)
        let inside = try #require(cells.firstIndex { $0.glyph == "│" }).advanced(by: 1)
        let end = try #require(cells.lastIndex { $0.glyph == "│" })
        try #require(end - inside >= 20, "\(line.debugDescription)")
        #expect(cells[inside..<end].allSatisfy { $0.state.backgroundColour == Self.tintCells }, "\(line.debugDescription)")
    }

    @Test("Every line of a tinted multi-line row is the tint")
    func multiLineTintedRowIsFilled() throws {
        let buffer = render(table(tinting: [1], selection: 4, notesLines: 2).tableStyle(.inset), height: 16)
        let first = try #require(lines("row1", in: buffer).first)
        let index = try #require(buffer.lines.firstIndex(of: first))
        for line in buffer.lines[index...(index + 1)] {
            #expect(grounds(line).allSatisfy { $0 == Self.tintCells }, "\(line.debugDescription)")
        }
    }

    @Test("A selected tinted row shows its selection, not the tint")
    func selectionWinsOverTheTint() throws {
        let tinted = render(table(tinting: [2], selection: 2).tableStyle(.inset))
        let plain = render(table(tinting: [], selection: 2).tableStyle(.inset))
        let line = try #require(lines("row2", in: tinted).first)
        #expect(!grounds(line).contains(Self.tintCells), "\(line.debugDescription)")
        #expect(line == lines("row2", in: plain).first)
    }

    @Test("A row without a tint draws as it did")
    func untintedRowsAreUnchanged() {
        let tinted = render(table(tinting: [1], selection: 4).tableStyle(.inset))
        let plain = render(table(tinting: [], selection: 4).tableStyle(.inset))
        #expect(tinted.lines.count == plain.lines.count)
        for (drawn, was) in zip(tinted.lines, plain.lines) where !drawn.stripped.contains("row1") {
            #expect(drawn == was)
        }
    }

    @Test("A row given a tint while its text stays the same is drawn tinted")
    func tintArrivingOnAKeptRowRepaints() throws {
        let context = makeRenderContext(width: 30, height: 12)
        var tinted: Set<Int> = []
        func frame() -> FrameBuffer {
            ColorDepth.withCurrent(.truecolor) {
                renderToBuffer(table(tinting: tinted, selection: 4).tableStyle(.inset), context: context)
            }
        }
        for _ in 0..<3 { _ = frame() }
        tinted = [2]
        let line = try #require(lines("row2", in: frame()).first)
        #expect(grounds(line).allSatisfy { $0 == Self.tintCells }, "\(line.debugDescription)")
        tinted = []
        let cleared = try #require(lines("row2", in: frame()).first)
        #expect(!grounds(cleared).contains(Self.tintCells), "\(cleared.debugDescription)")
    }

    @Test("A tinted row of a hierarchical table is the tint across its disclosure and cells")
    func hierarchicalTintedRowIsFilled() throws {
        let tree = [
            Row(id: 0, name: "root0", children: [Row(id: 10, name: "leaf")]),
            Row(id: 1, name: "root1", children: [Row(id: 11, name: "leaf")]),
            Row(id: 2, name: "root2"),
        ]
        let view = Table(tree, children: \.children, selection: .constant(Int?.some(2))) {
            TableColumn("Name") { (row: Row) in
                Text(verbatim: row.name).listRowBackground(row.id == 1 ? Self.tint : nil)
            }
            TableColumn("ID") { (row: Row) in Text(verbatim: String(row.id)) }
        }
        let buffer = render(view.tableStyle(.inset))
        let line = try #require(lines("root1", in: buffer).first)
        #expect(grounds(line).allSatisfy { $0 == Self.tintCells }, "\(line.debugDescription)")
    }
}
