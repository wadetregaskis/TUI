//  🖥️ TUI — A Terminal UI framework for Swift
//  ToolbarPullDownTests.swift
//
//  A toolbar's pull-down closes when it is disabled, as a `Menu` does, and
//  gives its focus back once.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

@testable import TUIChrome
import TUITesting

@MainActor
@Observable
private final class Page {
    var isOff = false
}

@MainActor
@Suite("A toolbar's pull-down menu")
struct ToolbarPullDownTests {
    @Test("Disabled while its menu is open, it closes, and does not open again when enabled")
    func disabledWhileOpen() throws {
        let page = Page()
        let app = TestApp(width: 40, height: 10) {
            VStack(alignment: .leading) {
                _ToolbarPullDown(label: Text("FORMAT"), items: Button("ITALIC") {}).disabled(page.isOff)
                Button("Other") {}
            }
        }
        try app.click("FORMAT")
        #expect(app.screen.contains("ITALIC"), "\(app.screen)")
        page.isOff = true
        app.advance(by: .milliseconds(20))
        #expect(!app.screen.contains("ITALIC"), "\(app.screen)")
        // The page has the keyboard again.
        app.press(.tab)
        #expect(app.focusedID != nil)
        page.isOff = false
        app.advance(by: .milliseconds(20))
        #expect(!app.screen.contains("ITALIC"), "\(app.screen)")
    }
}
