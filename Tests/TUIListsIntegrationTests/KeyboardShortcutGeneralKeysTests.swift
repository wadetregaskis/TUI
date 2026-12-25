//  🖥️ TUI — A Terminal UI framework for Swift
//  KeyboardShortcutGeneralKeysTests.swift
//
//  The keys TUI answers itself, in the list F1 shows: each where it does
//  something, and not where it doesn't, or where the app has it.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICommands
@testable import TUIFoundation
import TUILists
import TUIMenus
import TUIPresentation
import TUITables
import TUITabs
import TUITesting
import TUITextInput

/// A page taller than the window, with a contextual menu on its second button.
private struct TallPageApp: App {
    /// Whether the status bar leaves TUI's own items out.
    nonisolated(unsafe) static var hidesSystemItems = false
    init() {}
    var body: some Scene {
        WindowGroup { TallPage(hidesSystemItems: unsafe Self.hidesSystemItems) }
    }
}

private struct TallPage: View {
    @Environment(\.statusBar) private var statusBar
    let hidesSystemItems: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading) {
                Button("Plain") {}
                Button("With Menu") {}.contextMenu { Button("Inspect") {} }
                ForEach(0..<80, id: \.self) { Text(verbatim: "row \($0)") }
            }
        }
        .onAppear { statusBar?.showSystemItems = !hidesSystemItems }
    }
}

/// Every common key the app's own.
private struct GreedyApp: App {
    init() {}
    var body: some Scene {
        WindowGroup {
            VStack {
                Button("One") {}.keyboardShortcut(KeyEquivalent("\u{F70A}"), modifiers: [])
                Button("Two") {}.keyboardShortcut(.tab, modifiers: .shift)
            }
        }
    }
}

/// The fullest an app of TUI's gets with nothing of its own: a menu bar, help,
/// a page that scrolls, a contextual menu and settings.
private struct EverythingApp: App {
    init() {}
    var body: some Scene {
        WindowGroup {
            ScrollView {
                VStack(alignment: .leading) {
                    Button("With Menu") {}.help("What it does").contextMenu { Button("Inspect") {} }
                    ForEach(0..<80, id: \.self) { Text(verbatim: "row \($0)") }
                }
            }
            .statusBarItems([StatusBarItem(shortcut: "x", label: "Export") {}])
        }
        .commands {
            TextEditingCommands()
            CommandMenu("Note") { Button("Archive") {}.keyboardShortcut("r", modifiers: .control) }
        }
        .aboutPanel(applicationName: "Notes")
    }
}

private struct Row: Identifiable {
    let id: Int
}

@MainActor
@Suite("TUI's own keys in the list F1 shows", .serialized)
struct KeyboardShortcutGeneralKeysTests {
    private func launched<A: App>(
        _ app: A, width: Int = 80, height: Int = 40, locale: String = "en", hidesSystemItems: Bool = false
    ) -> TestApp {
        unsafe TallPageApp.hidesSystemItems = hidesSystemItems
        let app = TestApp(app, width: width, height: height, locale: Locale(identifier: locale))
        app.advance(by: .milliseconds(40))
        return app
    }

    private func press(_ key: Key, shift: Bool = false, in app: TestApp) {
        app.press(KeyEvent(key: key, shift: shift))
        app.advance(by: .milliseconds(40))
    }

    /// The keys the list has beside `title`, first to last.
    private func keys(for title: String, in app: TestApp) -> [String] {
        app.screen.lines.filter { $0.contains("  " + title) }.compactMap { line in
            line.components(separatedBy: "  " + title)[0].components(separatedBy: "  ").last?
                .trimmingCharacters(in: CharacterSet(charactersIn: "│ "))
        }
    }

    @Test("F7 and Shift-F7 are named beside Tab and Shift-Tab, in one row")
    func focusKeys() {
        let app = launched(TallPageApp())
        press(.f1, in: app)
        #expect(keys(for: "Next Control", in: app) == ["⇥ | F7"], "\(app.screen)")
        #expect(keys(for: "Previous Control", in: app) == ["⇧⇥ | ⇧F7"], "\(app.screen)")
    }

    @Test("A key the app has isn't named for the focus")
    func appHasThem() {
        let app = launched(GreedyApp())
        press(.f1, in: app)
        #expect(keys(for: "Next Control", in: app) == ["⇥"], "\(app.screen)")
        #expect(keys(for: "Previous Control", in: app) == ["⇧F7"], "\(app.screen)")
        #expect(app.screen.line(containing: "One")?.contains("F7") == true, "\(app.screen)")
    }

    @Test("⇧F10 is named where the focused view has a contextual menu, and only there")
    func contextMenuKey() {
        let app = launched(TallPageApp())
        press(.f1, in: app)
        #expect(!app.screen.contains("Contextual Menu"), "\(app.screen)")
        press(.escape, in: app)
        press(.tab, in: app)
        press(.f1, in: app)
        #expect(app.screen.line(containing: "Contextual Menu")?.contains("⇧F10") == true, "\(app.screen)")
        press(.escape, in: app)
        press(.f10, shift: true, in: app)
        #expect(app.screen.contains("Inspect"), "and it opens it: \(app.screen)")
    }

    /// The list's line about the contextual menu, over a page of `content` with
    /// the focus on its first stop, once `keys` are pressed.
    private func contextMenuLine(after keys: [Key] = [], _ content: @escaping () -> some View) -> String? {
        let app = TestApp(width: 80, height: 30) { content() }
        app.advance(by: .milliseconds(40))
        for key in keys { press(key, in: app) }
        press(.f1, in: app)
        return app.screen.line(containing: "Contextual Menu")
    }

    @Test("⇧F10 is named on a list's row and a table's with a menu, on a tab with one, and in a text field")
    func contextMenusOfControls() {
        let rows = ["a", "b"]
        #expect(
            contextMenuLine(after: [.down]) {
                List(rows, id: \.self, selection: .constant(nil as String?)) { row in
                    Text(row).contextMenu { Button("Inspect") {} }
                }
            } != nil)
        #expect(
            contextMenuLine(after: [.down]) {
                Table([Row(id: 1)]) { TableColumn("Name") { (row: Row) in Text(verbatim: "row \(row.id)") } }
                    .contextMenu(forSelectionType: Int.self) { _ in Button("Inspect") {} }
            } != nil)
        #expect(contextMenuLine { TextField("Name", text: .constant("")) } != nil)
        for selected in [0, 1] {
            let line = contextMenuLine {
                TabView(selection: .constant(selected)) {
                    Tab("One", value: 0) { Text("1") }.contextMenu { Button("Inspect") {} }
                    Tab("Two", value: 1) { Text("2") }
                }
            }
            #expect((line != nil) == (selected == 0), "\(line ?? "none")")
        }
    }

    @Test("The paging keys are named on a page that scrolls, and only there")
    func pagingKeys() {
        let app = launched(TallPageApp())
        press(.f1, in: app)
        #expect(app.screen.line(containing: "Scroll")?.contains("⇞ ⇟") == true, "\(app.screen)")
        let short = launched(GreedyApp())
        press(.f1, in: short)
        #expect(!short.screen.contains("Scroll"), "\(short.screen)")
    }

    @Test("⇧← and ⇧→ are named in a table too wide for its place, and only there", arguments: [30, 100])
    func sidewaysKeys(width: Int) {
        let app = TestApp(width: width, height: 40) {
            Table([Row(id: 1)], selection: .constant(nil as Int?)) {
                TableColumn("First") { (row: Row) in Text(verbatim: "a\(row.id)") }.width(20)
                TableColumn("Second") { (row: Row) in Text(verbatim: "b\(row.id)") }.width(20)
                TableColumn("Third") { (row: Row) in Text(verbatim: "c\(row.id)") }.width(20)
            }
            .environment(\.horizontalSizeClass, .regular)
        }
        app.advance(by: .milliseconds(40))
        press(.f1, in: app)
        let line = app.screen.line(containing: "Scroll Sideways")
        #expect((line?.contains("⇧← ⇧→") == true) == (width == 30), "\(app.screen)")
        press(.escape, in: app)
        press(.right, shift: true, in: app)
        #expect(app.screen.contains("First") == (width == 100), "and they scroll it: \(app.screen)")
    }

    @Test("They are named for a scroll view around the focus, where it scrolls sideways", arguments: [30, 100])
    func sidewaysKeysOfThePage(width: Int) {
        let app = TestApp(width: width, height: 40) {
            ScrollView(.horizontal) {
                Button("Go") {}.frame(width: 60)
            }
            .environment(\.horizontalSizeClass, .regular)
        }
        app.advance(by: .milliseconds(40))
        press(.f1, in: app)
        let line = app.screen.line(containing: "Scroll Sideways")
        #expect((line?.contains("⇧← ⇧→") == true) == (width == 30), "\(app.screen)")
    }

    @Test("The quit key is named once: by the status bar where it shows it, and here where nothing does")
    func quitKey() {
        for hidesSystemItems in [false, true] {
            let app = launched(TallPageApp(), hidesSystemItems: hidesSystemItems)
            press(.f1, in: app)
            let named = app.screen.lines.filter { $0.contains("⌃Q  ") }
            #expect(named.count == 1, "\(app.screen)")
            #expect(named.first?.contains(hidesSystemItems ? "Quit" : "quit") == true, "\(app.screen)")
        }
    }

    @Test("F6 is named while a notification is up")
    func notificationKey() {
        let app = launched(TallPageApp(), hidesSystemItems: true)
        press(.f1, in: app)
        #expect(!app.screen.contains("F6"), "\(app.screen)")
        press(.escape, in: app)
        app.notificationService.post("Saved", duration: 60)
        app.services.appState.setNeedsRender()
        app.advance(by: .milliseconds(40))
        press(.f1, in: app)
        #expect(app.screen.line(containing: "Notifications")?.contains("F6") == true, "\(app.screen)")
    }

    // French takes one column, as it did before F7 was listed: "Afficher toutes
    // les bulles d’aide" is too wide for two, and the list scrolls.
    @Test("The fullest list fits a terminal of 80 by 24 with nothing scrolled away", arguments: ["en", "de", "ja"])
    func fits(locale: String) {
        let app = launched(EverythingApp(), height: 24, locale: locale)
        press(.f1, in: app)
        for key in ["F1", "F2", "F5", "⇧⇥", "⇧F7", "⇧F10", "⇞ ⇟", "F10", "?", "⇧F1", "⌃Q", "⌃R", "X"] {
            #expect(app.screen.contains(key), "\(key): \(app.screen)")
        }
    }
}
