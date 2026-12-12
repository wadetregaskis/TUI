//  🖥️ TUI — A Terminal UI framework for Swift
//  ResizeContentAnchorTests.swift
//
//  A scroll view of a lazy stack keeps the ROW the person scrolled to across
//  a resize, not a line (`Documentation/Layout and scrolling/Scroll
//  anchoring.md` §6): growing back to another width than the one it was
//  scrolled at, which wraps the rows differently, or past rows inserted above
//  it while the terminal was small, shows the same row at the top.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Observation
import Testing

import TUITesting

@Observable
private final class RowModel {
    var ids: [Int]

    /// Rows past 256 are walked from an anchor, by estimate; fewer are placed
    /// exactly.
    init(count: Int) { ids = Array(0..<count) }
}

/// Ten rows long enough to wrap at sixty columns, then short ones.
private struct LazyRowsPage: View {
    let model: RowModel
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(model.ids, id: \.self) { id in
                    if id < 10 {
                        Text("Row \(id) has words enough that it wraps onto a second line at a width of sixty")
                    } else {
                        Text("Row \(id)")
                    }
                }
            }
        }
    }
}

@MainActor
@Suite("A resize keeps the row a lazy stack was scrolled to")
struct ResizeContentAnchorTests {
    /// The first line of the page that shows a row.
    private func topRow(_ app: TestApp) -> String {
        guard let line = app.screen.lines.first(where: { $0.contains("Row ") }),
            let start = line.range(of: "Row ")
        else { return "" }
        return "Row " + line[start.upperBound...].prefix { $0.isNumber }
    }

    /// A taller terminal pulls the view back from its end, a forced scroll;
    /// the row it was scrolled to comes back at another width, which wraps the
    /// ten rows at the top onto two lines each.
    @Test("Grown back to another width, which wraps the rows above differently, the same row is at the top")
    func anotherWidth() {
        let model = RowModel(count: 60)
        let app = TestApp(width: 100, height: 24) { LazyRowsPage(model: model) }
        app.press(.down, times: 30)
        let chosen = topRow(app)
        #expect(chosen == "Row 30", "\(app.screen)")
        app.resize(width: 100, height: 40)
        #expect(topRow(app) != chosen, "the taller terminal pulls it back from its end")
        app.resize(width: 60, height: 24)
        #expect(topRow(app) == chosen, "\(app.screen)")
    }

    @Test(
        "Rows inserted above while the terminal was small: growing back shows the row it was scrolled to",
        arguments: [60, 400])
    func rowsInsertedAboveMeanwhile(count: Int) {
        let model = RowModel(count: count)
        let app = TestApp(width: 100, height: 24) { LazyRowsPage(model: model) }
        app.press(.down, times: 12)
        let chosen = topRow(app)
        #expect(chosen == "Row 12", "\(app.screen)")
        app.resize(width: 40, height: 12)
        model.ids.insert(contentsOf: 1000..<1005, at: 0)
        _ = app.screen
        app.resize(width: 100, height: 24)
        #expect(topRow(app) == chosen, "\(app.screen)")
    }
}
