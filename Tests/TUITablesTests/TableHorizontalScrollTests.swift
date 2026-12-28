//  🖥️ TUI — A Terminal UI framework for Swift
//  TableHorizontalScrollTests.swift
//
//  A table whose columns' minimum widths do not fit scrolls sideways, a whole
//  column at a time, as SwiftUI's on macOS scrolls once its columns overflow
//  it (decisions TABLE-HSCROLL): the header scrolls with its columns, a
//  horizontal scrollbar marks where the window is, and the keys and the wheel
//  move it. A table whose columns fit draws as it always did.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Observation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUILists
@testable import TUITables
import TUITesting
@testable import TUITestSupport

private struct Reading: Identifiable, Equatable {
    let id: Int
    var alpha: String { "a\(id)" }
    var bravo: String { "b\(id)" }
    var charlie: String { "c\(id)" }
    var delta: String { "d\(id)" }
    var echo: String { "e\(id)" }
    var foxtrot: String { "f\(id)" }
}

private struct SixColumns: View {
    let rows = (1...3).map(Reading.init)
    @State private var order = [KeyPathComparator(\Reading.alpha)]

    var body: some View {
        Table(rows, sortOrder: $order) {
            TableColumn("Alpha", value: \.alpha)
            TableColumn("Bravo", value: \.bravo)
            TableColumn("Charlie", value: \.charlie)
            TableColumn("Delta", value: \.delta)
            TableColumn("Echo", value: \.echo)
            TableColumn("Foxtrot", value: \.foxtrot)
        }
        .focusID("table")
    }
}

private struct WideFirstColumn: View {
    let rows = (1...3).map(Reading.init)

    var body: some View {
        Table(rows) {
            TableColumn("Alpha", value: \.alpha).width(min: 40)
            TableColumn("Bravo", value: \.bravo)
        }
    }
}

/// The six columns under a button that holds the focus, so the table rests
/// unfocused and its indicators, under `.overContent`, are
/// drawn over its rows for the pointer alone.
private struct UnderAButton: View {
    var body: some View {
        VStack(spacing: 0) {
            Button("top") {}
            SixColumns()
        }
    }
}

/// What the customizable table records.
@Observable
@MainActor
private final class Customized {
    var customization = TableColumnCustomization<Reading>()

    /// The columns' identifiers in the order the customization puts them.
    var order: [String] { customization.currentOrder(declared: Self.declared) }

    static let declared = ["alpha", "bravo", "charlie", "delta", "echo", "foxtrot"]
}

/// The six columns, each movable, bound to a customization.
private struct CustomizedColumns: View {
    let model: Customized
    let rows = (1...3).map(Reading.init)

    var body: some View {
        Table(rows, columnCustomization: Bindable(model).customization) {
            TableColumn("Alpha", value: \.alpha).customizationID("alpha")
            TableColumn("Bravo", value: \.bravo).customizationID("bravo")
            TableColumn("Charlie", value: \.charlie).customizationID("charlie")
            TableColumn("Delta", value: \.delta).customizationID("delta")
            TableColumn("Echo", value: \.echo).customizationID("echo")
            TableColumn("Foxtrot", value: \.foxtrot).customizationID("foxtrot")
        }
    }
}

/// A row whose first column's text the app changes while the table is up.
@Observable
@MainActor
private final class Feed {
    var name = "eighteen cells wide"
}

private struct LiveFirstColumn: View {
    let feed: Feed

    var body: some View {
        Table([Reading(id: 1)]) {
            TableColumn("Name") { (_: Reading) in Text(verbatim: feed.name) }.width(.fit)
            TableColumn("Bravo", value: \.bravo).width(8)
            TableColumn("Charlie", value: \.charlie).width(8)
            TableColumn("Delta", value: \.delta).width(8)
            TableColumn("Echo", value: \.echo).width(8)
        }
    }
}

@MainActor
private final class Harness {
    let app: TestApp
    private var now: Int64 = 0

    init<Page: View>(_ page: Page, width: Int, height: Int = 10) {
        // Regular size classes in any terminal, so the table keeps its columns and header.
        app = TestApp(width: width, height: height) { page.inRegularSizeClasses() }
        frame()
        frame()
    }

    func frame() {
        now += 16_666_667
        app.frame(atNanos: now)
    }

    func key(_ event: KeyEvent) {
        app.send(event)
        frame()
    }

    func send(_ event: MouseEvent) {
        app.send(event)
        frame()
    }

    var lines: [String] { app.screen.lines }

    /// The cell `text` starts at on line `y`.
    func column(of text: String, on y: Int) -> Int? {
        lines[y].range(of: text).map { lines[y].distance(from: lines[y].startIndex, to: $0.lowerBound) }
    }

    /// A left-button drag along line `y` from `from` to `to`, a cell at a
    /// time, then `extra` more reports between `to` and the cell before it —
    /// a pointer wiggled there, as a terminal reports nothing for one held
    /// still — then the release at `to`.
    func drag(y: Int, from: Int, to: Int, extra: Int = 0) {
        send(MouseEvent(button: .left, phase: .pressed, x: from, y: y))
        var x = from
        while x != to {
            x += to > from ? 1 : -1
            send(MouseEvent(button: .left, phase: .dragged, x: x, y: y))
        }
        let before = to + (to > from ? -1 : 1)
        for report in 0..<extra {
            send(MouseEvent(button: .left, phase: .dragged, x: report.isMultiple(of: 2) ? before : to, y: y))
        }
        send(MouseEvent(button: .left, phase: .released, x: to, y: y))
    }

    var screen: String { lines.joined(separator: "\n") }

    /// The header line: the one with the first title it shows.
    func header(showing title: String) -> String? { lines.first { $0.contains(title) } }

    /// The line the horizontal scrollbar is drawn on: the one above the bottom
    /// border, which holds no row.
    var barLine: String? {
        guard let bottom = lines.lastIndex(where: { $0.contains("└") || $0.contains("╰") }), bottom > 0 else {
            return nil
        }
        return lines[bottom - 1]
    }
}

// MARK: - The arithmetic

@Suite("A table's sideways window, as arithmetic")
struct TableHorizontalWindowArithmeticTests {
    @Test("The stops run to the first column from which the rest fit")
    func stops() {
        // Widths 5, 5, 7, 5 spaced by 1: starts 0, 6, 12, 20; total 25.
        let (stops, extent) = TableHorizontalWindow.stops(of: [5, 5, 7, 5], spacing: 1, viewport: 13)
        // From 12 the rest are 13 wide: the window fits them, and goes no further.
        #expect(stops == [0, 6, 12] as [Int])
        #expect(extent == 25)
        // A last window that leaves blank space past the last column: the extent
        // counts it, so the thumb can reach the end.
        let wide = TableHorizontalWindow.stops(of: [10, 10, 10], spacing: 1, viewport: 15)
        #expect(wide.stops == [0, 11, 22] as [Int])
        #expect(wide.extent == 37)
    }

    @Test("A step lands on the next column whichever way it went, a page on the column it fell in")
    func snapping() {
        let stops = [0, 6, 12, 20]
        // An arrow's one cell, either way.
        #expect(TableHorizontalWindow.snappedStart(requested: 7, drawn: 6, dragging: false, stops: stops) == 2)
        #expect(TableHorizontalWindow.snappedStart(requested: 5, drawn: 6, dragging: false, stops: stops) == 0)
        // A page from 0 by 13 falls in the column starting at 12.
        #expect(TableHorizontalWindow.snappedStart(requested: 13, drawn: 0, dragging: false, stops: stops) == 2)
        // A thumb drag lands on the nearest.
        #expect(TableHorizontalWindow.snappedStart(requested: 10, drawn: 0, dragging: true, stops: stops) == 2)
        #expect(TableHorizontalWindow.snappedStart(requested: 8, drawn: 0, dragging: true, stops: stops) == 1)
        // Past the end, the last stop; unmoved, where it was.
        #expect(TableHorizontalWindow.snappedStart(requested: 99, drawn: 12, dragging: false, stops: stops) == 3)
        #expect(TableHorizontalWindow.snappedStart(requested: 12, drawn: 12, dragging: false, stops: stops) == 2)
    }

    @Test("Revealing a column starts the window no further along than it must")
    func revealing() {
        let widths = [5, 5, 7, 5, 4]
        let (stops, _) = TableHorizontalWindow.stops(of: widths, spacing: 1, viewport: 13)
        // Column 3 spans 20..<25: from 12 (index 2) it ends 13 cells on.
        #expect(
            TableHorizontalWindow.revealing(column: 3, from: 0, widths: widths, spacing: 1, viewport: 13, stops: stops)
                == 2)
        // A column left of the window starts it.
        #expect(
            TableHorizontalWindow.revealing(column: 1, from: 2, widths: widths, spacing: 1, viewport: 13, stops: stops)
                == 1)
    }

    @Test("The window shows whole columns, and the one it runs out in cut short")
    func shownWidths() {
        #expect(TableHorizontalWindow.shownWidths(from: 0, of: [5, 5, 7], spacing: 1, viewport: 13) == [5, 5, 1])
        #expect(TableHorizontalWindow.shownWidths(from: 1, of: [5, 5, 7], spacing: 1, viewport: 13) == [5, 7])
        // A column wider than the window is the window.
        #expect(TableHorizontalWindow.shownWidths(from: 0, of: [40, 5], spacing: 1, viewport: 13) == [13])
        // No cell left for the next: it is not drawn, and the last shown takes
        // what is left, so the window is always filled.
        #expect(TableHorizontalWindow.shownWidths(from: 0, of: [6, 6, 6], spacing: 1, viewport: 13) == [6, 6])
        #expect(TableHorizontalWindow.shownWidths(from: 0, of: [6, 5, 6], spacing: 1, viewport: 13) == [6, 6])
        #expect(TableHorizontalWindow.shownWidths(from: 1, of: [9, 4, 4], spacing: 1, viewport: 13) == [4, 8] as [Int])
    }
}

// MARK: - The table

@MainActor
@Suite("A table whose columns do not fit scrolls sideways")
struct TableHorizontalScrollTests {
    @Test("Six columns in a narrow table show whole titles and a scrollbar, not a row of ellipses")
    func narrowTableShowsWholeColumns() throws {
        let harness = Harness(SixColumns(), width: 20)
        let header = try #require(harness.header(showing: "Alpha"), "\(harness.screen)")
        #expect(header.contains("Bravo"), "the columns that fit are drawn whole: \(harness.screen)")
        #expect(!header.contains("Foxtrot"), "\(harness.screen)")
        let bar = try #require(harness.barLine, "\(harness.screen)")
        #expect(bar.contains("◀") && bar.contains("▶"), "a horizontal scrollbar: \(harness.screen)")
    }

    @Test("Right and Left move the window a column at a time, the header with it")
    func arrowsScroll() throws {
        let harness = Harness(SixColumns(), width: 20)
        try #require(harness.header(showing: "Alpha") != nil, "\(harness.screen)")
        harness.key(KeyEvent(key: .tab))
        harness.key(KeyEvent(key: .right))
        let moved = try #require(harness.header(showing: "Bravo"), "\(harness.screen)")
        #expect(!moved.contains("Alpha"), "\(harness.screen)")
        #expect(harness.lines.contains { $0.contains("b1") && !$0.contains("a1") }, "the rows go with it: \(harness.screen)")
        for _ in 0..<10 { harness.key(KeyEvent(key: .right)) }
        #expect(harness.header(showing: "Foxtrot") != nil, "the last column can be reached: \(harness.screen)")
        for _ in 0..<10 { harness.key(KeyEvent(key: .left)) }
        #expect(harness.header(showing: "Alpha") != nil, "and the first again: \(harness.screen)")
    }

    @Test("Shift with Right or Left keeps the focus in the table at its last column and its first", arguments: [Key.right, .left])
    func shiftedArrowsStayAtTheEdge(key: Key) {
        var pressed = 0
        let button = Button("beside") { pressed += 1 }
        let harness = Harness(
            HStack(spacing: 0) {
                if key == .left { button }
                SixColumns()
                if key == .right { button }
            }, width: 34)
        for _ in 0..<2 where harness.app.focusedID != "table" { harness.key(KeyEvent(key: .tab)) }
        #expect(harness.app.focusedID == "table")
        for _ in 0..<10 { harness.key(KeyEvent(key: key, shift: true)) }
        #expect(harness.header(showing: key == .right ? "Foxtrot" : "Alpha") != nil, "\(harness.screen)")
        harness.key(KeyEvent(key: .enter))
        #expect(pressed == 0, "the button beside it has the focus: \(harness.screen)")
    }

    @Test("The sideways wheel, and Shift with the vertical wheel, scroll the columns")
    func wheelScrolls() throws {
        let harness = Harness(SixColumns(), width: 20)
        let y = try #require(harness.lines.firstIndex { $0.contains("a1") }, "\(harness.screen)")
        harness.send(MouseEvent(button: .scrollRight, phase: .pressed, x: 5, y: y))
        #expect(harness.header(showing: "Alpha") == nil, "\(harness.screen)")
        #expect(harness.header(showing: "Bravo") != nil, "\(harness.screen)")
        harness.send(MouseEvent(button: .scrollUp, phase: .pressed, x: 5, y: y, shift: true))
        #expect(harness.header(showing: "Alpha") != nil, "Shift turns the wheel sideways: \(harness.screen)")
    }

    @Test("A column picked from the keyboard is scrolled into sight")
    func pickedColumnIsRevealed() throws {
        let harness = Harness(SixColumns(), width: 20)
        harness.key(KeyEvent(key: .tab))
        harness.key(KeyEvent(key: .character("k"), ctrl: true))
        for _ in 0..<5 { harness.key(KeyEvent(key: .right)) }
        #expect(harness.header(showing: "Foxtrot") != nil, "\(harness.screen)")
    }

    @Test("Sorting by a column from the keyboard scrolls its header into sight")
    func sortedColumnIsRevealed() throws {
        let harness = Harness(SixColumns(), width: 20)
        harness.key(KeyEvent(key: .tab))
        // Ctrl-S sorts by the next sortable column, from Alpha on round.
        for _ in 0..<4 { harness.key(KeyEvent(key: .character("s"), ctrl: true)) }
        #expect(harness.header(showing: "Echo") != nil, "\(harness.screen)")
    }

    /// The titles on the header line, in the order they are drawn.
    private func titles(_ harness: Harness) -> [String] {
        let all = ["Name", "Bravo", "Charlie", "Delta", "Echo"]
        let line = harness.lines.first { line in all.contains { line.contains($0) } } ?? ""
        return all.compactMap { title in line.range(of: title).map { (title, $0.lowerBound) } }
            .sorted { $0.1 < $1.1 }
            .map(\.0)
    }

    @Test(
        "A column left of the window growing or shrinking leaves the window on the column it starts at",
        arguments: ["eighteen cells wide!", "eighteen cells wid", "short"])
    func windowKeepsItsColumn(changed: String) throws {
        let feed = Feed()
        let harness = Harness(LiveFirstColumn(feed: feed), width: 30)
        try #require(titles(harness).first == "Name", "\(harness.screen)")
        harness.key(KeyEvent(key: .tab))
        harness.key(KeyEvent(key: .right))
        try #require(titles(harness).first == "Bravo", "\(harness.screen)")
        feed.name = changed
        harness.frame()
        harness.frame()
        #expect(titles(harness).first == "Bravo", "\(harness.screen)")
        // And a step from there is one column, either way.
        harness.key(KeyEvent(key: .right))
        #expect(titles(harness).first == "Charlie", "\(harness.screen)")
        harness.key(KeyEvent(key: .left))
        harness.key(KeyEvent(key: .left))
        #expect(titles(harness).first == "Name", "\(harness.screen)")
    }

    @Test("A step taken in the batch a column grew in still counts as one column", arguments: [true, false])
    func stepWithTheChange(grows: Bool) throws {
        let feed = Feed()
        let harness = Harness(LiveFirstColumn(feed: feed), width: 30)
        harness.key(KeyEvent(key: .tab))
        harness.key(KeyEvent(key: .right))
        try #require(titles(harness).first == "Bravo", "\(harness.screen)")
        feed.name = grows ? "eighteen cells wide!!!" : "eighteen"
        harness.key(KeyEvent(key: .right))
        harness.frame()
        #expect(titles(harness).first == "Charlie", "\(harness.screen)")
    }

    @Test("A column wider than the table is drawn alone, and the next is a step away")
    func wideColumnLeavesTheOthersReachable() throws {
        let harness = Harness(WideFirstColumn(), width: 20)
        #expect(harness.header(showing: "Alpha") != nil, "\(harness.screen)")
        #expect(harness.barLine != nil, "\(harness.screen)")
        harness.key(KeyEvent(key: .tab))
        harness.key(KeyEvent(key: .right))
        #expect(harness.header(showing: "Bravo") != nil, "\(harness.screen)")
    }

    @Test("Columns that fit draw no scrollbar and take no arrow key")
    func fittingColumnsAreUnchanged() throws {
        let harness = Harness(SixColumns(), width: 70)
        let header = try #require(harness.header(showing: "Alpha"), "\(harness.screen)")
        #expect(header.contains("Foxtrot"), "\(harness.screen)")
        let rows = harness.lines.filter { $0.contains("a1") || $0.contains("a2") || $0.contains("a3") }
        #expect(rows.count == 3)
        #expect(!(harness.barLine?.contains("◀") ?? false), "\(harness.screen)")
        harness.key(KeyEvent(key: .tab))
        harness.key(KeyEvent(key: .right))
        #expect(harness.header(showing: "Alpha")?.contains("Foxtrot") == true, "\(harness.screen)")
    }

    @Test("A click on the scrollbar's track pages the columns")
    func trackClickPages() throws {
        let harness = Harness(SixColumns(), width: 20)
        let barY = try #require(harness.lines.firstIndex { $0 == harness.barLine }, "\(harness.screen)")
        // The far end of the track, inside the border.
        let x = 20 - 3
        harness.send(MouseEvent(button: .left, phase: .pressed, x: x, y: barY))
        harness.send(MouseEvent(button: .left, phase: .released, x: x, y: barY))
        #expect(harness.header(showing: "Alpha") == nil, "\(harness.screen)")
    }

    /// Under `.scrollDisabled(true)` nothing a person does scrolls the columns: the bar's arrow and track, the wheel
    /// with Shift or sideways, and the arrow keys. The bar is still drawn, and does not light under the pointer.
    @Test("scrollDisabled holds the columns against the bar, the wheel and the keys", arguments: [false, true])
    func scrollDisabledHoldsTheColumns(disabled: Bool) throws {
        func moved(by input: (Harness, _ barY: Int) -> Void) throws -> Bool {
            let harness = Harness(SixColumns().scrollDisabled(disabled), width: 20)
            try #require(harness.header(showing: "Alpha") != nil, "\(harness.screen)")
            let bar = try #require(harness.barLine, "\(harness.screen)")
            #expect(bar.contains("◀") && bar.contains("▶"), "the bar is drawn either way: \(harness.screen)")
            input(harness, try #require(harness.lines.firstIndex { $0 == bar }))
            return harness.header(showing: "Alpha") == nil
        }
        func click(at x: Int) -> (Harness, Int) -> Void {
            { harness, y in
                harness.send(MouseEvent(button: .left, phase: .pressed, x: x, y: y))
                harness.send(MouseEvent(button: .left, phase: .released, x: x, y: y))
            }
        }
        #expect(try moved(by: click(at: 17)) == !disabled, "the bar's right arrow")
        #expect(try moved(by: click(at: 15)) == !disabled, "the bar's track")
        #expect(
            try moved { harness, y in harness.send(MouseEvent(button: .scrollRight, phase: .scrolled, x: 5, y: y - 2)) }
                == !disabled, "a sideways wheel")
        #expect(
            try moved { harness, y in
                harness.send(MouseEvent(button: .scrollDown, phase: .scrolled, x: 5, y: y - 2, shift: true))
            } == !disabled, "the wheel with Shift")
        for shift in [false, true] {
            #expect(
                try moved { harness, _ in
                    harness.key(KeyEvent(key: .tab))
                    harness.key(KeyEvent(key: .right, shift: shift))
                } == !disabled, "Right, with Shift: \(shift)")
        }

        let harness = Harness(SixColumns().scrollDisabled(disabled), width: 20)
        let y = try #require(harness.lines.firstIndex { $0 == harness.barLine }, "\(harness.screen)")
        let x = try #require(harness.column(of: "▶", on: y))
        harness.send(MouseEvent(button: .none, phase: .moved, x: 5, y: y - 2))
        let resting = harness.app.screen.styledLines[y]
        harness.send(MouseEvent(button: .none, phase: .moved, x: x, y: y))
        #expect((harness.app.screen.styledLines[y] != resting) == !disabled, "the arrow under the pointer")
    }

    /// Folded to ASCII, a partial block is a `#` in the groove's colour on the thumb's. Where text is spelled in
    /// ASCII every cell of a thumb is a whole one, in a table's bars as in a scroll view's and a list's.
    @Test("Where text is spelled in ASCII, a table's bars draw no partial blocks", arguments: [false, true])
    func barsInASCIIAreWholeCells(spelledInASCII: Bool) {
        let partial = Set<Character>("▁▂▃▄▅▆▇▏▎▍▌▋▊▉")
        func holdsPartialBlocks(_ table: some View, width: Int) -> Bool {
            let context = makeRenderContext(width: width, height: 12) { environment, _ in
                environment.scrollIndicatorPlacement = .besideContent
                if spelledInASCII { environment.textSpelling = .ascii(.standard) }
            }
            _ = renderToBuffer(table.inRegularSizeClasses(), context: context)
            let lines = renderToBuffer(table.inRegularSizeClasses(), context: context).lines.map(\.stripped)
            #expect(lines.contains { $0.contains("▲") || $0.contains("◀") }, "a bar: \(lines)")
            return lines.contains { !partial.isDisjoint(with: $0) }
        }
        #expect(holdsPartialBlocks(SixColumns(), width: 20) == !spelledInASCII, "the bar below")
        let rows = (1...23).map(Reading.init)
        #expect(
            holdsPartialBlocks(Table(rows) { TableColumn("Alpha", value: \.alpha) }, width: 20) == !spelledInASCII,
            "a single-line table's bar beside its rows")
    }

    @Test("Under .overContent, the horizontal scrollbar is drawn over the rows for the pointer, and works there")
    func overlaidBarForThePointer() throws {
        let harness = Harness(UnderAButton().scrollIndicatorPlacement(.overContent), width: 20)
        try #require(harness.header(showing: "Alpha") != nil, "\(harness.screen)")
        #expect(!harness.screen.contains("◀"), "no bar with the pointer elsewhere: \(harness.screen)")
        let y = try #require(harness.lines.firstIndex { $0.contains("a1") }, "\(harness.screen)")
        harness.send(MouseEvent(button: .none, phase: .moved, x: 5, y: y))
        let bar = try #require(harness.barLine, "\(harness.screen)")
        #expect(bar.contains("◀") && bar.contains("▶"), "a bar over the rows' last line: \(harness.screen)")
        #expect(harness.lines.contains { $0.contains("a3") }, "the rows keep their lines: \(harness.screen)")
        let barY = try #require(harness.lines.firstIndex { $0 == bar }, "\(harness.screen)")
        harness.send(MouseEvent(button: .left, phase: .pressed, x: 20 - 3, y: barY))
        harness.send(MouseEvent(button: .left, phase: .released, x: 20 - 3, y: barY))
        #expect(harness.header(showing: "Alpha") == nil, "its track pages the columns: \(harness.screen)")
    }

    @Test("A title dragged in a table scrolled sideways takes the place of the column it is dragged onto")
    func dragAfterScrolling() throws {
        let model = Customized()
        let harness = Harness(CustomizedColumns(model: model), width: 20)
        harness.key(KeyEvent(key: .tab))
        harness.key(KeyEvent(key: .right))
        harness.key(KeyEvent(key: .right))
        let y = try #require(harness.lines.firstIndex { $0.contains("Charlie") }, "\(harness.screen)")
        let charlie = try #require(harness.column(of: "Charlie", on: y), "\(harness.screen)")
        let delta = try #require(harness.column(of: "Delta", on: y), "\(harness.screen)")
        harness.drag(y: y, from: charlie + 1, to: delta + 2)
        #expect(
            model.order == ["alpha", "bravo", "delta", "charlie", "echo", "foxtrot"] as [String],
            "\(model.order)\n\(harness.screen)")
    }

    @Test("A title dragged past the table's edge scrolls the columns, and goes on past the ones that come")
    func dragPastTheEdgeScrolls() throws {
        let model = Customized()
        let harness = Harness(CustomizedColumns(model: model), width: 20)
        let y = try #require(harness.lines.firstIndex { $0.contains("Alpha") }, "\(harness.screen)")
        let alpha = try #require(harness.column(of: "Alpha", on: y), "\(harness.screen)")
        harness.drag(y: y, from: alpha + 1, to: 19, extra: 6)
        let moved = try #require(model.order.firstIndex(of: "alpha"), "\(model.order)")
        #expect(moved >= 3, "Alpha went past the columns scrolled into sight: \(model.order)\n\(harness.screen)")
        // At the edge, where the window runs out: in sight, cut short or not.
        #expect(harness.lines[y].contains("Al"), "and is still in sight: \(harness.screen)")
        #expect(!harness.lines[y].contains("Bravo"), "the columns scrolled: \(harness.screen)")
        // And back the other way, to the first place.
        let back = try #require(harness.column(of: "Al", on: y), "\(harness.screen)")
        harness.drag(y: y, from: back + 1, to: 0, extra: 8)
        #expect(model.order.first == "alpha", "\(model.order)\n\(harness.screen)")
    }

    @Test("The column menu of a table scrolled sideways marks every shown column, and hides one off screen")
    func columnMenuCountsEveryShownColumn() throws {
        let model = Customized()
        let harness = Harness(CustomizedColumns(model: model), width: 20, height: 16)
        let y = try #require(harness.lines.firstIndex { $0.contains("Alpha") }, "\(harness.screen)")
        #expect(harness.header(showing: "Foxtrot") == nil, "Foxtrot starts off screen: \(harness.screen)")
        let alpha = try #require(harness.column(of: "Alpha", on: y), "\(harness.screen)")
        harness.send(MouseEvent(button: .right, phase: .pressed, x: alpha + 1, y: y))
        harness.send(MouseEvent(button: .right, phase: .released, x: alpha + 1, y: y))
        // The menu's Foxtrot entry: the one line that shows it. Shown, so
        // choosing it hides it; taken for hidden, it was "shown" again.
        let entry = try #require(harness.lines.firstIndex { $0.contains("Foxtrot") }, "\(harness.screen)")
        let x = try #require(harness.column(of: "Foxtrot", on: entry))
        harness.send(MouseEvent(button: .left, phase: .pressed, x: x + 1, y: entry))
        harness.send(MouseEvent(button: .left, phase: .released, x: x + 1, y: entry))
        #expect(model.customization[visibility: "foxtrot"] == .hidden, "\(harness.screen)")
    }

    @Test("A table that scrolls sideways measures as it draws")
    func measureMatchesRender() {
        for (width, height) in [(12, 6), (20, 8), (20, 4), (20, 5), (30, 12)] {
            let table = SixColumns()
            // Beside the rows, as `TableAnalyticMeasureTests` places them: over
            // them, the render takes the focus and the measure after it is of a
            // focused table, whose indicators move beside the rows.
            let context = makeRenderContext(width: width, height: height) { env, _ in
                env.scrollIndicatorPlacement = .besideContent
            }
            var renderContext = context
            renderContext.hasExplicitWidth = false
            let buffer = renderToBuffer(table, context: renderContext)
            let measured = measureChild(
                table, proposal: ProposedViewSize(width: width, height: height), context: context)
            #expect(
                measured.width == buffer.width && measured.height == buffer.height,
                "\(width)x\(height): measured \(measured.width)x\(measured.height), drawn \(buffer.width)x\(buffer.height)")
        }
    }
}
