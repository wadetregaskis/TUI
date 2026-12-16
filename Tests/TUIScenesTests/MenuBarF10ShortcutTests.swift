//  🖥️ TUI — A Terminal UI framework for Swift
//  MenuBarF10ShortcutTests.swift
//
//  An app's keyboard shortcut on F10 runs, rather than F10 lighting the menu
//  bar (the owner's ruling Q1215-TABKEY, 2026-12-15: "app shortcuts win over
//  built-in ones, in general"). F10 is a function key, but a key equivalent
//  all the same: SwiftUI names it `KeyEquivalent("\u{F70D}")`.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUICommands
@testable import TUIFoundation
@testable import TUIScenes
import TUITesting

/// How many times the app's F10 shortcut ran.
private final class F10Count: @unchecked Sendable {
    var value = 0
}

/// An app with a menu bar, whose page binds F10 when `bindsF10` says so.
private struct F10App: App {
    let count: F10Count
    let bindsF10: Bool
    init() { self.init(count: F10Count(), bindsF10: false) }
    init(count: F10Count, bindsF10: Bool) {
        self.count = count
        self.bindsF10 = bindsF10
    }
    var body: some Scene {
        WindowGroup {
            VStack {
                Button("Act") { count.value += 1 }
                    .keyboardShortcut(bindsF10 ? KeyboardShortcut(KeyEquivalent("\u{F70D}"), modifiers: []) : nil)
                Text("page")
            }
        }
        .commands { CommandMenu("Note") { Button("Jot") {} } }
    }
}

@MainActor
@Suite("An app's shortcut on F10 and the menu bar")
struct MenuBarF10ShortcutTests {
    /// Whether the menu bar's first menu opened: F10 lit the bar, and Down
    /// opened the menu under its first title, which lists its items.
    private func menuOpens(_ app: TestApp) -> Bool {
        app.press(.down)
        return app.screen.lines.joined(separator: "\n").contains("About")
    }

    /// The rows of F1's list of shortcuts.
    private func shortcutList(_ app: TestApp) -> String {
        app.press(.f1)
        let listed = app.screen.lines.joined(separator: "\n")
        app.press(.escape)
        return listed
    }

    @Test("F10 runs the app's shortcut on it, and the menu bar stays dark")
    func appShortcutOnF10() {
        let count = F10Count()
        let app = TestApp(F10App(count: count, bindsF10: true), width: 60, height: 30)
        #expect(app.press(.f10))
        #expect(count.value == 1)
        #expect(!menuOpens(app))
    }

    @Test("F1's list names F10 for the menu bar only where the app doesn't bind it")
    func listNamesF10() {
        let bound = TestApp(F10App(count: F10Count(), bindsF10: true), width: 60, height: 30)
        #expect(!shortcutList(bound).contains("Menu Bar"))
        let unbound = TestApp(F10App(count: F10Count(), bindsF10: false), width: 60, height: 30)
        #expect(shortcutList(unbound).contains("Menu Bar"))
    }

    @Test("Without the app's shortcut, F10 lights the menu bar")
    func f10LightsTheBar() {
        let count = F10Count()
        let app = TestApp(F10App(count: count, bindsF10: false), width: 60, height: 14)
        #expect(app.press(.f10))
        #expect(count.value == 0)
        #expect(menuOpens(app))
    }
}
