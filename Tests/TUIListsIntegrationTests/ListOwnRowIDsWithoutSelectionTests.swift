//  🖥️ TUI — A Terminal UI framework for Swift
//  ListOwnRowIDsWithoutSelectionTests.swift
//
//  A `List` with no selection knows its rows by the ids they say they are
//  (PLAIN-LIST-IDS, 2026-11-30). Its selection type is `Int`, so the id its
//  selection names a `ForEach` row over strings by is the row's place: the top
//  row a scrolled list holds as rows arrive above it was its place, and
//  `scrollTo`, `.scrollPosition(id:)` and `.anchorPosition(.row(_:))` named
//  places, finding no row by a string and the wrong one by an `Int`.
//  `ListCursorFollowsRowWithoutSelectionTests` has the cursor.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Observation
import Testing

import TUILists
import TUITesting

@Observable
private final class Model: @unchecked Sendable {
    var names = (0..<60).map { "name\($0)" }
    var numbers = Array(0..<60)
    var position = ScrollPosition()
    var anchor: ScrollAnchor<String>?
}

/// A tall list of strings with no selection, scrolled by a reader's proxy to
/// "name40" on `j`, and to `40` on `k`.
private struct Names: View {
    let model: Model
    var body: some View {
        ScrollViewReader { proxy in
            List { ForEach(model.names, id: \.self) { Text($0) } }
                .onKeyEvent(.character("j")) { proxy.scrollTo("name40", anchor: .top) }
                .onKeyEvent(.character("k")) { proxy.scrollTo(40, anchor: .top) }
        }
    }
}

/// The same list's rows identified by `Int`s, which its selection type holds.
private struct Numbers: View {
    let model: Model
    var body: some View {
        List { ForEach(model.numbers, id: \.self) { Text("name\($0)") } }
    }
}

/// The list of strings with a bound scroll position.
private struct Positioned: View {
    let model: Model
    var body: some View {
        List { ForEach(model.names, id: \.self) { Text($0) } }
            .scrollPosition(Binding(get: { model.position }, set: { model.position = $0 }))
    }
}

/// The list of strings with a bound anchor.
private struct Anchored: View {
    let model: Model
    var body: some View {
        List { ForEach(model.names, id: \.self) { Text($0) } }
            .anchorPosition(Binding(get: { model.anchor }, set: { model.anchor = $0 }))
    }
}

@MainActor
@Suite("A List with no selection knows its rows by their own ids")
struct ListOwnRowIDsWithoutSelectionTests {
    /// The first row each line draws.
    private static func rows(_ app: TestApp) -> [String] {
        app.screen.lines.compactMap { line in
            line.range(of: #"name\d+"#, options: .regularExpression).map { String(line[$0]) }
        }
    }

    @Test("Scrolled down, rows inserted above leave the top row where it was")
    func topRowHeld() {
        let model = Model()
        let app = TestApp(width: 40, height: 10) { Names(model: model) }
        app.scroll(.down, by: 10)
        app.advance(by: .milliseconds(20))
        let before = Self.rows(app)
        #expect(before.first == "name30", "\(app.screen)")
        model.names.insert(contentsOf: ["x1", "x2", "x3"], at: 0)
        app.advance(by: .milliseconds(20))
        #expect(Self.rows(app) == before, "\(app.screen)")
    }

    @Test("Rows identified by Ints, which the selection type holds, held their top row already")
    func topRowHeldForInts() {
        let model = Model()
        let app = TestApp(width: 40, height: 10) { Numbers(model: model) }
        app.scroll(.down, by: 10)
        app.advance(by: .milliseconds(20))
        let before = Self.rows(app)
        model.numbers.insert(contentsOf: [100, 101, 102], at: 0)
        app.advance(by: .milliseconds(20))
        #expect(Self.rows(app) == before, "\(app.screen)")
    }

    @Test("A reader's proxy scrolls to a row by its element's id, and an Int names no row by its place")
    func scrollTo() {
        let model = Model()
        let app = TestApp(width: 40, height: 10) { Names(model: model) }
        app.press(.character("j"))
        app.advance(by: .milliseconds(20))
        #expect(Self.rows(app).first == "name40", "\(app.screen)")
        app.press(.home)
        app.advance(by: .milliseconds(20))
        #expect(Self.rows(app).first == "name0", "\(app.screen)")
        app.press(.character("k"))
        app.advance(by: .milliseconds(20))
        #expect(Self.rows(app).first == "name0", "\(app.screen)")
    }

    @Test("A bound scroll position is told the top row's element id, and scrolls to one")
    func scrollPosition() {
        let model = Model()
        let app = TestApp(width: 40, height: 10) { Positioned(model: model) }
        app.scroll(.down, by: 10)
        app.advance(by: .milliseconds(20))
        #expect(model.position.viewID(type: String.self) == "name30", "\(app.screen)")
        model.position.scrollTo(id: "name45")
        app.advance(by: .milliseconds(20))
        #expect(Self.rows(app).contains("name45"), "\(app.screen)")
        #expect(!Self.rows(app).contains("name30"), "\(app.screen)")
    }

    @Test("A row anchor names its row by its element's id, and holds it as rows arrive above")
    func rowAnchor() {
        let model = Model()
        model.anchor = .row("name30")
        let app = TestApp(width: 40, height: 10) { Anchored(model: model) }
        app.advance(by: .milliseconds(20))
        let line = app.screen.lines.firstIndex { $0.contains("name30") }
        #expect(line != nil, "\(app.screen)")
        model.names.insert(contentsOf: ["x1", "x2", "x3"], at: 0)
        app.advance(by: .milliseconds(20))
        #expect(app.screen.lines.firstIndex { $0.contains("name30") } == line, "\(app.screen)")
    }
}
