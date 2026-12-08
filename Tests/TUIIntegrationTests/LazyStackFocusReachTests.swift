//  🖥️ TUI — A Terminal UI framework for Swift
//  LazyStackFocusReachTests.swift
//
//  Tab in an app's `LazyVStack` goes on past rows with nothing to focus,
//  however many, as it does in an eager stack, and the rows it looks at on the
//  way keep none of the state their drawing made. A frame nobody pressed a key
//  for walks none of them again, whether or not the rows' data can be
//  compared: it draws what a stack with nothing past the screen to walk
//  draws.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

@testable import TUI
@testable import TUIApp
import TUITesting

/// How many times a row with nothing to focus was drawn. Not observed, so
/// writing it asks for no frame.
@MainActor
private final class ReachLog {
    var plainDrawn = 0
    /// The rows with nothing to focus drawn, by index, in order.
    var rows: [Int] = []
}

/// A row with nothing to focus, and a value of its own.
private struct PlainRow: View {
    let index: Int
    let log: ReachLog
    @State private var marks = 0

    var body: some View {
        log.plainDrawn += 1
        log.rows.append(index)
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

/// Which rows of a ``ModelRow`` stack are buttons, observed.
@Observable
@MainActor
private final class ReachModel {
    var buttons: Set<Int>

    init(buttons: Set<Int>) {
        self.buttons = buttons
    }
}

/// A row's element with an id and nothing to compare, so the rows carry no
/// data signature.
private struct ReachItem: Identifiable {
    let id: Int
}

/// A button where `model` says so, a ``PlainRow`` elsewhere.
private struct ModelRow: View {
    let index: Int
    let model: ReachModel
    let log: ReachLog

    var body: some View {
        ReachRow(index: index, buttons: model.buttons, log: log)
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

    /// `count` rows by elements that cannot be compared, a button where
    /// `model` says, and the "e" key making row 150 one.
    private static func unsignedApp(count: Int, model: ReachModel, log: ReachLog) -> TestApp {
        let app = TestApp(width: 40, height: 14) {
            ReachPage(rows: ForEach((0..<count).map(ReachItem.init)) { ModelRow(index: $0.id, model: model, log: log) })
                .onKeyPress("e") {
                    model.buttons.insert(150)
                    return .handled
                }
        }
        app.advance(by: .milliseconds(30))
        return app
    }

    /// The rows with nothing to focus each of `frames` frames drew, by index,
    /// in order: frames nobody pressed a key for, the clock moved a step.
    private static func idleFrameRows(_ app: TestApp, _ log: ReachLog, frames: Int = 5) -> [[Int]] {
        _ = app.screen
        return (0..<frames).map { _ in
            let start = log.rows.count
            app.advance(by: .milliseconds(17))
            _ = app.screen
            return Array(log.rows[start...])
        }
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

    @Test("A frame nobody pressed a key for walks no row in from the edge of a stack whose rows cannot be compared")
    func unsignedEdgeWalkIdle() {
        let log = ReachLog()
        let app = Self.unsignedApp(count: 2_001, model: ReachModel(buttons: [2_000]), log: log)
        #expect(app.focusedID == "top", "\(app.focusedID ?? "nil")")
        // The same rows with nothing to focus at all: kept as such by their
        // count, so a frame draws the rows on screen and walks nothing.
        let twinLog = ReachLog()
        let twin = Self.unsignedApp(count: 2_001, model: ReachModel(buttons: []), log: twinLog)
        let frames = Self.idleFrameRows(app, log)
        #expect(frames == Self.idleFrameRows(twin, twinLog), "\(frames.map(\.count)) rows drawn a frame")
        // A key may have changed the rows: the frame after it walks them again.
        _ = app.press(.character("e"))
        _ = app.press(.tab)
        #expect(app.focusedID == "b150", "\(app.focusedID ?? "nil")")
    }
}
