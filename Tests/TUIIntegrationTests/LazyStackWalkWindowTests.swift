//  🖥️ TUI — A Terminal UI framework for Swift
//  LazyStackWalkWindowTests.swift
//
//  A walk for the focus ring past a long run of a lazy stack's rows keeps
//  none of the rows it passes, but the rows around where it stops are kept
//  in the render cache (`StackWalkWindow.swift`): two screens of the rows it
//  passed and one past the stop. So the frame Tab lands on and a scroll of a
//  screen either way after it draw none of them again.
//
//  The rows are a range. Rows with no data signature are walked again on the
//  frame after each key, and the rows on screen are drawn again on the
//  frames after that walk whatever the cache holds, so these tests would say
//  nothing of the window there.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
import TUITesting

/// The rows drawn, by index, in order, except for a walk's look at one. Not
/// observed, so writing it asks for no frame.
@MainActor
private final class DrawLog {
    var rows: [Int] = []
}

/// A row with nothing to focus, which notes each time it is drawn other than
/// for a walk's look (a throwaway draw) or a measure.
///
/// It reads nothing of the environment: a row that did would be drawn again
/// whenever what it read moved, as the focus manager does on every move.
private struct LoggedRow: View, Renderable {
    let index: Int
    let log: DrawLog

    var body: Never { fatalError("LoggedRow renders via Renderable") }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        if !context.isMeasuring, context.stateStorage?.isDrawingThrowaway != true { log.rows.append(index) }
        return TUIView.renderToBuffer(Text(verbatim: "t\(index)"), context: context)
    }
}

/// A button at each row in `buttons`, a ``LoggedRow`` at every other.
private struct WindowRow: View {
    let index: Int
    let buttons: Set<Int>
    let log: DrawLog

    var body: some View {
        // As wide as the stack, whatever is on screen: a stack sized to the
        // rows it shows would hand them a new width whenever a wider one came
        // into view, and every row would be drawn again for that.
        Group {
            if buttons.contains(index) {
                Button { } label: { Text(verbatim: "b\(index)") }.focusID("b\(index)")
            } else {
                LoggedRow(index: index, log: log)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A "top" button above a scroll view ten lines tall of a `LazyVStack`.
private struct WindowPage<Rows: View>: View {
    let rows: Rows

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { } label: { Text(verbatim: "top") }.focusID("top")
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) { rows }
            }
            .frame(height: 10)
        }
    }
}

@MainActor
@Suite("Lazy stack walk window")
struct LazyStackWalkWindowTests {
    /// `count` rows, a button at each of `buttons`, over a range.
    private static func app(count: Int, buttons: Set<Int>, log: DrawLog) -> TestApp {
        let app = TestApp(width: 40, height: 14) {
            WindowPage(rows: ForEach(0..<count, id: \.self) { WindowRow(index: $0, buttons: buttons, log: log) })
        }
        app.advance(by: .milliseconds(30))
        return app
    }

    /// The rows `body`'s frames drew, other than for a walk's look.
    private static func drawn(_ app: TestApp, _ log: DrawLog, during body: () -> Void) -> [Int] {
        _ = app.screen
        let start = log.rows.count
        body()
        _ = app.screen
        return Array(log.rows[start...])
    }

    /// Three lines a tick, over the stack.
    private static func wheel(_ app: TestApp, _ direction: TestApp.ScrollDirection, lines: Int) {
        app.scroll(direction, by: lines / 3, at: CellPoint(x: 4, y: 5))
    }

    /// The app, with the focus on its first button, row 0, and a frame drawn
    /// after: inside the scroll view, whose scroll bar shows while it holds
    /// the focus and takes a column from the rows.
    private static func focusedApp(buttons: Set<Int>, log: DrawLog) -> TestApp {
        let app = Self.app(count: 2_001, buttons: buttons, log: log)
        _ = app.press(.tab)
        app.advance(by: .milliseconds(30))
        return app
    }

    /// `rows` less the focused row's neighbours (`focused` ± 1), which the
    /// stack draws every frame they are off screen, for the focus ring, at
    /// the screen's height rather than a row's.
    private static func drawn(_ rows: [Int], besides focused: Int) -> [Int] {
        rows.filter { abs($0 - focused) != 1 }
    }

    @Test("The rows on screen where Tab lands past a long run are served, not drawn again")
    func tabLandsOnKeptRows() {
        let log = DrawLog()
        let app = Self.focusedApp(buttons: [0, 2_000], log: log)
        #expect(app.focusedID == "b0", "\(app.focusedID ?? "nil")")
        // The walk on from row 0 stopped at row 2,000: the 20 rows before it
        // are kept, and those on screen when Tab lands there are among them.
        let tab = Self.drawn(app, log) { _ = app.press(.tab) }
        #expect(app.focusedID == "b2000", "\(app.focusedID ?? "nil")")
        #expect(app.screen.contains("t1995"))
        let kept = Self.drawn(tab, besides: 2_000).filter { $0 >= 1_980 }
        #expect(kept.isEmpty, "\(kept) drawn")
    }

    @Test("A screen of scroll either way from where Tab landed draws no row again")
    func scrollAfterTabIsServed() {
        let log = DrawLog()
        let app = Self.focusedApp(buttons: [0, 2_000], log: log)
        _ = app.press(.tab)
        app.advance(by: .milliseconds(30))
        #expect(app.focusedID == "b2000", "\(app.focusedID ?? "nil")")
        let away = Self.drawn(Self.drawn(app, log) { Self.wheel(app, .up, lines: 9) }, besides: 2_000)
        #expect(app.screen.contains("t1985"))
        let back = Self.drawn(Self.drawn(app, log) { Self.wheel(app, .down, lines: 9) }, besides: 2_000)
        #expect(away.isEmpty && back.isEmpty, "\(away) drawn away, \(back) back")
        // Past the window the walk kept none of the rows it passed: they are
        // drawn when they come into view.
        let past = Self.drawn(Self.drawn(app, log) { Self.wheel(app, .up, lines: 36) }, besides: 2_000)
        #expect(!past.isEmpty && past.allSatisfy { $0 < 1_980 }, "\(past) drawn")
    }

    @Test("The walk keeps the rows of its window and no others")
    func windowIsAllTheWalkKeeps() {
        let log = DrawLog()
        let app = Self.app(count: 2_001, buttons: [0, 2_000], log: log)
        let before = app.headless.cacheEntryCounts.first { $0.name == "render.entries" }?.count ?? -1
        // Tab to row 0 walks on to row 2,000 for the next press: 20 rows
        // before the stop are kept, of 1,999 passed, and the frames after
        // keep them.
        _ = app.press(.tab)
        app.advance(by: .milliseconds(30))
        let after = app.headless.cacheEntryCounts.first { $0.name == "render.entries" }?.count ?? -1
        #expect(app.focusedID == "b0", "\(app.focusedID ?? "nil")")
        #expect(before > 0 && after - before >= 20 && after - before < 60, "\(before) buffers cached, then \(after)")
    }

    @Test("A screen past a stop in the middle of the rows is kept too")
    func screenPastTheStopIsKept() {
        let log = DrawLog()
        let app = Self.focusedApp(buttons: [0, 1_000], log: log)
        // The walk on from row 0 stopped at row 1,000: the rows on screen
        // when Tab lands there are among the 20 before it, and those a screen
        // on among the 10 after it.
        let landed = Self.drawn(Self.drawn(app, log) { _ = app.press(.tab) }, besides: 1_000)
        #expect(app.focusedID == "b1000", "\(app.focusedID ?? "nil")")
        let beyond = Self.drawn(Self.drawn(app, log) { Self.wheel(app, .down, lines: 9) }, besides: 1_000)
        #expect(app.screen.contains("t1005"))
        let kept = (landed + beyond).filter { $0 >= 980 }
        #expect(kept.isEmpty, "\(landed) drawn where Tab landed, \(beyond) a screen on")
    }
}
