//  🖥️ TUI — A Terminal UI framework for Swift
//  SettingsPanelTabStateTests.swift
//
//  The settings panel's tabs each keep their `@State` and their own scroll
//  position while another is shown, as a `TabView`'s tabs do (the owner's
//  ruling D, 2026-12-14). The panel drew the tab shown under `.id` in one
//  scroll view, so a tab left was started over, and every tab shared one
//  scroll offset: a tab opened at the last one's.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIScenes
import TUITabs
import TUITesting

// MARK: - Fixtures

/// A tab's content: a button counting in its own `@State`, over more rows
/// than the panel shows.
private struct Pane: View {
    let name: String
    @State private var count = 0

    var body: some View {
        VStack(alignment: .leading) {
            Button("\(name) count \(count)") { count += 1 }
            ForEach(0..<40, id: \.self) { Text(verbatim: "\(name) row \($0)") }
        }
    }
}

/// An app whose settings are two such tabs.
private struct TwoPaneSettingsApp: App {
    init() {}
    var body: some Scene {
        WindowGroup { Text("PAGE") }
        Settings {
            TabView {
                Tab("Alpha", systemImage: "a.circle") { Pane(name: "A") }
                Tab("Beta", systemImage: "b.circle") { Pane(name: "B") }
            }
        }
    }
}

// MARK: - Tests

@MainActor
@Suite("The settings panel's tabs keep their state and their scroll position", .serialized)
struct SettingsPanelTabStateTests {
    private var now: Int64 = 0

    private mutating func frame(_ app: TestApp) {
        now += 20_000_000
        app.frame(atNanos: now)
        now += 20_000_000
        app.frame(atNanos: now)
    }

    /// The app, launched with the panel open on its first tab.
    private mutating func opened() -> TestApp {
        let app = TestApp(TwoPaneSettingsApp(), width: 80, height: 22)
        frame(app)
        app.send(KeyEvent(key: .f2))
        frame(app)
        return app
    }

    private mutating func click(_ text: String, in app: TestApp) throws {
        try app.click(text)
        frame(app)
    }

    /// Turns the wheel down `ticks` times over `name`'s third row.
    private mutating func scroll(_ name: String, by ticks: Int, in app: TestApp) throws {
        let row = try #require(app.screen.location(of: "\(name) row 2"), "\(app.screen)")
        app.scroll(.down, by: ticks, at: row)
        frame(app)
    }

    /// The first of `name`'s rows on screen: where its scroll view stands.
    private func firstRow(_ name: String, in app: TestApp) -> Int? {
        let prefix = "\(name) row "
        return app.screen.lines.compactMap { line -> Int? in
            guard let range = line.range(of: prefix) else { return nil }
            return Int(line[range.upperBound...].prefix { $0.isNumber })
        }.min()
    }

    @Test("A tab's @State survives a visit to another tab")
    mutating func stateSurvives() throws {
        let app = opened()
        try click("A count 0", in: app)
        try click("A count 1", in: app)
        #expect(app.screen.contains("A count 2"), "\(app.screen)")
        try click("Beta", in: app)
        #expect(app.screen.contains("B count 0"), "\(app.screen)")
        try click("Alpha", in: app)
        #expect(app.screen.contains("A count 2"), "the first tab kept its count: \(app.screen)")
    }

    @Test("Each tab keeps a scroll position of its own, and a tab opened first starts at its top")
    mutating func scrollPositionsAreEachTabsOwn() throws {
        let app = opened()
        #expect(firstRow("A", in: app) == 0, "\(app.screen)")
        try scroll("A", by: 6, in: app)
        let alpha = try #require(firstRow("A", in: app), "\(app.screen)")
        #expect(alpha > 0, "sanity: the wheel scrolled the first tab: \(app.screen)")
        #expect(app.screen.contains("Beta"), "the strip stays put over the tab it scrolls: \(app.screen)")

        try click("Beta", in: app)
        #expect(firstRow("B", in: app) == 0, "the second tab opens at its top, not at the first's place: \(app.screen)")
        try scroll("B", by: 2, in: app)
        let beta = try #require(firstRow("B", in: app), "\(app.screen)")
        #expect(beta > 0 && beta != alpha, "sanity: the second tab scrolled somewhere else: \(app.screen)")

        try click("Alpha", in: app)
        #expect(firstRow("A", in: app) == alpha, "the first tab is where it was left: \(app.screen)")
        try click("Beta", in: app)
        #expect(firstRow("B", in: app) == beta, "and so is the second: \(app.screen)")
    }
}
