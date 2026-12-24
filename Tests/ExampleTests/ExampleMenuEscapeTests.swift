//  🖥️ TUI — A Terminal UI framework for Swift
//  ExampleMenuEscapeTests.swift
//
//  A page opened from the Example's menu goes back to it on one Escape, as
//  the PTY walk presses it.
//
//  Created by Wade Tregaskis
//  License: MIT

// Only where the package can depend on the app (see Package.swift).
#if canImport(Example)

import Testing

@testable import Example
import TUI
import TUITesting

@MainActor
@Suite("Escape goes back to the Example's menu", .serialized)
struct ExampleMenuEscapeTests {
    /// The Lists page is `.searchable`, its field above its first list. Opened
    /// from the menu, it started with the focus in the field, which the menu's
    /// list left at the top of the page: the first Escape ended a search no one
    /// had started, and only a second went back (HUNT-ESCAPE).
    @Test("One Escape takes the Lists page, opened from the menu, back to it")
    func listsPage() {
        let app = TestApp(ExampleApp(), width: 140, height: 42)
        app.press(.down, times: DemoPage.lists.rawValue - 1)
        app.press(.enter)
        #expect(app.screen.contains("page.list.searchableSection"), "sanity: the Lists page is open: \(app.screen)")
        app.press(.escape)
        #expect(app.screen.contains("menu.title"), "back on the menu: \(app.screen)")
    }

    /// Back from a page, the cursor is on the entry it was opened from
    /// (`MainMenuPage.focusedEntry`): the next Down goes on from there. The PTY
    /// walk goes down the menu by it.
    @Test("Back on the menu, the cursor is on the entry left from")
    func keepsThePlace() {
        let app = TestApp(ExampleApp(), width: 140, height: 42)
        app.press(.down, times: 3)
        app.press(.enter)
        #expect(!app.screen.contains("menu.title"), "sanity: a page is open: \(app.screen)")
        app.press(.escape)
        #expect(app.screen.contains("menu.title"), "back on the menu: \(app.screen)")
        app.press(.enter)
        #expect(!app.screen.contains("menu.title") && app.screen.contains("menu.item.overlays"), "the entry it left from: \(app.screen)")
    }
}

#endif
