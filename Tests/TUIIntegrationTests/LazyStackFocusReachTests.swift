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

/// Which rows of a ``NeighbourRow`` stack are disabled, observed.
@Observable
@MainActor
private final class NeighbourModel {
    var disabled: Set<Int> = []
    var plain: Set<Int> = []
}

/// A button, disabled where `model` says, or text where it says so: every
/// row is drawn into `log`, so a test sees which rows a frame built.
private struct NeighbourRow: View {
    let index: Int
    let model: NeighbourModel
    let log: ReachLog

    var body: some View {
        log.rows.append(index)
        return Group {
            if model.plain.contains(index) {
                Text(verbatim: "t\(index)")
            } else {
                Button { } label: { Text(verbatim: "b\(index)") }
                    .focusID("b\(index)")
                    .disabled(model.disabled.contains(index))
            }
        }
    }
}

/// Lines of a log, observed.
@Observable
@MainActor
private final class LinesModel {
    var lines: [String]

    init(count: Int) { lines = (0..<count).map { "line \($0)" } }
}

/// A row equal to one of the same line, so the frame after a write above it
/// need not draw it again: a button for "button", text for any other.
private struct LineRow: View, Equatable {
    let line: String
    let log: ReachLog

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool { lhs.line == rhs.line }

    var body: some View {
        log.plainDrawn += 1
        return Group {
            if line == "button" { Button { } label: { Text(verbatim: line) }.focusID(line) } else { Text(verbatim: line) }
        }
    }
}

/// A ``ReachPage`` of `model`'s lines, read in its body.
private struct LinesPage: View {
    let model: LinesModel
    let log: ReachLog

    var body: some View {
        ReachPage(rows: ForEach(model.lines, id: \.self) { LineRow(line: $0, log: log) })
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

    /// `count` rows whose buttons `model` says, by their index (`signed`) or
    /// by elements that cannot be compared.
    private static func modelApp(count: Int, model: ReachModel, log: ReachLog, signed: Bool) -> TestApp {
        guard signed else { return unsignedApp(count: count, model: model, log: log) }
        let app = TestApp(width: 40, height: 14) {
            ReachPage(rows: ForEach(0..<count, id: \.self) { ModelRow(index: $0, model: model, log: log) })
        }
        app.advance(by: .milliseconds(30))
        return app
    }

    /// The rows the focus ring's walks looked at in each of `frames` frames
    /// nobody pressed a key for, the clock moved a step: drawn or served by
    /// the render cache alike.
    private static func idleFrameWalks(_ app: TestApp, frames: Int = 5) -> [Int] {
        _ = app.screen
        return (0..<frames).map { _ in
            let start = app.headless.focusWalkRows
            app.advance(by: .milliseconds(17))
            _ = app.screen
            return app.headless.focusWalkRows - start
        }
    }

    /// A stack of `count` buttons, each a ``NeighbourRow``.
    private static func neighbourApp(count: Int, model: NeighbourModel, log: ReachLog) -> TestApp {
        let app = TestApp(width: 40, height: 14) {
            ReachPage(rows: ForEach(0..<count, id: \.self) { NeighbourRow(index: $0, model: model, log: log) })
        }
        app.advance(by: .milliseconds(30))
        return app
    }

    // Found from galley (2026-12-24): a press of a key in a document of 200 blocks drew all 200 again.
    @Test("An edit to one row looks at that row for something to focus, and draws no other again")
    func editWalksOnlyTheRowsThatChanged() {
        let (model, log) = (LinesModel(count: 500), ReachLog())
        let app = TestApp(width: 40, height: 14) { LinesPage(model: model, log: log) }
        app.advance(by: .milliseconds(30))
        /// The rows a change to the lines has walked, and those it has drawn.
        func cost(_ change: (inout [String]) -> Void) -> (walked: Int, drawn: Int) {
            _ = app.screen
            let start = (app.headless.focusWalkRows, log.plainDrawn)
            change(&model.lines)
            _ = app.screen
            return (app.headless.focusWalkRows - start.0, log.plainDrawn - start.1)
        }
        // Drawn three times over: asked for something to focus, measured, and shown.
        let shown = cost { $0[3] = "edited" }
        #expect(app.screen.text.contains("edited"))
        #expect(shown.walked <= 2 && shown.drawn <= 3, "\(shown)")
        let hidden = cost { $0[300] = "edited too" }
        #expect(hidden.walked <= 2 && hidden.drawn <= 2, "\(hidden)")
        // A log that keeps its last lines: one off the start, one on the end.
        let slid = cost { $0 = $0.dropFirst() + ["new"] }
        #expect(slid.walked <= 2, "\(slid)")
        let shorter = cost { $0.removeSubrange(100..<200) }
        #expect(shorter.walked <= 2, "\(shorter)")

        // A row that comes to have something to focus is found, from either end.
        model.lines[250] = "button"
        _ = app.press(.tab)
        #expect(app.focusedID == "button", "\(app.focusedID ?? "nil")")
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

    /// How many buffers the app's render cache holds.
    private static func cachedBuffers(_ app: TestApp) -> Int {
        app.headless.cacheEntryCounts.first { $0.name == "render.entries" }?.count ?? -1
    }

    @Test("The rows Tab looks past for a row to stop at leave no buffer in the render cache")
    func walkLeavesNoBuffers() {
        let log = ReachLog()
        let app = Self.app(count: 2_001, buttons: [2_000], log: log)
        let before = Self.cachedBuffers(app)
        _ = app.press(.tab)
        _ = app.screen
        #expect(app.focusedID == "b2000", "\(app.focusedID ?? "nil")")
        #expect(log.plainDrawn >= 2_000, "\(log.plainDrawn) rows drawn")
        // Nothing draws them on the next frame, so each would be kept one
        // frame only to be freed on the next. The rows on screen, the stop
        // and the rows around it are cached as drawn rows are.
        let after = Self.cachedBuffers(app)
        #expect(before > 0 && after - before < 200, "\(before) buffers cached, then \(after)")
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

    @Test("Tab from a row goes on past more than 64 rows with nothing to focus, both ways")
    func tabPassesALongRun() {
        let log = ReachLog()
        let app = Self.app(count: 400, buttons: [0, 200, 399], log: log)
        _ = app.press(.tab)
        #expect(app.focusedID == "b0", "\(app.focusedID ?? "nil")")
        _ = app.press(.tab)
        #expect(app.focusedID == "b200", "\(app.focusedID ?? "nil")")
        _ = app.press(.tab)
        #expect(app.focusedID == "b399", "\(app.focusedID ?? "nil")")
        _ = app.press(.tab, modifiers: .shift)
        #expect(app.focusedID == "b200", "\(app.focusedID ?? "nil")")
        _ = app.press(.tab, modifiers: .shift)
        #expect(app.focusedID == "b0", "\(app.focusedID ?? "nil")")
    }

    @Test(
        "A frame nobody pressed a key for walks no row past the reach, the rows' data compared or not",
        arguments: [true, false])
    func idleFramesWalkNothing(signed: Bool) {
        /// `count` rows, a button at the first and the last.
        func app(_ count: Int, _ log: ReachLog) -> TestApp {
            let buttons: Set<Int> = [0, count - 1]
            return signed
                ? Self.app(count: count, buttons: buttons, log: log)
                : Self.unsignedApp(count: count, model: ReachModel(buttons: buttons), log: log)
        }
        let log = ReachLog()
        let page = app(10_001, log)
        _ = page.press(.tab)
        #expect(page.focusedID == "b0", "\(page.focusedID ?? "nil")")
        // 66 rows: the reach from row 0 ends at row 64, the last with nothing
        // to focus, so the walk past it looks at the button at row 65 alone;
        // the rows on screen are the same.
        let twinLog = ReachLog()
        let twin = app(66, twinLog)
        _ = twin.press(.tab)
        #expect(twin.focusedID == "b0", "\(twin.focusedID ?? "nil")")
        // The rows looked at, which a row the render cache serves does not
        // hide, and the rows drawn.
        let walks = Self.idleFrameWalks(page)
        #expect(walks == Self.idleFrameWalks(twin), "\(walks) rows looked at a frame")
        let frames = Self.idleFrameRows(page, log)
        #expect(frames == Self.idleFrameRows(twin, twinLog), "\(frames.map(\.count)) rows drawn a frame")
        _ = page.press(.tab)
        #expect(page.focusedID == "b10000", "\(page.focusedID ?? "nil")")
    }

    @Test(
        "A frame nobody touched asks only the rows Tab would stop at, not the rows within reach of the focus",
        arguments: [true, false])
    func idleFramesProbeOnlyTheStops(signed: Bool) {
        let log = ReachLog()
        let app = Self.modelApp(count: 100, model: ReachModel(buttons: [0, 10, 40]), log: log, signed: signed)
        _ = app.press(.tab)
        #expect(app.focusedID == "b0", "\(app.focusedID ?? "nil")")
        // Nothing above row 0; below it, the stop at row 10 asked again, as
        // the walk past the reach asks its stop: the 9 rows between are not.
        #expect(Self.idleFrameWalks(app) == [1, 1, 1, 1, 1])
        _ = app.press(.tab)
        #expect(app.focusedID == "b10", "\(app.focusedID ?? "nil")")
        #expect(Self.idleFrameWalks(app) == [2, 2, 2, 2, 2])
        _ = app.press(.tab)
        #expect(app.focusedID == "b40", "\(app.focusedID ?? "nil")")
    }

    @Test(
        "A row within reach that a change with no key gives a control is the next stop",
        arguments: [true, false])
    func probeAgainAfterAChange(signed: Bool) {
        let log = ReachLog()
        let model = ReachModel(buttons: [0, 50])
        let app = Self.modelApp(count: 100, model: model, log: log, signed: signed)
        _ = app.press(.tab)
        #expect(app.focusedID == "b0", "\(app.focusedID ?? "nil")")
        _ = Self.idleFrameWalks(app, frames: 2)
        // As a timer or a click would: no key, the rows' data the same. Row
        // 30 is past the screen, so only the probe can find it.
        model.buttons.insert(30)
        _ = Self.idleFrameWalks(app, frames: 2)
        _ = app.press(.tab)
        #expect(app.focusedID == "b30", "\(app.focusedID ?? "nil")")
    }

    @Test("Rows with no data signature are walked again after a key, so a row a key gave a control is the next stop")
    func unsignedRowsWalkedAfterAKey() {
        let log = ReachLog()
        let model = ReachModel(buttons: [0, 300])
        let app = Self.unsignedApp(count: 400, model: model, log: log)
        _ = app.press(.tab)
        #expect(app.focusedID == "b0", "\(app.focusedID ?? "nil")")
        _ = app.press(.character("e"))
        #expect(model.buttons.contains(150))
        _ = app.press(.tab)
        #expect(app.focusedID == "b150", "\(app.focusedID ?? "nil")")
        _ = app.press(.tab)
        #expect(app.focusedID == "b300", "\(app.focusedID ?? "nil")")
    }

    @Test("The focused row's neighbours, the next stops either way, are not built again on a frame nobody touched")
    func neighboursServedOnIdleFrames() {
        let log = ReachLog()
        let app = Self.neighbourApp(count: 200, model: NeighbourModel(), log: log)
        _ = app.press(.tab, times: 2)
        #expect(app.focusedID == "b1", "\(app.focusedID ?? "nil")")
        // The focus ring's probe asks rows 0 and 2 on every frame, drawn at
        // the band's height, so the band's entries serve them. Drawn at the
        // viewport's, as they were, both were built again on every frame.
        let frames = Self.idleFrameRows(app, log)
        #expect(frames.allSatisfy { !$0.contains(0) && !$0.contains(2) }, "\(frames) rows built a frame")
    }

    @Test("The focused row's neighbours with an onAppear are not built again on a frame nobody touched")
    func appearingNeighboursServedOnIdleFrames() {
        let log = ReachLog()
        let model = NeighbourModel()
        let app = TestApp(width: 40, height: 14) {
            ReachPage(rows: ForEach(0..<200, id: \.self) { NeighbourRow(index: $0, model: model, log: log).onAppear {} })
        }
        app.advance(by: .milliseconds(30))
        _ = app.press(.tab, times: 2)
        #expect(app.focusedID == "b1", "\(app.focusedID ?? "nil")")
        // The probe draws rows 0 and 2 with a lifecycle of its own, in which
        // neither has appeared; the screen's, which serves them, says both
        // are on screen.
        let frames = Self.idleFrameRows(app, log)
        #expect(frames.allSatisfy { !$0.contains(0) && !$0.contains(2) }, "\(frames) rows built a frame")
    }

    @Test("The focused row's neighbours drawn while it is off screen are not built again when it comes back")
    func offScreenNeighboursServedOnReturn() {
        let log = ReachLog()
        let app = Self.neighbourApp(count: 200, model: NeighbourModel(), log: log)
        _ = app.press(.tab, times: 5)
        #expect(app.focusedID == "b4", "\(app.focusedID ?? "nil")")
        // Off screen, the focused row and its neighbours are drawn off the
        // band for the focus ring: at their own height, so the entries they
        // leave are the ones the band asks for when they come back.
        app.scroll(.down, by: 10)
        _ = Self.idleFrameRows(app, log, frames: 2)
        let start = log.rows.count
        app.scroll(.up, by: 10)
        let rebuilt = log.rows[start...].filter { $0 == 3 || $0 == 5 }
        #expect(rebuilt.isEmpty, "rows \(Array(log.rows[start...])) built coming back")
        #expect(app.screen.contains("b4"))
    }

    @Test(
        "A neighbour a change with no key disables, or turns to text, is passed over at once; enabled again, it is the next stop",
        arguments: [false, true])
    func neighbourLosesAndRegainsItsControl(toText: Bool) {
        let log = ReachLog()
        let model = NeighbourModel()
        let app = Self.neighbourApp(count: 200, model: model, log: log)
        _ = app.press(.tab, times: 2)
        #expect(app.focusedID == "b1", "\(app.focusedID ?? "nil")")
        // Served from the cache on the frames between, as the test above
        // says: the change must still be seen on the frame after it.
        _ = Self.idleFrameRows(app, log, frames: 2)
        if toText { model.plain.insert(2) } else { model.disabled.insert(2) }
        _ = Self.idleFrameRows(app, log, frames: 1)
        _ = app.press(.tab)
        #expect(app.focusedID == "b3", "\(app.focusedID ?? "nil")")
        _ = app.press(.tab, modifiers: .shift)
        #expect(app.focusedID == "b1", "\(app.focusedID ?? "nil")")
        _ = Self.idleFrameRows(app, log, frames: 2)
        if toText { model.plain.remove(2) } else { model.disabled.remove(2) }
        _ = Self.idleFrameRows(app, log, frames: 1)
        _ = app.press(.tab)
        #expect(app.focusedID == "b2", "\(app.focusedID ?? "nil")")
    }
}
