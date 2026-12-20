//  🖥️ TUI — A Terminal UI framework for Swift
//  ButtonGridBesideTimelineTests.swift
//
//  A launcher's shape: a `LazyVGrid` of buttons in a scroll view, each bound
//  to a `@FocusState` value with `.focused(_:equals:)`, beside a timeline that
//  moves ten times a second. Each button claimed the id its `.focused` offered,
//  and a control under an offer declined the render memo, wherever the offer
//  was planted — so no row could be kept, and every button was drawn again at
//  every entry of the timeline beside it.
//
//  An offer planted inside the memo storing the control is served with the
//  control, so it is stored now, its registration and its binding made again on
//  every hit. The rest of these tests are the ways a kept button could go wrong
//  without a pixel changing: its region left where it was drawn, its action or
//  its state the one it was stored with, its binding to the focus lost.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Observation
import Testing

@testable import TUIApp
@testable import TUICore
import TUIEffects
@testable import TUIFoundation
import TUIGrid
@testable import TUITesting
@testable import TUITestSupport
@testable import TUIView

/// A game in the grid: `Equatable`, so `ForEach` keeps each row by its value.
private struct Game: Identifiable, Equatable {
    let id: Int
    var name: String { "game \(id)" }
}

/// What the app holds outside its views, as an app's model does.
@MainActor
@Observable
private final class Launch {
    var games = (0..<29).map(Game.init)
    /// Drawn above the grid, which moves it down a row.
    var showsHeader = false
    /// Read into each button's action by value when the grid's body runs.
    var mode = "a"
    var disabled: Int?
    /// Each action that ran: the mode its closure was made with, and the game.
    var played: [String] = []
}

/// The launcher: the grid, and the timeline beside it.
private struct Launcher: View {
    let launch: Launch
    @FocusState private var chosen: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 2) {
                Text(verbatim: "chosen \(chosen.map(String.init) ?? "none")")
                Button("jump") { chosen = 12 }
            }
            if launch.showsHeader { Text(verbatim: "header") }
            HStack(alignment: .top) {
                ScrollView {
                    grid
                }
                .frame(width: 50, height: 6)
                TimelineView(.animation(minimumInterval: 0.1)) { context in
                    Text(verbatim: "t \(Int(context.date.timeIntervalSinceReferenceDate * 10) % 1000)")
                }
            }
        }
    }

    private var grid: some View {
        let mode = launch.mode
        let disabled = launch.disabled
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 12))], spacing: 0) {
            ForEach(launch.games) { game in
                Button(game.name) { launch.played.append("\(mode)-\(game.id)") }
                    .disabled(disabled == game.id)
                    .focused($chosen, equals: game.id)
            }
        }
    }
}

@MainActor
@Suite("A grid of buttons beside a timeline")
struct ButtonGridBesideTimelineTests {
    private func launcher(_ launch: Launch) -> TestApp {
        let app = TestApp(width: 80, height: 24) { Launcher(launch: launch) }
        _ = app.screen
        return app
    }

    /// Moves the timeline to its next entry and draws it.
    private func tick(_ app: TestApp) {
        app.advance(by: .milliseconds(100))
        _ = app.screen
    }

    @Test("The buttons are kept while the timeline beside them moves")
    func buttonsAreKeptBetweenEntries() {
        let app = launcher(Launch())
        tick(app)
        let before = app.headless.renderCache.rowWork
        let entries = 10
        for _ in 0..<entries { tick(app) }
        let after = app.headless.renderCache.rowWork
        // The timeline and the button that holds the focus are drawn again:
        // nothing else moved.
        #expect(
            after.rendered - before.rendered <= 3 * entries,
            "\(after.rendered - before.rendered) subtrees drawn again over \(entries) entries")
        #expect(
            after.servedDrawing - before.servedDrawing >= 10 * entries,
            "only \(after.servedDrawing - before.servedDrawing) kept over \(entries) entries")
    }

    @Test("A kept button is clicked where the grid has moved it")
    func clickFollowsAMovedGrid() throws {
        let launch = Launch()
        let app = launcher(launch)
        for _ in 0..<3 { tick(app) }
        let row = try #require(app.screen.location(of: "game 7")).y
        launch.showsHeader = true
        tick(app)
        #expect(try #require(app.screen.location(of: "game 7")).y == row + 1, "the header moved nothing")
        try app.click("game 7")
        try app.click("game 4")
        #expect(launch.played == ["a-7", "a-4"])
    }

    @Test("A kept button is clicked where the scroll view has scrolled it")
    func clickFollowsAScrolledGrid() throws {
        let launch = Launch()
        let app = launcher(launch)
        for _ in 0..<3 { tick(app) }
        let before = try #require(app.screen.location(of: "game 16"))
        try app.scroll(.down, by: 1, over: "game 7")
        tick(app)
        let after = try #require(app.screen.location(of: "game 16"))
        #expect(after.y < before.y, "the grid did not scroll")
        try app.click("game 16")
        // Where game 16 was drawn before the scroll is the game as many rows of
        // three on.
        let moved = 16 + 3 * (before.y - after.y)
        app.click(at: CellPoint(x: before.x + 2, y: before.y))
        #expect(launch.played == ["a-16", "a-\(moved)"])
    }

    @Test("A kept button runs the action its grid made last")
    func actionIsTheLatest() throws {
        let launch = Launch()
        let app = launcher(launch)
        for _ in 0..<3 { tick(app) }
        try app.click("game 5")
        launch.mode = "b"
        tick(app)
        try app.click("game 5")
        #expect(launch.played == ["a-5", "b-5"])
    }

    @Test("A kept button disabled later takes no click and no focus")
    func disablingReachesAKeptButton() throws {
        let launch = Launch()
        let app = launcher(launch)
        for _ in 0..<3 { tick(app) }
        launch.disabled = 5
        tick(app)
        try app.click("game 5")
        #expect(launch.played.isEmpty, "the disabled button ran: \(launch.played)")
        try app.click("jump")
        tick(app)
        #expect(app.screen.contains("chosen 12"))
        // Back through the grid from 12: 11, 10 … 6, then 4, past 5.
        app.press(.tab, modifiers: .shift, times: 7)
        tick(app)
        #expect(app.screen.contains("chosen 4"), "\(app.screen.lines.first ?? "")")
        launch.disabled = nil
        tick(app)
        try app.click("game 5")
        #expect(launch.played == ["a-5"])
    }

    @Test("A click where a removed button was reaches the button there now")
    func removalLeavesNoStaleRegion() throws {
        let launch = Launch()
        let app = launcher(launch)
        for _ in 0..<3 { tick(app) }
        let place = try #require(app.screen.location(of: "game 3"))
        launch.games.removeAll { $0.id == 3 }
        tick(app)
        #expect(app.screen.location(of: "game 3") == nil)
        #expect(app.screen.location(of: "game 4") == place)
        app.click(at: CellPoint(x: place.x + 2, y: place.y))
        #expect(launch.played == ["a-4"], "\(launch.played)")
    }

    @Test("The focus state follows Tab and moves the focus over kept buttons")
    func focusBindingSurvivesKeptFrames() throws {
        let launch = Launch()
        let app = launcher(launch)
        for _ in 0..<3 { tick(app) }
        // Written by the app: the binding of a kept button must still be there
        // for the write to find.
        try app.click("jump")
        tick(app)
        #expect(app.screen.contains("chosen 12"))
        app.press(.enter)
        #expect(launch.played == ["a-12"], "Enter did not press the button the app focused")
        // Read by the app: Tab moves to the next kept button, and the state
        // says which.
        app.press(.tab)
        tick(app)
        #expect(app.screen.contains("chosen 13"))
        app.press(.enter)
        #expect(launch.played == ["a-12", "a-13"])
    }
}
