//  🖥️ TUI — A Terminal UI framework for Swift
//  LazyStackFocusIDKeyTests.swift
//
//  A `@FocusState` written to the `ForEach` data id of a row an app's
//  `LazyVStack` has not built finds that row by its key and builds it alone,
//  whatever the id's type: a `String` or a `UUID` as well as an `Int`. The
//  state holds an optional, and the row is keyed by the id's own type.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Observation
import Testing

@testable import TUI
@testable import TUIApp
import TUITesting

/// The rows whose labels were drawn, by index. Not observed, so writing it
/// asks for no frame.
@MainActor
private final class DrawLog {
    var rows: Set<Int> = []
}

/// A row's label, which notes its drawing.
private struct NotedLabel: View {
    let index: Int
    let log: DrawLog

    var body: some View {
        log.rows.insert(index)
        return Text(verbatim: "r\(index)")
    }
}

/// The id a test writes the focus to, observed.
@Observable
@MainActor
private final class IDTarget<ID: Hashable> {
    var id: ID?
}

/// A button for each of `ids` in a lazy stack, identified by its id and
/// bound by it, the binding set to `target.id` when that changes.
private struct IDPage<ID: Hashable>: View {
    let ids: [ID]
    let target: IDTarget<ID>
    let log: DrawLog
    @FocusState private var focus: ID?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(ids.enumerated()), id: \.element) { row in
                    Button { } label: { NotedLabel(index: row.offset, log: log) }.focusID("f\(row.offset)")
                        .focused($focus, equals: row.element)
                }
            }
        }
        .frame(height: 10)
        .onChange(of: target.id) { _, new in focus = new }
    }
}

@MainActor
@Suite("Lazy stack focus by an id of any type")
struct LazyStackFocusIDKeyTests {
    /// Writes the id of row 9,000 of 10,000 and reads once: the row is
    /// focused, and no row drawn but the ones on screen before and after.
    private static func check<ID: Hashable>(_ ids: [ID]) {
        let log = DrawLog()
        let target = IDTarget<ID>()
        let app = TestApp(width: 40, height: 14) { IDPage(ids: ids, target: target, log: log) }
        app.advance(by: .milliseconds(30))
        _ = app.screen
        log.rows = []
        target.id = ids[9_000]
        app.advance(by: .milliseconds(17))
        _ = app.screen
        #expect(app.focusedID == "f9000", "\(app.focusedID ?? "nil")")
        // A search looks at 256 rows a frame; found by its key, the row is
        // built alone, and the rows around it once it is scrolled in.
        let away = log.rows.filter { !(0..<12).contains($0) && !(8_980..<9_020).contains($0) }
        #expect(away.isEmpty, "\(away.count) rows drawn away from both screens: \(away.sorted().prefix(10))")
    }

    @Test("A String id's row is found by its key")
    func stringID() {
        Self.check((0..<10_000).map { "k\($0)" })
    }

    @Test("A UUID id's row is found by its key")
    func uuidID() {
        Self.check((0..<10_000).map { _ in UUID() })
    }

    @Test("An Int id's row is found by its key")
    func intID() {
        Self.check(Array(0..<10_000))
    }
}
