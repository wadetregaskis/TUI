//  🖥️ TUI — A Terminal UI framework for Swift
//  MessageLogCommandTests.swift
//
//  View ▸ Message Log…, where what the app printed is kept: there while the
//  app keeps its output, under a name that says what it shows.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICommands
@testable import TUIFoundation
import TUITesting

/// A page under a menu bar.
private struct PageApp: App {
    init() {}
    var body: some Scene {
        WindowGroup { Text("PAGE") }.commands { CommandMenu("Note") {} }
    }
}

@MainActor
@Suite("View ▸ Message Log…")
struct MessageLogCommandTests {
    @Test("The View menu has it while the app keeps its output, and not otherwise", arguments: [true, false])
    func item(keeps: Bool) {
        let app = TestApp(PageApp(), width: 60, height: 30)
        app.services.keysAfterFrame.keepsOutput = keeps
        app.advance(by: .milliseconds(40))
        app.press(KeyEvent(key: .character("v"), alt: true))
        app.advance(by: .milliseconds(40))
        #expect(app.screen.contains("Redraw"), "sanity: the View menu is open: \(app.screen)")
        #expect(app.screen.contains("Message Log…") == keeps, "\(app.screen)")
        #expect(!app.screen.contains("Output"), "\(app.screen)")
    }
}
