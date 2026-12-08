//  🖥️ TUI — A Terminal UI framework for Swift
//  LazyStackFocusReachTests.swift
//
//  Tab in an app's `LazyVStack` goes on past rows with nothing to focus,
//  however many, as it does in an eager stack, and the rows it looks at on the
//  way keep none of the state their drawing made.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUI
@testable import TUIApp
import TUITesting

/// How many times a row with nothing to focus was drawn. Not observed, so
/// writing it asks for no frame.
@MainActor
private final class ReachLog {
    var plainDrawn = 0
}

/// A row with nothing to focus, and a value of its own.
private struct PlainRow: View {
    let index: Int
    let log: ReachLog
    @State private var marks = 0

    var body: some View {
        log.plainDrawn += 1
        return Text(verbatim: "t\(index) \(marks)")
    }
}

/// A button at each row in `buttons`, a ``PlainRow`` at every other.
private struct ReachRow: View {
    let index: Int
    let buttons: Set<Int>
    let log: ReachLog

    var body: some View {
        if buttons.contains(index) {
            Button { } label: { Text(verbatim: "b\(index)") }.focusID("b\(index)")
        } else {
            PlainRow(index: index, log: log)
        }
    }
}

/// A "top" button above a 10-row scroll view of a `LazyVStack` of `rows`.
private struct ReachPage<Rows: View>: View {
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
@Suite("Lazy stack focus reach")
struct LazyStackFocusReachTests {
    /// `count` rows by their index, a button at each of `buttons`.
    private static func app(count: Int, buttons: Set<Int>, log: ReachLog) -> TestApp {
        let app = TestApp(width: 40, height: 14) {
            ReachPage(rows: ForEach(0..<count, id: \.self) { ReachRow(index: $0, buttons: buttons, log: log) })
        }
        app.advance(by: .milliseconds(30))
        return app
    }

    /// How many values the app's state storage holds.
    private static func stateValues(_ app: TestApp) -> Int {
        app.headless.cacheEntryCounts.first { $0.name == "state.values" }?.count ?? -1
    }

    @Test("The rows Tab looks past for a row to stop at keep none of the state their drawing made")
    func walkLeavesNoState() {
        let log = ReachLog()
        let app = Self.app(count: 2_001, buttons: [2_000], log: log)
        #expect(app.focusedID == "top", "\(app.focusedID ?? "nil")")
        _ = app.press(.tab)
        _ = app.screen
        #expect(app.focusedID == "b2000", "\(app.focusedID ?? "nil")")
        // The walk in from the top looked at all 2,000 rows with nothing to
        // focus; the rows on screen, a dozen, keep theirs.
        #expect(log.plainDrawn >= 2_000, "\(log.plainDrawn) rows drawn")
        let values = Self.stateValues(app)
        #expect((0..<200).contains(values), "\(values) values")
    }
}
