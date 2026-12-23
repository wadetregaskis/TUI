//  🖥️ TUI — A Terminal UI framework for Swift
//  ScrollAnchoringDemoTests.swift
//
//  The scroll-anchor demo's row picker, among rows that come and go.
//
//  Created by Wade Tregaskis
//  License: MIT

// Only where the package can depend on the app (see Package.swift).
#if canImport(Example)

import Testing

@testable import Example
import TUI
import TUITesting

@MainActor
@Suite("The scroll-anchor demo")
struct ScrollAnchoringDemoTests {
    private func demo() -> TestApp { TestApp(width: 140, height: 90) { ScrollAnchoringDemo() } }

    /// Whether the row picker says `row` is picked.
    private func picks(_ row: Int, in app: TestApp) -> Bool {
        app.screen.contains("page.scrollView.anchorPick: \(row) ")
    }

    /// Steps the row picker to `row` with `key`, however many presses that is.
    private func pick(_ row: Int, with key: Key, in app: TestApp) throws {
        let label = try #require(app.screen.location(of: "page.scrollView.anchorPick"), "\(app.screen)")
        let line = app.screen.lines[label.y]
        let arrow = try #require(line.firstIndex(of: "◀"), "\(line)")
        app.click(at: CellPoint(x: line.distance(from: line.startIndex, to: arrow), y: label.y))
        for _ in 0..<40 where !picks(row, in: app) { app.press(key) }
        #expect(picks(row, in: app), "stepping to \(row): \(app.screen)")
    }

    /// The first section's read-out of its anchor.
    private func readOut(in app: TestApp) -> String? {
        app.screen.line(containing: "page.scrollView.anchorState")
    }

    /// The picker counted 1 to 40 whatever rows were left, and an edit about a
    /// row that is not there did nothing.
    @Test("The picker steps over rows that were removed, so the buttons go on working")
    func pickerSkipsRemovedRows() throws {
        let app = demo()
        try pick(3, with: .left, in: app)
        try app.click("page.scrollView.anchorRemoveBelow")
        try pick(2, with: .left, in: app)
        app.press(.right, times: 2)
        #expect(picks(9, in: app), "2, 3, and then 9, rows 4 to 8 being gone: \(app.screen)")
        try app.click("page.scrollView.anchorInsert")
        #expect(app.screen.contains("page.scrollView.anchorRowPlain 100"), "\(app.screen)")
    }

    @Test("A picked row that goes hands the pick to the row held")
    func pickedRowRemoved() throws {
        let app = demo()
        try pick(3, with: .left, in: app)
        try app.click("page.scrollView.anchorHold")
        try pick(5, with: .right, in: app)
        try app.click("page.scrollView.anchorRemoveBelow")
        #expect(picks(3, in: app), "row 5 is gone: \(app.screen)")
    }

    @Test("Reset lets go of the held row, and picks one that is there")
    func reset() throws {
        let app = demo()
        try app.click("page.scrollView.anchorHold")
        #expect(readOut(in: app)?.contains("page.scrollView.anchorState.row 20") == true, "sanity: \(app.screen)")
        try pick(18, with: .left, in: app)
        try app.click("page.scrollView.anchorReset")
        #expect(readOut(in: app)?.contains("page.scrollView.anchorState.none") == true, "\(app.screen)")
        #expect(picks(20, in: app), "\(app.screen)")
    }
}

#endif
