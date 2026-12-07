//  🖥️ TUI — A Terminal UI framework for Swift
//  LazyStackFocusSeekTests.swift
//
//  A `@FocusState` write or a `.defaultFocus` naming a row an app's
//  `LazyVStack` has not built focuses the row and scrolls it into view, as
//  the same rows in an eager stack do. SwiftUI's lazy stack does not make the
//  row, and the focus stays where it was (measured): a deliberate deviation
//  the owner approved. Bounded: the row whose `ForEach` data id is the value is
//  found by the keys alone and built alone; the rows are walked only when it
//  does not bind, at most a budget of rows out from the window for each write
//  (256), and a walk that found nothing not again for the same value, rows
//  and window; a default
//  whose store has no control yet waits a pass, so a default on a control
//  outside the stack sends the stack walking nowhere. The price of the
//  budget: a row bound by a value that is not its id, outside that nearest
//  the window, is not found.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Observation
import Testing

@testable import TUI
@testable import TUIApp
@testable import TUIFoundation
import TUITesting

/// How many times a row's label was drawn. Not observed, so writing it asks
/// for no frame.
@MainActor
private final class RowLog {
    var labelsDrawn = 0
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
        return Text(text)
    }
}

/// The value a test writes, observed.
@Observable
@MainActor
private final class Target {
    var row: Int?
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

    @Test("A write naming a row by a value that is not its data id is found by the walk")
    func writeByOtherValue() {
        let log = RowLog()
        let target = Target()
        let app = Self.app(count: 400, byDataID: false, target: target, log: log)
        target.row = 200
        app.advance(by: .milliseconds(30))
        _ = app.screen
        app.advance(by: .milliseconds(30))
        #expect(app.focusedID == "b200", "\(app.focusedID ?? "nil")")
        #expect(Self.shows(app, "b200"), "\(app.screen)")
    }

    /// Only a walk that found nothing is kept: a row found is found again by
    /// the next write of its value from the same place, here the top, which
    /// Home scrolls back to.
    @Test("A row the walk found is found again by its value from the same place")
    func foundRowFoundAgain() {
        let log = RowLog()
        let target = Target()
        let app = Self.app(count: 400, byDataID: false, target: target, log: log)
        for row in [200, nil, 200] {
            target.row = row
            app.advance(by: .milliseconds(30))
            _ = app.screen
            app.advance(by: .milliseconds(30))
            _ = app.screen
            guard row == nil else { continue }
            _ = app.press(.home)
            app.advance(by: .milliseconds(30))
            #expect(!Self.shows(app, "b200"), "back at the top: \(app.screen)")
        }
        #expect(app.focusedID == "b200", "\(app.focusedID ?? "nil")")
        #expect(Self.shows(app, "b200"), "\(app.screen)")
    }

    /// The budget's price, pinned so that it is a choice: a row a value that
    /// is not its id binds, past the budget from the window, is not found, and
    /// the focus stays where it was.
    @Test("A write naming a row past the walk's budget by a value that is not its id is not found")
    func writeByOtherValuePastTheBudget() {
        let log = RowLog()
        let target = Target()
        let app = Self.app(count: 2_000, byDataID: false, target: target, log: log)
        let before = app.focusedID
        target.row = 1_000
        app.advance(by: .milliseconds(30))
        _ = app.screen
        app.advance(by: .milliseconds(30))
        #expect(app.focusedID == before, "\(app.focusedID ?? "nil")")
    }

    /// The miss is kept by where the window stood: once the window has come
    /// near the row, by rows found among the budget nearest it in turn (half
    /// of it each way), the same value finds it.
    @Test("A row past the budget is found by the same value once the window has come near it")
    func writeFoundOnceTheWindowIsNear() {
        let log = RowLog()
        let target = Target()
        let app = Self.app(count: 2_000, byDataID: false, target: target, log: log)
        for row in [1_000] + Array(stride(from: 200, through: 1_000, by: 100)) {
            target.row = row
            app.advance(by: .milliseconds(30))
            _ = app.screen
            app.advance(by: .milliseconds(30))
            _ = app.screen
            if row != 1_000 { #expect(app.focusedID == "b\(row)", "\(app.focusedID ?? "nil")") }
        }
        #expect(app.focusedID == "b1000", "\(app.focusedID ?? "nil")")
        #expect(Self.shows(app, "b1000"), "\(app.screen)")
    }

    @Test("A default naming a row by a value that is not its data id waits a pass, then is found")
    func defaultByOtherValue() {
        let log = RowLog()
        let app = Self.app(count: 400, byDataID: false, initial: .row(200), log: log)
        _ = app.screen
        app.advance(by: .milliseconds(30))
        #expect(app.focusedID == "b200", "\(app.focusedID ?? "nil")")
        #expect(Self.shows(app, "b200"), "\(app.screen)")
        #expect(log.values == [.row(200)], "the first control is not focused on the way: \(log.values)")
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
        _ = app.screen
        app.advance(by: .milliseconds(30))
        #expect(app.focusedID == "b200", "\(app.focusedID ?? "nil")")
        #expect(Self.shows(app, "b200"), "\(app.screen)")
    }

    @Test("A default naming no row is spent after one walk of a lazy stack")
    func defaultNamingNoRow() {
        let log = RowLog()
        let app = Self.app(count: 400, byDataID: false, initial: .row(999), log: log)
        _ = app.screen
        app.advance(by: .milliseconds(30))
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

    /// A value no row binds: each new one looks at a budget of rows, on one
    /// frame, and the frame after looks at none.
    @Test("A write naming no row looks at a budget of rows, once", arguments: [10_000, 100_000])
    func writeNamingNoRow(count: Int) {
        let log = RowLog()
        let target = Target()
        let app = Self.app(count: count, byDataID: true, target: target, log: log)
        let before = app.focusedID
        // A row looked at draws its label twice (measured, then drawn); the
        // window's own rows draw a few hundred.
        let budget = 2 * _VStackCore<EmptyView>.lazyFocusWalkBudget + 400
        for write in 1...3 {
            log.labelsDrawn = 0
            let clock = ContinuousClock()
            let elapsed = clock.measure {
                target.row = -write
                app.advance(by: .milliseconds(30))
                _ = app.screen
                app.advance(by: .milliseconds(30))
                _ = app.screen
            }
            Self.report("absent of \(count), write \(write)", labels: log.labelsDrawn, elapsed: elapsed)
            #expect(app.focusedID == before, "\(app.focusedID ?? "nil")")
            #expect(log.labelsDrawn <= budget, "write \(write): \(log.labelsDrawn) labels drawn")
        }
        log.labelsDrawn = 0
        _ = app.press(.down)
        _ = app.screen
        #expect(log.labelsDrawn < 200, "spent: \(log.labelsDrawn) labels drawn the frame after")
    }

    /// The same value written again, the rows and the window unchanged: the
    /// walk that found nothing is not made again, so a stale value written
    /// over and over costs its budget once.
    @Test("Writing the same absent value again walks no rows")
    func sameAbsentValueWalksOnce() {
        let log = RowLog()
        let target = Target()
        let app = Self.app(count: 10_000, byDataID: false, target: target, log: log)
        var drawn: [Int] = []
        for _ in 0..<3 {
            log.labelsDrawn = 0
            target.row = 9_999_999
            app.advance(by: .milliseconds(30))
            _ = app.screen
            target.row = nil
            app.advance(by: .milliseconds(30))
            _ = app.screen
            drawn.append(log.labelsDrawn)
        }
        // The first write walks a budget (a row looked at draws its label
        // twice); the window's own rows draw a few dozen.
        #expect(drawn[0] >= 2 * _VStackCore<EmptyView>.lazyFocusWalkBudget, "\(drawn)")
        #expect(drawn[1] < 200 && drawn[2] < 200, "\(drawn)")
    }

    /// Prints a cost line when `TUI_LAZY_SEEK_COSTS` is set, for the record.
    private static func report(_ name: String, labels: Int, elapsed: Duration) {
        guard ProcessInfo.processInfo.environment["TUI_LAZY_SEEK_COSTS"] != nil else { return }
        let ms = Double(elapsed.components.seconds) * 1000 + Double(elapsed.components.attoseconds) / 1e15
        print("lazy-seek-cost \(name): \(labels) labels, \(ms) ms")
    }
}
