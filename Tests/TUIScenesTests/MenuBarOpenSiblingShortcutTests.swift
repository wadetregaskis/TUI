//  🖥️ TUI — A Terminal UI framework for Swift
//  MenuBarOpenSiblingShortcutTests.swift
//
//  Created by LAYERED.work
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICommands
@testable import TUIFoundation
@testable import TUIScenes
import TUITesting

@MainActor
private final class SiblingShortcutLog {
    static let shared = SiblingShortcutLog()
    var entries: [String] = []
}

private struct SiblingShortcutApp: App {
    init() {}
    var body: some Scene {
        WindowGroup {
            Button("PageB") { SiblingShortcutLog.shared.entries.append("page-b") }
                .keyboardShortcut("b", modifiers: .control)
        }
        .commandsRemoved()
        .commands {
            CommandMenu("Alpha") {
                Button("A1") { SiblingShortcutLog.shared.entries.append("a1") }
            }
            CommandMenu("Beta") {
                Button("B1") { SiblingShortcutLog.shared.entries.append("b1") }
                    .keyboardShortcut("b", modifiers: .control)
            }
        }
    }
}

private struct OpenMenuSettingsApp: App {
    init() {}
    var body: some Scene {
        WindowGroup {
            Text("Main")
        }
        .commands {
            CommandMenu("Alpha") {
                Button("A1") {}
            }
        }
        Settings {
            Text("PREFS_BODY")
        }
    }
}

@MainActor
@Suite("MenuBar sibling and scene shortcuts while a menu is open", .serialized)
struct MenuBarOpenSiblingShortcutTests {

    private func shows(_ text: String, in app: TestApp) -> Bool {
        app.screen.lines.dropFirst().contains { $0.contains(text) }
    }

    @Test("Sibling menu shortcut fires and closes the open menu even when the page binds the same key")
    func siblingMenuShortcutFiresAndClosesOpenMenu() {
        SiblingShortcutLog.shared.entries = []
        let app = TestApp(SiblingShortcutApp(), width: 40, height: 12)
        var now: Int64 = 0
        func step() {
            app.frame(atNanos: now)
            now += 20_000_000
        }

        step()
        app.send(KeyEvent(key: .character("b"), ctrl: true))
        step()
        #expect(SiblingShortcutLog.shared.entries == ["page-b"] as [String])

        app.send(KeyEvent(key: .f10))
        step()
        app.send(KeyEvent(key: .down))
        step()
        #expect(shows("A1", in: app), "sanity: Alpha menu is open: \(app.screen.lines)")

        app.send(KeyEvent(key: .character("b"), ctrl: true))
        step()
        #expect(SiblingShortcutLog.shared.entries == ["page-b", "b1"] as [String])
        #expect(!shows("A1", in: app), "sibling shortcut should close the open menu: \(app.screen.lines)")
    }

    @Test("Scene shortcut opens Settings and closes the open menu")
    func sceneShortcutFiresWhileMenuIsOpenAndClosesMenu() {
        let app = TestApp(OpenMenuSettingsApp(), width: 60, height: 16)
        var now: Int64 = 0
        func step() {
            app.frame(atNanos: now)
            now += 20_000_000
        }

        step()
        app.send(KeyEvent(key: .f10))
        step()
        app.send(KeyEvent(key: .down))
        step()
        #expect(shows("Settings", in: app), "sanity: App menu is open: \(app.screen.lines)")

        app.send(KeyEvent(key: .character(","), ctrl: true))
        step()
        step()
        #expect(app.screen.lines.contains { $0.contains("PREFS_BODY") }, "\(app.screen.lines)")
        #expect(!shows("Settings…", in: app), "\(app.screen.lines)")
    }
}
