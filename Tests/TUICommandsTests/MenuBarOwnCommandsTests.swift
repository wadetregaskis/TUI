//  🖥️ TUI — A Terminal UI framework for Swift
//  MenuBarOwnCommandsTests.swift
//
//  The scene's own commands: the app's menu (About, Quit) and the Edit
//  menu's Undo, Redo, Cut, Copy and Paste, each doing what its key does, and
//  `commandsRemoved()` taking them away.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICommands
@testable import TUIFoundation
import TUIPresentation
import TUITesting
import TUITextInput

// MARK: - Fixtures

/// What the page heard, reachable from an `App`.
private final class OwnCommandsProbe: @unchecked Sendable {
    static let shared = OwnCommandsProbe()
    var log: [String] = []
}

/// A focused button that hears the quit key and the Copy command.
private struct ListeningPage: View {
    var body: some View {
        Button("Page") {}
            .onKeyPress("q") {
                OwnCommandsProbe.shared.log.append("q")
                return .ignored
            }
            .copyProbe { OwnCommandsProbe.shared.log.append("copy") }
    }
}

extension View {
    /// Hears the Copy command: `onCopyCommand` where it exists, and on Linux,
    /// which has no `NSItemProvider` payloads and so no `onCopyCommand`, the
    /// clipboard-command modifier it is built on, which hears the same key.
    fileprivate func copyProbe(_ heard: @escaping () -> Void) -> some View {
        #if canImport(UniformTypeIdentifiers)
            onCopyCommand {
                heard()
                return []
            }
        #else
            clipboardCommand("c") { _, _ in
                heard()
                return true
            }
        #endif
    }
}

/// A focused text field, which types whatever key it is given.
private struct FieldApp: App {
    init() {}
    var body: some Scene {
        WindowGroup {
            TextField("Field", text: Binding(get: { "" }, set: { OwnCommandsProbe.shared.log.append("typed \($0)") }))
        }
        .commands { CommandMenu("Note") {} }
    }
}

private struct OwnApp: App {
    init() {}
    var body: some Scene { WindowGroup { ListeningPage() }.commands { CommandMenu("Note") {} } }
}

private struct RemovedOwnApp: App {
    init() {}
    var body: some Scene {
        WindowGroup { ListeningPage() }.commandsRemoved().commands { CommandMenu("Note") {} }
    }
}

private struct ReplacedQuitApp: App {
    init() {}
    var body: some Scene {
        WindowGroup { ListeningPage() }
            .commands {
                CommandGroup(replacing: .appTermination) { Button("Leave") { OwnCommandsProbe.shared.log.append("leave") } }
            }
    }
}

/// The app has commands of its own on ⌘X and ⌘V, a shortcut and a handler
/// around the page, and the page takes only Copy.
private struct OwnKeysApp: App {
    init() {}
    var body: some Scene {
        WindowGroup {
            VStack {
                ListeningPage()
                Button("Clear") { OwnCommandsProbe.shared.log.append("clear") }.keyboardShortcut("x")
            }
            .onKeyPress(phases: .down) { press in
                guard press.key == "v", press.modifiers == .control else { return .ignored }
                OwnCommandsProbe.shared.log.append("heavy")
                return .handled
            }
        }
        .commands { CommandMenu("Note") {} }
    }
}

/// A text field, and a command of the app's on ⌘X.
private struct SharedCutApp: App {
    init() {}
    var body: some Scene {
        WindowGroup {
            VStack {
                TextField("Field", text: Binding(get: { "abc" }, set: { OwnCommandsProbe.shared.log.append("typed \($0)") }))
                Button("Clear") { OwnCommandsProbe.shared.log.append("clear") }.keyboardShortcut("x")
            }
        }
        .commands { CommandMenu("Note") {} }
    }
}

/// Every group of the Edit menu replaced with nothing.
private struct EmptiedEditApp: App {
    init() {}
    var body: some Scene {
        WindowGroup { ListeningPage() }
            .commands {
                CommandGroup(replacing: .undoRedo) {}
                CommandGroup(replacing: .pasteboard) {}
                CommandGroup(replacing: .textEditing) {}
                CommandMenu("Note") {}
            }
    }
}

// MARK: - Tests

@MainActor
@Suite("The scene's own commands", .serialized)
struct MenuBarOwnCommandsTests {
    private var now: Int64 = 0

    /// A fresh app after its first frame, its log cleared.
    private func launched<A: App>(_ app: A, undo: UndoManager? = nil) -> TestApp {
        OwnCommandsProbe.shared.log = []
        let headless = TestApp(app, width: 60, height: 14)
        if let undo { headless.services.undoManager = undo }
        headless.frame(atNanos: 0)
        return headless
    }

    /// Renders a frame after `app`'s last.
    private mutating func frame(_ app: TestApp) {
        now += 20_000_000
        app.frame(atNanos: now)
    }

    private func rows(_ app: TestApp) -> [String] { app.screen.lines }

    /// Opens the menu at `title` from the keyboard and chooses its item at
    /// `downs` places past the first, drawing a frame between each step.
    private mutating func choose(_ title: Int, item downs: Int, in app: TestApp) {
        app.send(KeyEvent(key: .f10))
        frame(app)
        app.send(KeyEvent(key: .down))
        frame(app)
        for _ in 0..<title {
            app.send(KeyEvent(key: .right))
            frame(app)
        }
        for _ in 0..<downs {
            app.send(KeyEvent(key: .down))
            frame(app)
        }
        app.send(KeyEvent(key: .enter))
        frame(app)
    }

    @Test("A scene that declares commands has the app's menu first, the Edit menu and the View menu, before its own")
    func standardMenus() {
        let app = launched(OwnApp())
        let bar = rows(app)[0]
        #expect(bar.hasPrefix(" \(EnvironmentValues().resolvedAboutPanel.name)  Edit  View  Note"), "\(bar)")
    }

    @Test("Quit quits as the quit key does, and sends the focused view no key")
    mutating func quitQuits() {
        let app = launched(OwnApp())
        // The app's menu: About, Settings… (every app has the settings
        // panel since 2026-11-08), then Quit.
        choose(0, item: 2, in: app)
        #expect(app.quitsRequested == 1, "\(rows(app))")
        #expect(OwnCommandsProbe.shared.log.isEmpty, "the page heard no q")
    }

    @Test("With a text field focused, Quit quits and types nothing")
    mutating func quitOverATextField() {
        let app = launched(FieldApp())
        frame(app)
        choose(0, item: 2, in: app)  // past About and Settings…
        #expect(app.quitsRequested == 1, "\(rows(app))")
        #expect(OwnCommandsProbe.shared.log.isEmpty, "the field took no q: \(OwnCommandsProbe.shared.log)")
    }

    @Test("Copy is ⌘C to the focused view, through the scene's command key")
    mutating func copyIsTheCopyCommand() {
        let app = launched(OwnApp())
        // Edit, with no undo manager: Cut, Copy, Paste.
        choose(1, item: 1, in: app)
        #expect(OwnCommandsProbe.shared.log == ["copy"] as [String])
    }

    @Test("Cut, Copy and Paste run no command of the app's on their keys, and don't name its shortcuts' keys")
    mutating func editingItemsLeaveTheAppsCommands() {
        let app = launched(OwnKeysApp())
        frame(app)
        choose(1, item: 0, in: app)
        #expect(OwnCommandsProbe.shared.log.isEmpty, "Cut: \(OwnCommandsProbe.shared.log)")
        choose(1, item: 2, in: app)
        #expect(OwnCommandsProbe.shared.log.isEmpty, "Paste: \(OwnCommandsProbe.shared.log)")
        choose(1, item: 1, in: app)
        #expect(OwnCommandsProbe.shared.log == ["copy"] as [String])
        // The keys themselves are the app's still.
        app.send(KeyEvent(key: .character("x"), ctrl: true))
        app.send(KeyEvent(key: .character("v"), ctrl: true))
        #expect(OwnCommandsProbe.shared.log == ["copy", "clear", "heavy"] as [String])

        app.send(KeyEvent(key: .f10))
        frame(app)
        app.send(KeyEvent(key: .down))
        frame(app)
        app.send(KeyEvent(key: .right))
        frame(app)
        #expect(rows(app).contains { $0.contains("Cut") && !$0.contains("⌃X") }, "\(rows(app))")
        #expect(rows(app).contains { $0.contains("Copy") && $0.contains("⌃C") }, "\(rows(app))")
    }

    @Test("With a text field focused, Cut cuts its selection, though the app has a command on ⌘X")
    mutating func cutFromATextField() {
        let app = launched(SharedCutApp())
        frame(app)
        app.send(KeyEvent(key: .end))
        app.send(KeyEvent(key: .left, shift: true))
        frame(app)
        choose(1, item: 0, in: app)
        #expect(OwnCommandsProbe.shared.log == ["typed ab"] as [String])
    }

    @Test("Undo undoes on the app's undo manager, showing the scene's undo key")
    mutating func undo() {
        let undo = UndoManager()
        final class Count: @unchecked Sendable { var value = 1 }
        let count = Count()
        let app = launched(OwnApp(), undo: undo)
        undo.registerUndo(withTarget: count) { $0.value = 0 }
        frame(app)
        app.send(KeyEvent(key: .f10))
        frame(app)
        app.send(KeyEvent(key: .down))
        frame(app)
        app.send(KeyEvent(key: .right))
        frame(app)
        #expect(rows(app).contains { $0.contains("Undo") && $0.contains("⌃Z") }, "\(rows(app))")
        app.send(KeyEvent(key: .enter))
        frame(app)
        #expect(count.value == 0)
    }

    @Test("With nothing to undo, Undo and Redo are disabled, and the highlight starts past them")
    mutating func nothingToUndo() {
        let app = launched(OwnApp(), undo: UndoManager())
        // Edit: Undo and Redo disabled, so the highlight starts on Cut, and one
        // Down is Copy.
        choose(1, item: 1, in: app)
        #expect(OwnCommandsProbe.shared.log == ["copy"] as [String])
    }

    @Test("About shows an alert naming the app")
    mutating func about() {
        let app = launched(OwnApp())
        choose(0, item: 0, in: app)
        frame(app)
        #expect(rows(app).dropFirst().contains { $0.contains(EnvironmentValues().resolvedAboutPanel.name) }, "\(rows(app))")
        #expect(rows(app).contains { $0.contains("OK") }, "\(rows(app))")
    }

    @Test("The app's menu takes no Alt letter: Alt-E is Edit's, whatever the app is called")
    mutating func appMenuHasNoLetter() {
        let app = launched(OwnApp())
        app.send(KeyEvent(key: .character(Character(EnvironmentValues().resolvedAboutPanel.name.prefix(1).lowercased())), alt: true))
        frame(app)
        #expect(!rows(app).dropFirst().contains { $0.contains("About") }, "\(rows(app))")
        app.send(KeyEvent(key: .escape))
        frame(app)
        app.send(KeyEvent(key: .character("e"), alt: true))
        frame(app)
        #expect(rows(app).contains { $0.contains("Copy") }, "\(rows(app))")
    }

    @Test("commandsRemoved takes the scene's own commands away")
    func removed() {
        let app = launched(RemovedOwnApp())
        let bar = rows(app)[0]
        #expect(bar.hasPrefix(" Note"), "\(bar)")
        #expect(!bar.contains("Edit"), "\(bar)")
    }

    @Test("A menu whose every group is replaced with nothing is not in the bar")
    func emptiedMenuLeavesTheBar() {
        let app = launched(EmptiedEditApp())
        let bar = rows(app)[0]
        // View stays: every View menu holds the accessibility checks
        // (`CommandGroupPlacement.accessibility`), which this app keeps.
        #expect(bar.hasPrefix(" \(EnvironmentValues().resolvedAboutPanel.name)  View  Note"), "\(bar)")
        #expect(!bar.contains("Edit"), "\(bar)")
    }

    @Test("A replacement takes Quit's place")
    mutating func replacedQuit() {
        let app = launched(ReplacedQuitApp())
        choose(0, item: 2, in: app)  // past About and Settings…
        #expect(OwnCommandsProbe.shared.log == ["leave"] as [String])
    }
}
