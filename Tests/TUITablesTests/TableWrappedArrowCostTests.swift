//  🖥️ TUI — A Terminal UI framework for Swift
//  TableWrappedArrowCostTests.swift
//
//  What an arrow key costs a table whose rows wrap. The key asks how tall the
//  cursor's row is, and the row it moves to, to scroll within one taller
//  than the table; each answer was measured afresh, every cell of the row
//  read again, though the frame before had laid both rows out.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
import TUITables
import TUITesting

/// Counts the cell values a table reads.
@MainActor
private final class Reads {
    var total = 0
}

private struct Entry: Identifiable {
    let id: Int
    var name: String { "entry \(id)" }
    var note: String { "a note long enough to wrap to a second line, for entry \(id)" }
}

@MainActor
@Suite("An arrow key in a wrapped table reads no cell of a row its last frame laid out")
struct TableWrappedArrowCostTests {
    private func app(_ reads: Reads) -> TestApp {
        let entries = (0..<200).map { Entry(id: $0) }
        return TestApp(width: 40, height: 14) {
            Table(entries, selection: .constant(Int?.none)) {
                TableColumn("Name") { (entry: Entry) in
                    reads.total += 1
                    return Text(verbatim: entry.name)
                }
                TableColumn("Note") { (entry: Entry) in
                    reads.total += 1
                    return Text(verbatim: entry.note)
                }
                .lineLimit(3)
            }
        }
    }

    /// Seen failing before: twelve values, the cells of rows the frame before
    /// had laid out.
    @Test("Down from a row on screen to the next reads nothing before the frame it asks for")
    func downReadsNoCells() {
        let reads = Reads()
        let app = app(reads)
        app.press(.tab)
        app.press(.down)
        #expect(app.screen.contains("entry 1"), "\(app.screen)")
        reads.total = 0
        #expect(app.send(KeyEvent(key: .down)), "the table takes the key")
        #expect(reads.total == 0, "the key read \(reads.total) cell values")
    }
}
