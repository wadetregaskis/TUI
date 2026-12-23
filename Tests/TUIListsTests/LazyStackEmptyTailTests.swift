//  🖥️ TUI — A Terminal UI framework for Swift
//  LazyStackEmptyTailTests.swift
//
//  Where a long lazy stack ends when its last rows draw nothing, as a
//  filtered list's do: at the last row with lines, with no gap below it.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
import TUITesting

@MainActor
@Suite("A lazy stack whose last rows draw nothing")
struct LazyStackEmptyTailTests {
    /// What is drawn below the stack, in the scroll view with it.
    enum Below: CaseIterable, Sendable {
        case nothing
        /// A line in the eager column round the stack.
        case line
        /// The footer of the section the rows are in.
        case footer
        /// More lines than the screen holds, so the stack's end scrolls off it.
        case tallLines
    }

    /// `rows` rows of one and two lines, the last `empty` of them drawing none.
    private func app(rows: Int, empty: Int, spacing: Int = 1, below: Below = .nothing, anchor: UnitPoint?) -> TestApp {
        let loop = ForEach(0..<rows, id: \.self) { row in
            if row < rows - empty { Text(row.isMultiple(of: 2) ? "r\(row)." : "r\(row)\nmore\(row).") }
        }
        return TestApp(width: 20, height: 8) {
            ScrollView {
                switch below {
                case .nothing:
                    LazyVStack(alignment: .leading, spacing: spacing) { loop }
                case .line, .tallLines:
                    VStack(alignment: .leading, spacing: 0) {
                        LazyVStack(alignment: .leading, spacing: spacing) { loop }
                        Text(below == .line ? "below" : (0..<12).map { "below\($0)" }.joined(separator: "\n"))
                    }
                case .footer:
                    LazyVStack(alignment: .leading, spacing: spacing) {
                        Section { loop } footer: { Text("footer") }
                    }
                }
            }
            .scrollIndicators(.hidden)
            .defaultScrollAnchor(anchor)
        }
    }

    private func settle(_ app: TestApp) {
        for _ in 0..<3 { app.advance(by: .milliseconds(17)) }
    }

    private func lastLine(_ app: TestApp) -> String {
        (app.screen.lines.last ?? "").trimmingCharacters(in: .whitespaces)
    }

    @Test("It opens at its end on the last row with lines", arguments: [200, 300], [1, 3, 40])
    func opensAtTheEnd(rows: Int, empty: Int) {
        let app = app(rows: rows, empty: empty, anchor: .bottom)
        settle(app)
        #expect(lastLine(app).hasSuffix("\(rows - empty - 1)."), "\(app.screen)")
    }

    @Test("It scrolls no further than the last row with lines", arguments: [200, 300], [1, 3, 40])
    func scrollsToTheEnd(rows: Int, empty: Int) {
        let app = app(rows: rows, empty: empty, anchor: nil)
        for _ in 0..<40 { app.scroll(.down, by: 20) }
        app.advance(by: .seconds(1))
        #expect(lastLine(app).hasSuffix("\(rows - empty - 1)."), "\(app.screen)")
    }

    /// The end of a stack, and the way up from it and back: the screen after
    /// each move. Back down in two bursts: the first may stop short, where the
    /// rows below are not all measured yet and their lines are an estimate.
    private func screensAtTheEnd(_ app: TestApp) -> [String] {
        settle(app)
        var screens = ["\(app.screen)"]
        let moves: [(TestApp.ScrollDirection, [Int])] = [
            (.up, [1]), (.up, [3]), (.down, [2]), (.up, [14]), (.down, [40, 40]),
        ]
        for (direction, bursts) in moves {
            for ticks in bursts {
                app.scroll(direction, by: ticks)
                settle(app)
            }
            screens.append("\(app.screen)")
        }
        return screens
    }

    @Test("Its end is the end of the same stack without those rows", arguments: Below.allCases, [-1, 0, 1, 3])
    func endsAsWithoutThem(below: Below, spacing: Int) {
        for empty in [1, 3, 40] {
            let drawn = screensAtTheEnd(app(rows: 340, empty: empty, spacing: spacing, below: below, anchor: .bottom))
            let without = screensAtTheEnd(
                app(rows: 340 - empty, empty: 0, spacing: spacing, below: below, anchor: .bottom))
            for (step, screens) in zip(drawn, without).enumerated() {
                #expect(screens.0 == screens.1, "\(empty) empty rows, step \(step)")
            }
        }
    }

    @Test("Rows none of which has lines take none", arguments: Below.allCases, [nil, UnitPoint.bottom])
    func nothingButEmptyRows(below: Below, anchor: UnitPoint?) {
        let drawn = screensAtTheEnd(app(rows: 300, empty: 300, below: below, anchor: anchor))
        let without = screensAtTheEnd(app(rows: 0, empty: 0, below: below, anchor: anchor))
        for (step, screens) in zip(drawn, without).enumerated() {
            #expect(screens.0 == screens.1, "step \(step)")
        }
    }

    @Test("A long run of rows with no lines at the end is scrolled past to nothing")
    func longEmptyTail() {
        let app = app(rows: 900, empty: 600, anchor: .bottom)
        settle(app)
        #expect(lastLine(app).hasSuffix("299."), "\(app.screen)")
        for _ in 0..<5 { app.scroll(.down, by: 20) }
        app.advance(by: .seconds(1))
        #expect(lastLine(app).hasSuffix("299."), "\(app.screen)")
    }

    @Test("A row held near the end sits as low as the last row with lines lets it", arguments: [0, 1, 3])
    func heldRowNearTheEnd(spacing: Int) {
        func screen(empty: Int) -> String {
            let anchor = Binding.constant(ScrollAnchor<Int>?.some(.row(298)))
            let app = TestApp(width: 20, height: 8) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: spacing) {
                        ForEach(0..<(300 + empty), id: \.self) { row in
                            if row < 300 { Text(row.isMultiple(of: 2) ? "r\(row)." : "r\(row)\nmore\(row).") }
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .anchorPosition(anchor)
            }
            settle(app)
            return "\(app.screen)"
        }
        #expect(screen(empty: 0).contains("more299."), "the premise")
        #expect(screen(empty: 3) == screen(empty: 0))
    }

    @Test("Rows with no lines after a long stack, in the column round it, leave no gap below it")
    func emptyRowsAfterTheStack() {
        func app(trailing: Int) -> TestApp {
            TestApp(width: 20, height: 8) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 1) {
                        LazyVStack(alignment: .leading, spacing: 1) {
                            ForEach(0..<300, id: \.self) { row in
                                Text(row.isMultiple(of: 2) ? "r\(row)." : "r\(row)\nmore\(row).")
                            }
                        }
                        ForEach(0..<trailing, id: \.self) { row in if row < 0 { Text("never") } }
                    }
                }
                .scrollIndicators(.hidden)
                .defaultScrollAnchor(.bottom)
            }
        }
        #expect(screensAtTheEnd(app(trailing: 3)) == screensAtTheEnd(app(trailing: 0)))
    }
}
