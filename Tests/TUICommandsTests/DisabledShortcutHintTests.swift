//  🖥️ TUI — A Terminal UI framework for Swift
//  DisabledShortcutHintTests.swift
//
//  A disabled menu item still shows its key, dimmed with the rest of its row,
//  as on macOS, and the key does nothing and is listed nowhere.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICommands
@testable import TUIFoundation
import TUITesting

// MARK: - Fixtures

/// What the fixtures' controls did, reachable from an `App`.
private final class Fired: @unchecked Sendable {
    static let shared = Fired()
    var log: [String] = []
}

/// A menu with an item, a check and another item whose keys are switched off
/// and on together.
private struct ItemsApp: App {
    nonisolated(unsafe) static var off = true
    init() {}
    var body: some Scene {
        WindowGroup { Button("PAGE") {} }
            .commandsRemoved()
            .commands {
                CommandMenu("Note") {
                    Button("Archive the Note") { Fired.shared.log.append("archive") }
                        .keyboardShortcut("k", modifiers: .control).disabled(unsafe Self.off)
                    Toggle("Pinned", isOn: .constant(true))
                        .keyboardShortcut("p", modifiers: .control).disabled(unsafe Self.off)
                    Button("Other") {}
                }
            }
    }
}

/// Two items under one shortcut, one of them switched off.
private struct PairApp: App {
    nonisolated(unsafe) static var firstIsOff = true
    init() {}
    var body: some Scene {
        WindowGroup { Text("PAGE") }
            .commandsRemoved()
            .commands {
                CommandMenu("Note") {
                    VStack(alignment: .leading, spacing: 0) {
                        Button("First") { Fired.shared.log.append("first") }.disabled(unsafe Self.firstIsOff)
                        Button("Second") { Fired.shared.log.append("second") }.disabled(unsafe !Self.firstIsOff)
                    }
                    .keyboardShortcut("k", modifiers: .control)
                }
            }
    }
}

// MARK: - Tests

@MainActor
@Suite("A disabled control's shortcut is shown, and does nothing", .serialized)
struct DisabledShortcutHintTests {
    private func launched(off: Bool) -> TestApp {
        Fired.shared.log = []
        unsafe ItemsApp.off = off
        let app = TestApp(ItemsApp(), width: 50, height: 24)
        app.advance(by: .milliseconds(40))
        return app
    }

    private func openMenu(in app: TestApp) {
        app.press(KeyEvent(key: .character("n"), alt: true))
        app.advance(by: .milliseconds(40))
    }

    @Test("A disabled item, and a disabled check, keep their keys, in a menu as wide as when they're enabled")
    func shownInTheMenu() throws {
        let disabled = launched(off: true)
        openMenu(in: disabled)
        let off = disabled.screen.lines
        #expect(off.contains { $0.contains("Archive the Note ⌃K") }, "\(disabled.screen)")
        #expect(off.contains { $0.contains("Pinned") && $0.contains("⌃P") }, "\(disabled.screen)")
        let on = launched(off: false)
        openMenu(in: on)
        #expect(on.screen.lines == off, "on:\n\(on.screen)\noff:\n\(disabled.screen)")
    }

    @Test("Its key is dimmed as its title is")
    func dimmed() throws {
        let app = launched(off: true)
        openMenu(in: app)
        let title = try #require(app.screen.style(of: "Archive"))
        let key = try #require(app.screen.style(of: "⌃K"))
        let live = try #require(app.screen.style(of: "Other"))
        #expect(key.foreground == title.foreground)
        #expect(key.foreground != live.foreground)
    }

    @Test("Its key does nothing, and the list of keys doesn't name it")
    func notInForce() {
        let app = launched(off: true)
        #expect(!app.press(KeyEvent(key: .character("k"), ctrl: true)))
        #expect(Fired.shared.log.isEmpty)
        app.press(KeyEvent(key: .f1))
        app.advance(by: .milliseconds(40))
        #expect(app.screen.contains("Keyboard Shortcuts"), "sanity: \(app.screen)")
        #expect(!app.screen.contains("⌃K") && !app.screen.contains("⌃P"), "\(app.screen)")
    }

    @Test("A shortcut written round two controls is the enabled one's, whichever comes first", arguments: [true, false])
    func containerPlanted(firstIsOff: Bool) {
        Fired.shared.log = []
        unsafe PairApp.firstIsOff = firstIsOff
        let app = TestApp(PairApp(), width: 50, height: 12)
        app.advance(by: .milliseconds(40))
        openMenu(in: app)
        let named = app.screen.lines.filter { $0.contains("⌃K") }
        #expect(named.count == 1 && named[0].contains(firstIsOff ? "Second" : "First"), "\(app.screen)")
        app.press(KeyEvent(key: .character("k"), ctrl: true))
        #expect(Fired.shared.log == [firstIsOff ? "second" : "first"])
    }

    @Test("A disabled default button and a disabled toolbar button draw as they do with no shortcut")
    func buttonsLookTheSame() {
        func drawn(_ shortcut: KeyboardShortcut?) -> [String] {
            let app = TestApp(width: 50, height: 10) {
                VStack {
                    if let shortcut {
                        Button("Send") {}.keyboardShortcut(shortcut).disabled(true)
                    } else {
                        Button("Send") {}.disabled(true)
                    }
                    Button("Other") {}
                }
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        if let shortcut {
                            Button("Share") {}.keyboardShortcut(shortcut).disabled(true)
                        } else {
                            Button("Share") {}.disabled(true)
                        }
                    }
                }
            }
            app.advance(by: .milliseconds(40))
            return app.screen.lines
        }
        let plain = drawn(nil)
        #expect(plain.contains { $0.contains("Share") }, "\(plain)")
        #expect(drawn(KeyboardShortcut("j", modifiers: .control)) == plain)
        #expect(drawn(.defaultAction) == plain)
    }
}
