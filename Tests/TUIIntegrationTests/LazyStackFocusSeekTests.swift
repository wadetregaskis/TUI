//  🖥️ TUI — A Terminal UI framework for Swift
//  LazyStackFocusSeekTests.swift
//
//  A `@FocusState` write or a `.defaultFocus` naming a row an app's
//  `LazyVStack` has not built focuses the row and scrolls it into view, as
//  the same rows in an eager stack do. SwiftUI's lazy stack does not make the
//  row, and the focus stays where it was (measured): a deliberate deviation
//  the owner approved. The row whose `ForEach` data id is the value is found
//  by the keys alone and built alone; where it does not bind, every row is
//  searched, out from the window, a slice a frame while the frames go on
//  drawing, until it is found or every row has been looked at: in an app a
//  few milliseconds a frame, here (`HeadlessApp`) 256 rows. A move
//  of the focus ends the search, a newer write replaces it, one that found
//  nothing is not made again for the same value and rows, and the rows it
//  looks at keep no state. A default whose store has no control yet waits a
//  pass, so a default on a control outside the stack sends the stack
//  searching nowhere.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Observation
import Testing

@testable import TUIApp
@testable import TUIFoundation
import TUITesting

/// How many times a row's label was drawn, and which, in order. Not
/// observed, so writing it asks for no frame.
@MainActor
private final class RowLog {
    var labelsDrawn = 0
    var names: [String] = []
    var values: [Field?] = []
}

/// What the rows' `@FocusState` names: a row by a value that is not its data
/// id, or a field outside the stack.
private enum Field: Hashable {
    case row(Int)
    case search
}

/// A row's label, which counts its drawings.
private struct CountedLabel: View {
    let text: String
    let log: RowLog

    var body: some View {
        log.labelsDrawn += 1
        log.names.append(text)
        return Text(text)
    }
}

/// The value a test writes, observed.
@Observable
@MainActor
private final class Target {
    var row: Int?
    /// Shown above the stack: a frame drawn shows the last value set.
    var tick = 0
}

/// `count` buttons in a `LazyVStack` in a scroll view, each bound to `focus`
/// by its index (its data id) or by `Field.row(index)` (not its data id), with
/// a "search" button below the stack, a `.defaultFocus` when `initial` is
/// given, and the binding set to `target.row` when that changes.
private struct LazyRowsView: View {
    let count: Int
    let byDataID: Bool
    let initial: Field?
    let target: Target
    let log: RowLog
    @FocusState private var byID: Int?
    @FocusState private var byField: Field?

    var body: some View {
        if let initial {
            content.defaultFocus($byField, initial)
        } else {
            content
        }
    }

    private var content: some View {
        VStack(spacing: 0) {
            Text(verbatim: "tick \(target.tick)")
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(0..<count, id: \.self) { row($0) }
                }
            }
            .frame(height: 10)
            Button { } label: { CountedLabel(text: "search", log: log) }
                .focusID("search").focused($byField, equals: .search)
        }
        .onChange(of: target.row) { _, new in
            if byDataID { byID = new } else { byField = new.map(Field.row) }
        }
        .onChange(of: byField) { _, new in log.values.append(new) }
    }

    @ViewBuilder private func row(_ index: Int) -> some View {
        let button = Button { } label: { CountedLabel(text: "b\(index)", log: log) }.focusID("b\(index)")
        if byDataID {
            button.focused($byID, equals: index)
        } else {
            button.focused($byField, equals: .row(index))
        }
    }
}

/// 400 rows in a `LazyVStack`, text to row 99 and from row 100 buttons bound
/// to `focus` by `Field.row(index)`, nothing else bound, with a default naming
/// row 200: no control of the store is drawn on the pass the default is
/// declared, nor on the next.
private struct LateButtonsView: View {
    let log: RowLog
    @FocusState private var focus: Field?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(0..<400, id: \.self) { index in
                    if index < 100 {
                        Text("t\(index)")
                    } else {
                        Button { } label: { CountedLabel(text: "b\(index)", log: log) }
                            .focusID("b\(index)").focused($focus, equals: .row(index))
                    }
                }
            }
        }
        .frame(height: 10)
        .defaultFocus($focus, .row(200))
    }
}

/// How many rows a ``GrowingRowsView`` has, and the row its focus is sent
/// to, observed.
@Observable
@MainActor
private final class Growing {
    var count: Int
    var row: Int?
    init(count: Int) { self.count = count }
}

/// A `LazyVStack` of `rows.count` buttons, each bound by `Field.row(index)`
/// (not its data id), with a "search" button below: a log that grows.
private struct GrowingRowsView: View {
    let rows: Growing
    @FocusState private var focus: Field?

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(0..<rows.count, id: \.self) { index in
                        Button("b\(index)") {}.focusID("b\(index)").focused($focus, equals: .row(index))
                    }
                }
            }
            .frame(height: 10)
            Button("search") {}.focusID("search").focused($focus, equals: .search)
        }
        .onChange(of: rows.row) { _, new in focus = new.map(Field.row) }
    }
}

@MainActor
@Suite("Lazy stack focus seek")
struct LazyStackFocusSeekTests {
    private static func app(
        count: Int, byDataID: Bool, initial: Field? = nil, target: Target = Target(), log: RowLog
    ) -> TestApp {
        let app = TestApp(width: 40, height: 14) {
            LazyRowsView(count: count, byDataID: byDataID, initial: initial, target: target, log: log)
        }
        app.advance(by: .milliseconds(30))
        return app
    }

    /// Whether the button `id` names is on screen: its label followed by the
    /// button's trailing chrome, so `b3` is not found in `b30`.
    private static func shows(_ app: TestApp, _ id: String) -> Bool {
        app.screen.lines.contains { $0.contains("\(id) ") }
    }

    @Test("A write naming a row by a value that is not its data id is found by the search")
    func writeByOtherValue() {
        let log = RowLog()
        let target = Target()
        let app = Self.app(count: 400, byDataID: false, target: target, log: log)
        target.row = 200
        Self.read(app) { app.focusedID == "b200" }
        #expect(app.focusedID == "b200", "\(app.focusedID ?? "nil")")
        #expect(Self.shows(app, "b200"), "\(app.screen)")
    }

    /// Only a search that found nothing is kept: a row found is found again
    /// by the next write of its value from the same place, here the top,
    /// which Home scrolls back to.
    @Test("A row the search found is found again by its value from the same place")
    func foundRowFoundAgain() {
        let log = RowLog()
        let target = Target()
        let app = Self.app(count: 400, byDataID: false, target: target, log: log)
        for row in [200, nil, 200] {
            target.row = row
            Self.read(app) { row == nil || app.focusedID == "b200" }
            guard row == nil else { continue }
            _ = app.press(.home)
            app.advance(by: .milliseconds(30))
            #expect(!Self.shows(app, "b200"), "back at the top: \(app.screen)")
        }
        #expect(app.focusedID == "b200", "\(app.focusedID ?? "nil")")
        #expect(Self.shows(app, "b200"), "\(app.screen)")
    }

    /// Where the 256 nearest rows were once all that was looked at: the search
    /// goes on, frame by frame, to the row.
    @Test("A write naming a row far from the window by a value that is not its id is found")
    func writeByOtherValueFarAway() {
        let log = RowLog()
        let target = Target()
        let app = Self.app(count: 2_000, byDataID: false, target: target, log: log)
        target.row = 1_000
        Self.read(app) { app.focusedID == "b1000" }
        #expect(app.focusedID == "b1000", "\(app.focusedID ?? "nil")")
        #expect(Self.shows(app, "b1000"), "\(app.screen)")
    }

    /// The search takes a slice of each frame, not the frame: the frames
    /// drawn while it runs show what the app changed meanwhile, and each
    /// draws a slice's rows, far fewer than the search looks at in all.
    @Test("Frames go on drawing while a search runs")
    func framesDrawWhileSearching() {
        let log = RowLog()
        let target = Target()
        let app = Self.app(count: 10_000, byDataID: false, target: target, log: log)
        target.row = 9_000
        var reads = 0
        var mostLabels = 0
        while app.focusedID != "b9000", reads < 20_000 {
            log.labelsDrawn = 0
            target.tick = reads
            app.advance(by: .milliseconds(17))
            #expect(app.screen.contains("tick \(reads)"), "frame drawn")
            mostLabels = max(mostLabels, log.labelsDrawn)
            reads += 1
        }
        #expect(app.focusedID == "b9000", "\(app.focusedID ?? "nil")")
        // At least two reads: the search did not finish on the frame the
        // write was drawn in. And no read drew two thirds of the 18,000
        // labels of the 9,000 rows looked at (twice each, measured then
        // drawn): a read draws up to 16 frames, 256 rows each here.
        #expect(reads > 1, "\(reads) reads")
        #expect(mostLabels < 12_000, "\(mostLabels) labels drawn in one read")
    }

    /// A key that moves the focus while the search runs ends it: the focus
    /// stays where the person put it, however long after the row is reached.
    @Test("A move of the focus while a search runs ends it")
    func userMoveEndsTheSearch() {
        let log = RowLog()
        let target = Target()
        let app = Self.app(count: 10_000, byDataID: false, target: target, log: log)
        #expect(app.focusedID == "b0", "\(app.focusedID ?? "nil")")
        target.row = 9_000
        app.advance(by: .milliseconds(17))
        _ = app.screen
        #expect(app.focusedID == "b0", "still searching: \(app.focusedID ?? "nil")")
        _ = app.press(.down)
        Self.readUntilQuiet(app, log)
        #expect(app.focusedID == "b1", "\(app.focusedID ?? "nil")")
    }

    /// A write while a search runs replaces it: the focus goes to the newer
    /// value's row and stays there.
    @Test("A newer write replaces a search under way")
    func newerWriteReplacesTheSearch() {
        let log = RowLog()
        let target = Target()
        let app = Self.app(count: 10_000, byDataID: false, target: target, log: log)
        target.row = 9_000
        app.advance(by: .milliseconds(17))
        _ = app.screen
        #expect(app.focusedID == "b0", "still searching: \(app.focusedID ?? "nil")")
        target.row = 600
        Self.read(app) { app.focusedID == "b600" }
        #expect(app.focusedID == "b600", "\(app.focusedID ?? "nil")")
        Self.readUntilQuiet(app, log)
        #expect(app.focusedID == "b600", "\(app.focusedID ?? "nil")")
    }

    /// An app's slice is a time, not a count of rows: however short, it looks
    /// at one row a frame at least, so the search still goes on to the row.
    @Test("A search given no time looks at a row a frame and reaches the row")
    func searchGivenNoTime() {
        let log = RowLog()
        let target = Target()
        let app = Self.app(count: 400, byDataID: false, target: target, log: log)
        app.headless.lazySearchSlice = .time(.zero)
        target.row = 60
        app.advance(by: .milliseconds(17))
        _ = app.screen
        #expect(app.focusedID == "b0", "a row a frame, not yet at 60: \(app.focusedID ?? "nil")")
        Self.read(app, reads: 200) { app.focusedID == "b60" }
        #expect(app.focusedID == "b60", "\(app.focusedID ?? "nil")")
        #expect(Self.shows(app, "b60"), "\(app.screen)")
    }

    /// The rows a search looks at and does not keep keep no state: the state
    /// storage holds as many values once a search of every row is over as
    /// before it began.
    @Test("A search of every row leaves no state behind")
    func searchLeavesNoState() {
        let log = RowLog()
        let target = Target()
        let app = Self.app(count: 2_000, byDataID: false, target: target, log: log)
        func values() -> Int { app.headless.cacheEntryCounts.first { $0.name == "state.values" }?.count ?? -1 }
        let before = values()
        target.row = 9_999_999
        Self.readUntilQuiet(app, log)
        let after = values()
        #expect(after <= before + 20, "\(before) values before, \(after) after")
    }

    @Test("A default naming a row by a value that is not its data id waits a pass, then is found")
    func defaultByOtherValue() {
        let log = RowLog()
        let app = Self.app(count: 400, byDataID: false, initial: .row(200), log: log)
        Self.read(app) { app.focusedID != nil }
        #expect(app.focusedID == "b200", "\(app.focusedID ?? "nil")")
        #expect(Self.shows(app, "b200"), "\(app.screen)")
        #expect(log.values == [.row(200)] as [Field?], "the first control is not focused on the way: \(log.values)")
    }

    @Test("A default on a control below a long lazy stack walks none of its rows")
    func defaultOutsideTheStack() {
        let log = RowLog()
        let app = Self.app(count: 10_000, byDataID: false, initial: .search, log: log)
        _ = app.screen
        app.advance(by: .milliseconds(30))
        #expect(app.focusedID == "search", "\(app.focusedID ?? "nil")")
        // The frames' own rows draw a few hundred labels; a walk, tens of thousands.
        #expect(log.labelsDrawn < 1_000, "\(log.labelsDrawn) labels drawn")
    }

    @Test("A default whose controls are all off screen waits one pass, not more, then is found")
    func defaultWithNoControlOnScreen() {
        let log = RowLog()
        let app = TestApp(width: 40, height: 14) { LateButtonsView(log: log) }
        app.advance(by: .milliseconds(30))
        Self.read(app) { app.focusedID != nil }
        #expect(app.focusedID == "b200", "\(app.focusedID ?? "nil")")
        #expect(Self.shows(app, "b200"), "\(app.screen)")
    }

    @Test("A default naming no row is spent after one search of a lazy stack")
    func defaultNamingNoRow() {
        let log = RowLog()
        let app = Self.app(count: 400, byDataID: false, initial: .row(999), log: log)
        Self.read(app) { app.focusedID != nil }
        #expect(app.focusedID == "b0", "\(app.focusedID ?? "nil")")
        log.labelsDrawn = 0
        for _ in 0..<4 { _ = app.press(.down) }
        _ = app.screen
        #expect(app.focusedID == "b4", "\(app.focusedID ?? "nil")")
        #expect(log.labelsDrawn < 400, "\(log.labelsDrawn) labels drawn over four frames")
    }

    /// The cost the deviation is weighed by: rows built and time for a write
    /// naming a row by its data id far down the stack, and for a value no row
    /// has, which walks every row (the pass it is written and the next).
    @Test(
        "A write naming a far row by its data id builds that row, not the rows before it",
        arguments: [300, 10_000, 100_000])
    func writeByDataIDBuildsOneRow(row: Int) {
        let log = RowLog()
        let target = Target()
        let app = Self.app(count: 100_001, byDataID: true, target: target, log: log)
        log.labelsDrawn = 0
        let clock = ContinuousClock()
        let elapsed = clock.measure {
            target.row = row
            app.advance(by: .milliseconds(30))
            _ = app.screen
        }
        Self.report("row \(row)", labels: log.labelsDrawn, elapsed: elapsed)
        #expect(app.focusedID == "b\(row)", "\(app.focusedID ?? "nil")")
        #expect(Self.shows(app, "b\(row)"), "\(app.screen)")
        #expect(log.labelsDrawn < 200, "\(log.labelsDrawn) labels drawn")
    }

    /// A value no row binds: the search looks at every row once, over as
    /// many frames as that takes, and then at none.
    @Test("A write naming no row looks at every row once", arguments: [2_000, 10_000])
    func writeNamingNoRow(count: Int) {
        let log = RowLog()
        let target = Target()
        let app = Self.app(count: count, byDataID: true, target: target, log: log)
        // A row looked at once is measured and then drawn, each running its
        // body, so its label counts twice: unless the measure's body is kept
        // for the draw, as `TUI_KEEP_BODIES=all` keeps every one, when it
        // counts once. The count is the test's, so the policy is pinned.
        app.headless.renderCache.bodyKeep.keepsEveryBody = false
        let before = app.focusedID
        let page = Set(Self.pageFrameNames(app, log))
        log.labelsDrawn = 0
        let start = log.names.count
        let clock = ContinuousClock()
        var reads = 0
        let elapsed = clock.measure {
            target.row = -1
            reads = Self.readUntilQuiet(app, log)
        }
        Self.report("absent of \(count), \(reads) reads", labels: log.labelsDrawn, elapsed: elapsed)
        #expect(app.focusedID == before, "\(app.focusedID ?? "nil")")
        // Every row but the page's own looked at once, measured then drawn:
        // its label twice.
        var times: [String: Int] = [:]
        for name in log.names[start...] where !page.contains(name) { times[name, default: 0] += 1 }
        let amiss = (0..<count).map { "b\($0)" }.filter { !page.contains($0) && times[$0] != 2 }
        #expect(
            amiss.isEmpty,
            "\(amiss.count) rows not looked at once: \(amiss.prefix(5).map { "\($0) ×\(times[$0] ?? 0)" })")
        log.labelsDrawn = 0
        _ = app.press(.down)
        _ = app.screen
        #expect(log.labelsDrawn < 200, "spent: \(log.labelsDrawn) labels drawn the frame after")
    }

    /// The same value written again, the rows unchanged: the search that
    /// found nothing is not made again, so a stale value written over and
    /// over costs its search once.
    @Test("Writing the same absent value again searches no rows")
    func sameAbsentValueSearchedOnce() {
        let log = RowLog()
        let target = Target()
        let app = Self.app(count: 2_000, byDataID: false, target: target, log: log)
        target.row = 9_999_999
        Self.readUntilQuiet(app, log)
        var drawn: [Int] = []
        for _ in 0..<2 {
            log.labelsDrawn = 0
            target.row = nil
            app.advance(by: .milliseconds(30))
            _ = app.screen
            target.row = 9_999_999
            app.advance(by: .milliseconds(30))
            _ = app.screen
            drawn.append(log.labelsDrawn)
        }
        #expect(drawn.allSatisfy { $0 < 200 }, "\(drawn)")
    }

    /// Reads the screen, the frames asked for drawn first, until `done` or
    /// `reads` reads: a search looks at a slice of rows a frame.
    @discardableResult
    private static func read(_ app: TestApp, reads: Int = 20_000, until done: () -> Bool) -> Int {
        for read in 0..<reads {
            if done() { return read }
            app.advance(by: .milliseconds(17))
            _ = app.screen
        }
        return reads
    }

    /// Reads the screen until a read draws only the labels the read before
    /// it drew, in the same order: no search is under way, as one looks at
    /// rows it has not looked at on every frame. Each read draws a frame (the
    /// clock moved), and in it the page's own labels, which nothing memoises:
    /// the rows on screen twice each (measured, then drawn), the button
    /// below them and the row or two the focus ring looks at
    /// (``pageFrameNames(_:_:)``). Answers how many reads it took.
    @discardableResult
    private static func readUntilQuiet(_ app: TestApp, _ log: RowLog, reads: Int = 20_000) -> Int {
        var last: ArraySlice<String>?
        for read in 0..<reads {
            let start = log.names.count
            app.advance(by: .milliseconds(17))
            _ = app.screen
            let names = log.names[start...]
            if let last, names.elementsEqual(last) { return read }
            last = names
        }
        return reads
    }

    /// The labels one frame of the page draws on its own, with nothing
    /// sought, once its reads have settled (``readUntilQuiet(_:_:reads:)``).
    ///
    /// Drawn with the render cache emptied: a row on screen that nothing
    /// changed is served from the cache from frame to frame, so it draws no
    /// label on a settled frame, and the frames of a search that write the
    /// page's state draw it again.
    private static func pageFrameNames(_ app: TestApp, _ log: RowLog) -> [String] {
        readUntilQuiet(app, log)
        let start = log.names.count
        app.headless.clearsRenderCacheEachFrame = true
        defer { app.headless.clearsRenderCacheEachFrame = false }
        app.advance(by: .milliseconds(17))
        _ = app.screen
        return Array(log.names[start...])
    }

    /// Prints a cost line when `TUI_LAZY_SEEK_COSTS` is set, for the record.
    private static func report(_ name: String, labels: Int, elapsed: Duration) {
        guard ProcessInfo.processInfo.environment["TUI_LAZY_SEEK_COSTS"] != nil else { return }
        let ms = Double(elapsed.components.seconds) * 1000 + Double(elapsed.components.attoseconds) / 1e15
        print("lazy-seek-cost \(name): \(labels) labels, \(ms) ms")
    }

    // MARK: - Rows that change while a search runs

    private static func growingApp(_ rows: Growing) -> TestApp {
        let app = TestApp(width: 40, height: 14) { GrowingRowsView(rows: rows) }
        app.headless.lazySearchSlice = .rows(8)
        app.advance(by: .milliseconds(30))
        return app
    }

    /// The search began again whenever the rows changed, so over rows that
    /// changed on every frame it looked at the same few near the window for
    /// ever.
    @Test("A search goes on from where it was when a row is added, and reaches the row")
    func searchSurvivesAppendedRows() {
        let rows = Growing(count: 2_000)
        let app = Self.growingApp(rows)
        rows.row = 1_999
        var reads = 0
        while app.focusedID != "b1999", reads < 400 {
            rows.count += 1
            app.advance(by: .milliseconds(17))
            reads += 1
        }
        #expect(app.focusedID == "b1999", "after \(reads) reads: \(app.focusedID ?? "nil")")
    }

    /// A row added past where the search had got to, on the side it had
    /// finished with, is still looked at.
    @Test("A row added after the search passed the end is found")
    func searchFindsARowAddedBehindIt() {
        var ordinals = OutwardOrdinals(around: 8, count: 10)
        var given: [Int] = []
        // Past row 9, the end: 8, 9, 7, then 6 and 5 with nothing after.
        for _ in 0..<5 { given.append(ordinals.next()!) }
        #expect(given == [8, 9, 7, 6, 5])
        ordinals.cover(count: 12)
        while let next = ordinals.next() { given.append(next) }
        #expect(given.sorted() == Array(0..<12), "\(given)")
        #expect(Set(given).count == given.count, "each once: \(given)")
        #expect(ordinals.isExhausted)

        // Fewer rows: none past the new end, and it still ends.
        var shrinking = OutwardOrdinals(around: 8, count: 10)
        _ = shrinking.next()
        shrinking.cover(count: 4)
        var rest: [Int] = []
        while let next = shrinking.next() { rest.append(next) }
        #expect(rest.sorted() == [0, 1, 2, 3], "\(rest)")
        #expect(shrinking.isExhausted)
    }

    /// Over rows that change on every frame each lap ended having seen them
    /// change, and took another: a value no row binds was looked for for as
    /// long as the log grew.
    @Test("A value no row binds is dropped after a second lap of rows that never stop changing")
    func absentValueOverChangingRowsIsDropped() {
        let rows = Growing(count: 2_000)
        let app = Self.growingApp(rows)
        // No row yet: the log is 2,000 rows long, and grows by one at every
        // read, each of which looks at a hundred or so rows at most (eight a
        // frame), so every lap sees the rows change.
        rows.row = 2_300
        var reads = 0
        repeat {
            rows.count += 1
            app.advance(by: .milliseconds(17))
            reads += 1
        } while app.headless.awaitsBoundControl && reads < 400
        #expect(!app.headless.awaitsBoundControl, "still sought after \(reads) reads, at \(rows.count) rows")
        #expect(rows.count < 2_300, "precondition: dropped before the row came, at \(rows.count) rows")
        // The row that binds the value arrives later: it is not focused.
        rows.count = 2_320
        for _ in 0..<60 { app.advance(by: .milliseconds(17)) }
        #expect(app.focusedID == "b0", "\(app.focusedID ?? "nil")")
        #expect(!app.headless.awaitsBoundControl)
    }

    /// Each new beginning took the focus's moves as they then were, so a move
    /// made while the rows were changing no longer ended the search.
    @Test("A move of the focus ends a search whose rows are changing")
    func userMoveEndsASearchOverChangingRows() {
        let rows = Growing(count: 2_000)
        let app = Self.growingApp(rows)
        #expect(app.focusedID == "b0", "\(app.focusedID ?? "nil")")
        rows.row = 1_999
        for _ in 0..<2 {
            rows.count += 1
            app.advance(by: .milliseconds(17))
        }
        #expect(app.focusedID == "b0", "still searching: \(app.focusedID ?? "nil")")
        _ = app.press(.down)
        #expect(app.focusedID == "b1", "\(app.focusedID ?? "nil")")
        for _ in 0..<6 {
            rows.count += 1
            app.advance(by: .milliseconds(17))
        }
        // The rows stop changing: a search still under way would reach the row.
        for _ in 0..<400 { app.advance(by: .milliseconds(17)) }
        #expect(app.focusedID == "b1", "\(app.focusedID ?? "nil")")
    }
}
