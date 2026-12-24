//  🖥️ TUI — A Terminal UI framework for Swift
//  SplitEdgeReadingTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUINavigation

/// The cells a split view's divider reads off its panes' edges are the ones a
/// row taken apart cell by cell has there.
@MainActor
@Suite("Reading a pane's edge")
struct SplitEdgeReadingTests {

    /// `line`'s characters a cell each, `nil` for a wide one's second.
    private func cells(of line: String) -> [Character?] {
        line.stripped.flatMap { character -> [Character?] in
            [character] + [Character?](repeating: nil, count: max(0, character.terminalWidth - 1))
        }
    }

    private let rows = [
        "╭─ title ─╮", "\u{1B}[31m│\u{1B}[0m         \u{1B}[31m│\u{1B}[0m", "│ 漢字漢字│", "漢字漢字漢字", "│short",
        "", "\u{1B}[1m\u{1B}[0m", "e\u{301}│ 👩‍👩‍👧 é    │", "│         │ past", "           ",
        "\u{1B}]8;;https://example.com\u{1B}\\│ link   │\u{1B}]8;;\u{1B}\\",
    ]

    @Test("Each row's first and last cell is the one it has there, whatever is styled or wide", arguments: 0...13)
    func edgeCellsAreTheRows(extent: Int) {
        let buffer = FrameBuffer(lines: rows)
        for leading in [true, false] {
            // Two rows past the last, which have none.
            let edge = SplitEdgeLine.edge(
                of: buffer, leading: leading, across: .horizontal, extent: extent, length: rows.count + 2)
            let expected = (0..<rows.count + 2).map { row -> Character? in
                guard rows.indices.contains(row), extent > 0 else { return nil }
                let cells = cells(of: rows[row])
                let column = leading ? 0 : extent - 1
                return cells.indices.contains(column) ? cells[column] : nil
            }
            #expect(edge == expected, "leading \(leading)")
        }
    }

    /// A pane eleven cells wide whose box's right edge covers `rows` of it.
    private func pane(_ lines: [String], boxed rows: Range<Int>) -> SplitPaneEdges {
        var buffer = FrameBuffer(lines: lines)
        buffer.hitTestRegions = [
            HitTestRegion(offsetX: 10, offsetY: rows.lowerBound, width: 1, height: rows.count, handlerID: .boxColumnMark)
        ]
        return .of(buffer, along: .horizontal, extent: 11, length: lines.count, facing: (leading: false, trailing: true))
    }

    @Test("An edge is a box's where the box covers it or the rest is blank, and not where something else is drawn")
    func boxEdges() {
        let side = "│         │"
        #expect(pane([side, side, side], boxed: 0..<3).trailing == .box)
        #expect(pane([side, side, "short"], boxed: 0..<2).trailing == .box)
        #expect(pane([side, side, "           "], boxed: 0..<2).trailing == .box)
        #expect(pane([side, side, "to the edge"], boxed: 0..<2).trailing != .box)
        #expect(pane(["to the edge", side], boxed: 1..<2).trailing != .box)
    }
}
