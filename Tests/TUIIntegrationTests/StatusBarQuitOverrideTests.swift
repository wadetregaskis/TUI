//  🖥️ TUI — A Terminal UI framework for Swift
//  StatusBarQuitOverrideTests.swift
//
//  A status-bar item named by the quit key takes the quit key, whichever key
//  that is (StatusBarGuide, "Overriding ⌃Q quit"): an app's own action in
//  place of the quit, driven through a running app's input chain.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIApp
@testable import TUIFoundation
import TUITesting
import TUIView

@MainActor
@Suite("A status-bar item named by the quit key takes it")
struct StatusBarQuitOverrideTests {
    /// How many times an item's action ran.
    private final class Runs {
        var times = 0
    }

    /// A page with one item, `shortcut`, whose action counts in `runs` (no
    /// action where `runs` is `nil`).
    private struct Page: View {
        let shortcut: String
        let runs: Runs?

        var body: some View {
            Text("Page")
                .statusBarItems {
                    if let runs {
                        StatusBarItem(shortcut: shortcut, label: "close") { runs.times += 1 }
                    } else {
                        StatusBarItem(shortcut: shortcut, label: "close")
                    }
                }
        }
    }

    /// The page in an app whose quit key is `quit`.
    private struct PageApp: App {
        var page = Page(shortcut: "", runs: nil)
        var quit = QuitShortcut.ctrlQ

        var body: some Scene {
            WindowGroup { page }.quitShortcut(quit)
        }
    }

    private func app(shortcut: String, runs: Runs?, quit: QuitShortcut = .ctrlQ) -> TestApp {
        let app = TestApp(PageApp(page: Page(shortcut: shortcut, runs: runs), quit: quit), width: 60, height: 6)
        _ = app.screen
        return app
    }

    @Test("Shortcut.quit's item runs on ⌃Q, and the app does not quit")
    func controlQ() {
        let runs = Runs()
        let app = app(shortcut: Shortcut.quit, runs: runs)
        app.press(.character("q"), modifiers: .control)
        #expect(runs.times == 1)
        #expect(!app.hasRequestedQuit)
    }

    @Test("An item named by the quit key with no action leaves the quit to quit")
    func informational() {
        let app = app(shortcut: Shortcut.quit, runs: nil)
        app.press(.character("q"), modifiers: .control)
        #expect(app.hasRequestedQuit)
    }

    @Test("Under quitShortcut .q the item named q takes q and Shift-Q, as the quit key does")
    func bareQ() {
        let runs = Runs()
        let app = app(shortcut: "q", runs: runs, quit: .q)
        app.press(.character("q"))
        app.press(.character("Q"))
        #expect(runs.times == 2, "Shift-Q quits under .q, so its override takes it too")
        #expect(!app.hasRequestedQuit)
    }

    @Test("Under quitShortcut .q an item for ⌃Q is not the quit key's: q still quits")
    func otherKeysItem() {
        let runs = Runs()
        let app = app(shortcut: Shortcut.quit, runs: runs, quit: .q)
        app.press(.character("q"))
        #expect(app.hasRequestedQuit)
        #expect(runs.times == 0)
    }

    @Test("Under quitShortcut .ctrlQ an item for q takes q alone, never ⌃Q")
    func bareItemIsNotTheChord() {
        let runs = Runs()
        let app = app(shortcut: "q", runs: runs)
        app.press(.character("q"), modifiers: .control)
        #expect(runs.times == 0)
        #expect(app.hasRequestedQuit)
    }
}
