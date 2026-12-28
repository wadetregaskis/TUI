//  🖥️ TUI — A Terminal UI framework for Swift
//  SceneBuiltInKeysTests.swift
//
//  `Scene.quitShortcut(_:)` and `Scene.helpKey(_:)`: the two keys TUI claims,
//  moved, taken away, and moved again while the app runs.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIApp
import TUIChrome
@testable import TUIFoundation
import TUITesting

// MARK: - Fixtures

/// A page that names the keys in force, and has a button with help on it.
private struct KeysPage: View {
    @Environment(\.quitShortcut) private var quitShortcut
    @Environment(\.helpKey) private var helpKey

    var body: some View {
        VStack(alignment: .leading) {
            Text(verbatim: "QUIT=\(quitShortcut.shortcutSymbol) \(quitShortcut.label)")
            Text(verbatim: "HELP=\(helpKey.map { "\($0)" } ?? "none")")
            Button("Save") {}.help("Keeps it for good")
        }
        .toolbar { ToolbarItem(placement: .bottomBar) { StatusBar() } }
    }
}

/// An app that says nothing about either key.
private struct PlainApp: App {
    var body: some Scene {
        WindowGroup { KeysPage() }
    }
}

/// An app that states both.
private struct MovedApp: App {
    var quit = QuitShortcut.q
    var help: Key? = .f3

    var body: some Scene {
        WindowGroup { KeysPage() }
            .quitShortcut(quit)
            .helpKey(help)
    }
}

/// An app whose keys are its state, which a view on its page changes.
private struct ChangingApp: App {
    @State private var quit = QuitShortcut.ctrlQ
    @State private var help: Key? = .character("?")

    var body: some Scene {
        WindowGroup {
            VStack(alignment: .leading) {
                KeysPage()
                Button("Move") {
                    quit = QuitShortcut(key: .f8, shortcutSymbol: "F8", label: "leave")
                    help = .f3
                }
                .help("Keeps it for good")
                Button("Remove") { help = nil }.help("Keeps it for good")
            }
        }
        .quitShortcut(quit)
        .helpKey(help)
    }
}

// MARK: - Tests

@MainActor
@Suite("The scene's quit and help keys", .serialized)
struct SceneBuiltInKeysTests {
    private let help = "Keeps it for good"

    private func launched<A: App>(_ app: A) -> TestApp {
        let app = TestApp(app, width: 60, height: 12)
        app.advance(by: .milliseconds(20))
        return app
    }

    private func press(_ key: Key, modifiers: EventModifiers = [], in app: TestApp) {
        app.press(key, modifiers: modifiers)
        app.advance(by: .milliseconds(20))
    }

    /// Whether the line of key hints, which has no `=` in it, says `text`.
    private func barSays(_ text: String, in app: TestApp) -> Bool {
        app.screen.lines.contains { $0.contains(text) && !$0.contains("QUIT=") }
    }

    @Test("⌃Q and ? unless the scene says otherwise")
    func defaults() {
        let app = launched(PlainApp())
        #expect(app.screen.contains("QUIT=⌃Q quit"), "\(app.screen)")
        #expect(barSays("⌃Q quit", in: app), "\(app.screen)")
        press(.character("?"), in: app)
        #expect(app.screen.contains(help), "\(app.screen)")
        press(.character("q"), modifiers: .control, in: app)
        #expect(app.hasRequestedQuit)
        #expect(EnvironmentValues().helpKey == .character("?"))
        #expect(EnvironmentValues().quitShortcut.key == .character("q"))
        #expect(EnvironmentValues().quitShortcut.ctrl)
    }

    @Test("A moved quit key quits, ⌃Q does not, and the bar and a view name it")
    func movedQuitKey() {
        let app = launched(MovedApp())
        #expect(app.screen.contains("QUIT=q quit"), "\(app.screen)")
        #expect(barSays("Q quit", in: app) && !app.screen.contains("⌃Q"), "\(app.screen)")
        press(.character("q"), modifiers: .control, in: app)
        #expect(!app.hasRequestedQuit)
        press(.character("q"), in: app)
        #expect(app.hasRequestedQuit)
    }

    @Test("A moved help key shows the tooltip, and ? does not")
    func movedHelpKey() {
        let app = launched(MovedApp())
        press(.character("?"), in: app)
        #expect(!app.screen.contains(help))
        press(.f3, in: app)
        #expect(app.screen.contains(help), "\(app.screen)")
    }

    @Test("With no help key, no key shows a tooltip")
    func noHelpKey() {
        let app = launched(MovedApp(help: nil))
        #expect(app.screen.contains("HELP=none"))
        for key: Key in [.character("?"), .f3] { press(key, in: app) }
        #expect(!app.screen.contains(help))
    }

    @Test("A key moved while the app runs is the one from then on, for the page too")
    func movedWhileRunning() throws {
        let app = launched(ChangingApp())
        #expect(app.screen.contains("QUIT=⌃Q quit"))
        try app.click("Move")
        app.advance(by: .milliseconds(20))
        #expect(app.screen.contains("QUIT=F8 leave"), "\(app.screen)")
        #expect(barSays("F8 leave", in: app), "\(app.screen)")
        press(.character("q"), modifiers: .control, in: app)
        #expect(!app.hasRequestedQuit)
        press(.f3, in: app)
        #expect(app.screen.contains(help), "\(app.screen)")
        press(.f3, in: app)
        #expect(!app.screen.contains(help))

        try app.click("Remove")
        app.advance(by: .milliseconds(20))
        press(.f3, in: app)
        #expect(!app.screen.contains(help))
        press(.f8, in: app)
        #expect(app.hasRequestedQuit)
    }

    @Test("A quit key compares by all four of its parts")
    func comparing() {
        let base = QuitShortcut(key: .f8, shortcutSymbol: "F8", label: "leave")
        let same = QuitShortcut(key: .f8, shortcutSymbol: "F8", label: "leave")
        #expect(ComparableQuitShortcut(base) == ComparableQuitShortcut(same))
        for other in [
            QuitShortcut(key: .f9, shortcutSymbol: "F8", label: "leave"),
            QuitShortcut(key: .f8, ctrl: true, shortcutSymbol: "F8", label: "leave"),
            QuitShortcut(key: .f8, shortcutSymbol: "8", label: "leave"),
            QuitShortcut(key: .f8, shortcutSymbol: "F8", label: "quit"),
        ] {
            #expect(ComparableQuitShortcut(base) != ComparableQuitShortcut(other))
        }
    }
}
