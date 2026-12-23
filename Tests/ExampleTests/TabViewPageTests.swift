//  🖥️ TUI — A Terminal UI framework for Swift
//  TabViewPageTests.swift
//
//  The TabView page's demos.
//
//  Created by Wade Tregaskis
//  License: MIT

// Only where the package can depend on the app (see Package.swift).
#if canImport(Example)

import Foundation
import Testing

@testable import Example
import TUI
import TUITesting

@MainActor
@Suite("The TabView page's demos")
struct TabViewPageTests {
    private func page() -> TestApp { TestApp(width: 120, height: 140) { TabViewPage() } }

    /// The lines a Notifications toggle is on, without what is around them.
    private func toggles(in app: TestApp) -> [String] {
        app.screen.lines.filter { $0.contains("page.tabView.notifications") }
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }

    @Test("Notifications in one demo leaves the other's alone")
    func notifications() throws {
        let app = page()
        try app.click("page.tabView.settings")
        let on = try #require(toggles(in: app).first, "\(app.screen)")
        try app.click("page.tabView.notifications")
        let off = try #require(toggles(in: app).first)
        #expect(off != on, "sanity: the first is off")

        // "Hiding the strip" has the second Settings tab.
        let settings = app.screen.locations(of: "page.tabView.settings")
        app.click(at: try #require(settings.last))
        #expect(settings.count == 2 && toggles(in: app).count == 2, "sanity: both Settings are open: \(app.screen)")
        #expect(toggles(in: app) == [off, on], "\(app.screen)")
    }

    @Test("Its About tab names the version of TUI it runs on")
    func version() throws {
        let app = page()
        try app.click("page.tabView.about")
        #expect(app.screen.contains("TUI · v\(tuiVersion)"), "\(app.screen)")
    }
}

#endif
