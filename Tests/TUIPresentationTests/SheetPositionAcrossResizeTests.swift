//  🖥️ TUI — A Terminal UI framework for Swift
//  SheetPositionAcrossResizeTests.swift
//
//  A sheet the person moved, and a terminal shrunk under it and grown again:
//  the sheet goes back where it was put. Every frame trimmed the stored offset
//  to the screen it was drawn on, so one frame at a small size (where a centred
//  sheet is the only place it fits) centred it for good (resize hunt,
//  2026-12-01). A step taken at the small size still moves what is shown at
//  once, and a drag hard past an edge still leaves no dead zone behind it.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUICore
import TUIPresentation
import TUITesting
import TUIView

@MainActor
@Suite("A moved sheet across a terminal resize")
struct SheetPositionAcrossResizeTests {
    private func app() -> TestApp {
        TestApp(width: 80, height: 24) {
            Text("PAGE").sheet(isPresented: .constant(true)) {
                Dialog(title: "Sheet") {
                    Button("First") {}
                    Button("Second") {}
                }
            }
        }
    }

    /// Tabs to the sheet's Move stop.
    private func tabToMove(_ app: TestApp) {
        for _ in 0..<6 where !(app.focusedID ?? "").hasPrefix("sheet-move") { app.press(.tab) }
        #expect(app.focusedID?.hasPrefix("sheet-move") == true, "\(app.focusedID ?? "nil")")
    }

    /// Where the sheet's title is drawn.
    private func title(_ app: TestApp) throws -> CellPoint {
        try #require(app.screen.location(of: "Sheet"), "\(app.screen)")
    }

    @Test("Shrunk to a size it only fits centred, and grown again, the sheet is back where it was moved to")
    func movedSheetComesBack() throws {
        let app = app()
        let centred = try title(app)
        tabToMove(app)
        app.press(.right, times: 6)
        app.press(.down, times: 3)
        let moved = try title(app)
        #expect(moved.x == centred.x + 6 && moved.y == centred.y + 3, "moved: \(moved), centred: \(centred)")

        app.resize(width: 20, height: 9)
        #expect(app.screen.contains("Sheet"), "the sheet is on the small screen: \(app.screen)")
        app.resize(width: 80, height: 24)
        #expect(try title(app) == moved, "\(app.screen)")
    }

    @Test("A step taken at a smaller size moves the sheet from where it is shown, at once")
    func stepAtTheSmallSizeMovesWhatIsShown() throws {
        let app = app()
        tabToMove(app)
        app.press(.right, times: 20)
        app.resize(width: 40, height: 24)
        let shown = try title(app)
        app.press(.left)
        #expect(try title(app).x == shown.x - 1, "a step back from the edge moves at once: \(app.screen)")
    }

    @Test("A drag hard past an edge leaves no dead zone: the next grab moves the sheet at once")
    func dragPastTheEdgeLeavesNoDeadZone() throws {
        let app = app()
        let start = try title(app)
        // Grab the title row and drag it to the screen's last column, past where it fits.
        app.drag(from: start, to: CellPoint(x: 79, y: start.y))
        let atEdge = try title(app)
        #expect(atEdge.x > start.x, "\(app.screen)")
        app.drag(from: atEdge, to: CellPoint(x: atEdge.x - 1, y: atEdge.y))
        #expect(try title(app).x == atEdge.x - 1, "\(app.screen)")
    }
}
