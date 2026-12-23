//  🖥️ TUI — A Terminal UI framework for Swift
//  ListTallRowCostTests.swift
//
//  What a row as tall as its list costs. Such a row may have been cut by the
//  list's height, so it is measured to find out, and one that was is drawn
//  again at its own height (`ListTallRowTests`). That was done on every frame
//  the row was drawn in: in a list a few lines high, where every row is as
//  tall as the list, each frame measured every row on screen, its bodies run
//  again, and a row taller than the list was never served from its memo. A
//  row is measured when it is first drawn, and again when it changes.
//
//  And what a row costs that the list draws only for its height: the rows
//  drawn for the scroll bar's extent, most of them out of sight. One taller
//  than the list was drawn a second time, at its own height, to be counted.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

import TUIApp
@testable import TUICore
@testable import TUIFoundation
import TUILists
import TUITesting
@testable import TUIView

/// A list's row: its words, which may be many lines of them.
private struct Line: Identifiable, Equatable {
    let id: Int
    var text: String
}

/// The rows of a list, to change under it.
@Observable
@MainActor
private final class Lines {
    var all: [Line]

    init(_ all: [Line]) { self.all = all }
}

/// A row with a body of its own, so that a walk of it runs one.
private struct LineRow: View {
    let line: Line

    var body: some View {
        HStack(spacing: 1) {
            Text(verbatim: line.text)
            Spacer()
            Text(verbatim: "#\(line.id)")
        }
    }
}

/// A row of several views in a column, which reports no more than the height
/// it is offered: its own height is found by the ladder.
private struct ColumnRow: View {
    let line: Line

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(line.text.split(separator: "\n").enumerated()), id: \.offset) { Text(verbatim: String($0.element)) }
        }
    }
}

@MainActor
@Suite("A list row as tall as its list is measured when it is first drawn, not on every frame")
struct ListTallRowCostTests {
    /// Thirty lines, "line 0" to "line 29".
    private static let long = (0..<30).map { "line \($0)" }.joined(separator: "\n")

    /// A list of `lines` in a terminal `height` lines tall, which is the
    /// height its rows are offered; two of them are its border's.
    private func app(_ lines: Lines, height: Int = 12, column: Bool = false) -> TestApp {
        TestApp(width: 30, height: height) {
            List(selection: .constant(Int?.none)) {
                ForEach(lines.all) { line in
                    if column { ColumnRow(line: line) } else { LineRow(line: line) }
                }
            }
        }
    }

    /// The bodies a frame that changes nothing runs, and the measures it
    /// misses, with the list drawn and at rest.
    private func idleFrame(_ app: TestApp) -> (bodies: Int, misses: Int) {
        _ = app.screen
        app.advance(by: .milliseconds(50))
        let cache = app.headless.renderCache
        let before = (cache.rowWork.bodies, cache.measureMemoTotals.misses)
        app.advance(by: .milliseconds(50))
        return (cache.rowWork.bodies - before.0, cache.measureMemoTotals.misses - before.1)
    }

    /// The long row's lines on the screen, by their numbers.
    private func shown(_ app: TestApp) -> Set<Int> {
        Set(
            app.screen.lines.compactMap { line -> Int? in
                guard let range = line.range(of: "line ") else { return nil }
                return Int(line[range.upperBound...].prefix { $0.isNumber })
            })
    }

    /// `count` rows of `lines` lines each.
    private static func rows(_ count: Int, lines: Int = 1) -> [Line] {
        (0..<count).map { row in Line(id: row, text: (0..<lines).map { "row \(row).\($0)" }.joined(separator: "\n")) }
    }

    /// Seen failing before: each frame measured the rows on screen, their
    /// bodies run again.
    @Test("Rows as tall as the list is offered cost a frame what rows shorter than that do", arguments: [false, true])
    func rowsAsTallAsTheList(column: Bool) {
        // Rows of four lines, offered four, and offered twelve: only a row as
        // tall as the offer can have been cut by it, so only the first are
        // ever measured.
        let tight = idleFrame(app(Lines(Self.rows(40, lines: 4)), height: 4, column: column))
        let roomy = idleFrame(app(Lines(Self.rows(40, lines: 4)), height: 12, column: column))
        #expect(tight.bodies <= roomy.bodies, "\(tight) against \(roomy)")
        #expect(tight.misses <= roomy.misses, "\(tight) against \(roomy)")
    }

    /// Seen failing before: each frame drew the row twice and measured it.
    @Test("A row taller than the list costs a frame that changes nothing no more than a short one", arguments: [false, true])
    func rowTallerThanTheList(column: Bool) {
        let tall = app(Lines([Line(id: 0, text: "head"), Line(id: 1, text: Self.long), Line(id: 2, text: "tail")]), column: column)
        #expect(shown(tall).contains(8), "the long row is on the screen: \(tall.screen)")
        let short = idleFrame(app(Lines(Self.rows(3)), column: column))
        let cost = idleFrame(tall)
        #expect(cost.bodies <= short.bodies, "\(cost) against \(short)")
        #expect(cost.misses <= short.misses, "\(cost) against \(short)")
    }

    /// The rows composed and the bodies run from the app's first frame to the
    /// one after its list takes the focus, and with it a scroll bar: the frame
    /// that draws rows out of sight for the bar's extent.
    private func untilTheBarIsDrawn(_ app: TestApp) -> (rendered: Int, bodies: Int) {
        _ = app.screen
        app.press(.tab)
        #expect(app.screen.contains("▼"), "the list has its bar: \(app.screen)")
        let work = app.headless.renderCache.rowWork
        return (work.rendered, work.bodies)
    }

    /// Seen failing before: each of the 64 rows drawn for the bar was composed
    /// twice, 134 rows and 410 bodies for 67 and 276.
    @Test("A row taller than the list, drawn only for the scroll bar's extent, is not drawn again at its own height")
    func rowsDrawnForTheBarAreDrawnOnce() {
        // Three hundred rows, so the bar's extent is 64 of them: of fourteen
        // lines each, offered twelve, and of twelve, which are as tall as the
        // offer, so measured as well as drawn, and no more.
        let taller = untilTheBarIsDrawn(app(Lines(Self.rows(300, lines: 14))))
        let fitting = untilTheBarIsDrawn(app(Lines(Self.rows(300, lines: 12))))
        #expect(fitting.rendered >= 64, "the rows for the bar are drawn: \(fitting)")
        // The rows on the screen, and those the list's scrolling asks about,
        // are drawn whole, a second drawing: four of them, 71 rows for 67.
        #expect(taller.rendered <= fitting.rendered + 8, "\(taller) against \(fitting)")
        #expect(taller.bodies <= fitting.bodies + 16, "\(taller) against \(fitting)")
    }

    @Test("The scroll bar counts a row out of sight at its own height, taller than the list or not")
    func barCountsRowsAtTheirOwnHeight() {
        // Ten lines on the screen, and forty more below them: in two rows of
        // twenty, each taller than the list, and in four of ten, which fit.
        let onScreen = [Line(id: 0, text: "first\nsecond")] + (1...8).map { Line(id: $0, text: "row \($0)") }
        func below(_ count: Int, lines: Int) -> [Line] {
            (0..<count).map { row in Line(id: 100 + row, text: (0..<lines).map { "below \($0)" }.joined(separator: "\n")) }
        }
        func screen(_ rows: [Line]) -> TestScreen {
            let app = app(Lines(onScreen + rows))
            _ = app.screen
            app.press(.tab)
            return app.screen
        }
        let taller = screen(below(2, lines: 20))
        #expect(taller.contains("▼") && taller.contains("row 8"), "\(taller)")
        #expect(taller == screen(below(4, lines: 10)), "\(taller)")
        // And not at the list's height, which is what the row is drawn at.
        #expect(taller != screen(below(2, lines: 10)), "\(taller)")
    }

    @Test("A row kept at its own height is drawn as it was first drawn, and scrolled to its end", arguments: [false, true])
    func keptRowIsDrawnWhole(column: Bool) {
        let app = app(Lines([Line(id: 0, text: "head"), Line(id: 1, text: Self.long), Line(id: 2, text: "tail")]), column: column)
        let first = app.screen.text
        app.advance(by: .milliseconds(50))
        app.advance(by: .milliseconds(50))
        #expect(app.screen.text == first)
        var seen = shown(app)
        for _ in 0..<45 {
            app.scroll(.down)
            seen.formUnion(shown(app))
        }
        #expect(seen == Set(0..<30), "missing \(Set(0..<30).subtracting(seen).sorted())\n\(app.screen)")
        #expect(app.screen.contains("tail"), "\(app.screen)")
    }

    @Test("A kept row that grows past the list, or shrinks to fit it, is drawn at its new height", arguments: [false, true])
    func keptRowChanges(column: Bool) {
        let lines = Lines([Line(id: 0, text: "head"), Line(id: 1, text: "short"), Line(id: 2, text: "tail")])
        let app = app(lines, column: column)
        #expect(app.screen.contains("tail"), "\(app.screen)")
        app.advance(by: .milliseconds(50))

        lines.all[1].text = Self.long
        var seen = shown(app)
        #expect(!app.screen.contains("…"), "the row is not cut to the list: \(app.screen)")
        for _ in 0..<45 {
            app.scroll(.down)
            seen.formUnion(shown(app))
        }
        #expect(seen == Set(0..<30), "missing \(Set(0..<30).subtracting(seen).sorted())\n\(app.screen)")
        #expect(app.screen.contains("tail"), "\(app.screen)")

        lines.all[1].text = "short again"
        #expect(app.screen.contains("head") && app.screen.contains("short again") && app.screen.contains("tail"), "\(app.screen)")
        #expect(shown(app).isEmpty, "\(app.screen)")
        #expect(app.screen.lines.filter { $0.contains("tail") }.count == 1, "\(app.screen)")
    }
}
