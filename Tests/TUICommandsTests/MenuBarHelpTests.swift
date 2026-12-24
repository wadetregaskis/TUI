//  🖥️ TUI — A Terminal UI framework for Swift
//  MenuBarHelpTests.swift
//
//  The scene's own Help menu: Show Tooltips, whether tooltips show at all,
//  and Show All Tooltips (⌥?), every one on the screen at once — each enabled
//  only where a view on the screen has help.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICommands
@testable import TUIFoundation
import TUITesting
import TUITextInput

// MARK: - Fixtures

/// A focused button with help, and a text with help, under a menu bar.
private struct HelpfulApp: App {
    init() {}
    var body: some Scene {
        WindowGroup {
            VStack {
                Button("PAGE") {}.help("Explains the button")
                Text("LABEL").help("Explains the label")
            }
        }
        .commands { CommandMenu("Note") {} }
    }
}

/// A page whose focused button hears every key itself.
private struct KeyHungryApp: App {
    init() {}
    var body: some Scene {
        WindowGroup {
            VStack {
                Button("PAGE") {}.help("Explains the button")
                    .onKeyPress(phases: .down) { _ in
                        FieldProbe.shared.text += "k"
                        return .handled
                    }
                Text("LABEL").help("Explains the label")
            }
        }
        .commands { CommandMenu("Note") {} }
    }
}

/// An app with help of its own on F1, and a command on F5.
private struct OwnKeysApp: App {
    init() {}
    var body: some Scene {
        WindowGroup { Text("PAGE") }
            .commands {
                CommandGroup(before: .help) {
                    Button("My Help") {}.keyboardShortcut(KeyEquivalent("\u{F704}"), modifiers: [])
                }
                CommandMenu("Note") {
                    Button("Refresh") {}.keyboardShortcut(KeyEquivalent("\u{F708}"), modifiers: [])
                }
            }
    }
}

/// The same with no help anywhere.
private struct HelplessApp: App {
    init() {}
    var body: some Scene {
        WindowGroup { Button("PAGE") {} }
            .commands { CommandMenu("Note") {} }
    }
}

/// Two pages, of which the first has help and the second none.
private struct TurningApp: App {
    @State private var page = 0
    init() {}
    var body: some Scene {
        WindowGroup {
            if page == 0 {
                Button("TURN") { page = 1 }.help("Turns the page")
            } else {
                Button("LAST") {}
            }
        }
        .commands { CommandMenu("Note") {} }
    }
}

/// What a field typed, reachable from an `App`.
private final class FieldProbe: @unchecked Sendable {
    static let shared = FieldProbe()
    var text = ""
}

/// A focused text field with help.
private struct FieldHelpApp: App {
    init() {}
    var body: some Scene {
        WindowGroup {
            TextField("Name", text: Binding(get: { FieldProbe.shared.text }, set: { FieldProbe.shared.text = $0 }))
                .help("Explains the field")
        }
        .commands { CommandMenu("Note") {} }
    }
}

// MARK: - Tests

@MainActor
@Suite("The Help menu's tooltips", .serialized)
struct MenuBarHelpTests {
    private var now: Int64 = 0

    private mutating func frame(_ app: TestApp) {
        now += 20_000_000
        app.frame(atNanos: now)
    }

    private func shows(_ text: String, _ app: TestApp) -> Bool {
        app.screen.contains(text)
    }

    private mutating func launched<A: App>(_ app: A) -> TestApp {
        let headless = TestApp(app, width: 60, height: 16)
        frame(headless)
        frame(headless)
        return headless
    }

    /// Opens the Help menu, the bar's last, and chooses its tooltip item `downs`
    /// places past the first enabled one, Keyboard Shortcuts being above them.
    private mutating func chooseHelp(item downs: Int, in app: TestApp) {
        app.send(KeyEvent(key: .f10))
        frame(app)
        app.send(KeyEvent(key: .down))
        frame(app)
        app.send(KeyEvent(key: .left))
        frame(app)
        for _ in 0...downs {
            app.send(KeyEvent(key: .down))
            frame(app)
        }
        app.send(KeyEvent(key: .enter))
        frame(app)
        frame(app)
    }

    @Test("The bar has a Help menu holding Show Tooltips, checked, and Show All Tooltips with ⌥?")
    mutating func helpMenu() {
        let app = launched(HelpfulApp())
        #expect(app.screen.styledLines[0].stripped.contains("Help"), "\(app.screen.styledLines[0].stripped)")
        app.send(KeyEvent(key: .f10))
        frame(app)
        app.send(KeyEvent(key: .down))
        frame(app)
        app.send(KeyEvent(key: .left))
        frame(app)
        let rows = app.screen.lines
        #expect(rows.contains { $0.contains("Show Tooltips") && $0.contains("■") }, "\(rows)")
        #expect(rows.contains { $0.contains("Show All Tooltips") && $0.contains("⌥?") }, "\(rows)")
    }

    @Test("Where the app has F1 and F5, no item of TUI's names them")
    func appsOwnKeysAreNotNamedTwice() {
        let app = TestApp(OwnKeysApp(), width: 90, height: 24)
        _ = app.screen
        app.press(.f10)
        app.press(.down)
        for _ in 0..<8 where !app.screen.contains("My Help") { app.press(.right) }
        let help = app.screen.lines
        #expect(help.contains { $0.contains("My Help") && $0.contains("F1") }, "\(app.screen)")
        #expect(help.contains { $0.contains("Keyboard Shortcuts") && !$0.contains("F1") }, "\(app.screen)")
        for _ in 0..<8 where !app.screen.contains("Redraw") { app.press(.right) }
        #expect(app.screen.lines.contains { $0.contains("Redraw") && !$0.contains("F5") }, "\(app.screen)")
    }

    @Test("Show All Tooltips shows every view's help at once, and then reads Hide All Tooltips")
    mutating func showAll() {
        let app = launched(HelpfulApp())
        app.services.tooltipState.showsAllTooltips = false
        #expect(!shows("Explains the label", app), "sanity: no tooltip yet")
        chooseHelp(item: 1, in: app)
        #expect(shows("Explains the label", app) && shows("Explains the button", app), "\(app.screen.lines)")
        app.send(KeyEvent(key: .f10))
        frame(app)
        app.send(KeyEvent(key: .down))
        frame(app)
        app.send(KeyEvent(key: .left))
        frame(app)
        #expect(shows("Hide All Tooltips", app), "\(app.screen.lines)")
        app.send(KeyEvent(key: .escape))
        frame(app)
    }

    @Test("⌥? shows every tooltip, and again hides them; ? alone still reveals the focused view's")
    mutating func optionHelpKey() {
        let app = launched(HelpfulApp())
        #expect(app.send(KeyEvent(key: .character("?"), alt: true)))
        frame(app)
        #expect(shows("Explains the label", app), "\(app.screen.lines)")
        app.send(KeyEvent(key: .character("?"), alt: true))
        frame(app)
        frame(app)
        #expect(!shows("Explains the label", app), "\(app.screen.lines)")
        app.send(KeyEvent(key: .character("?")))
        frame(app)
        #expect(shows("Explains the button", app), "\(app.screen.lines)")
        #expect(!shows("Explains the label", app), "\(app.screen.lines)")
    }

    /// Ghostty's default composes with Option: ⌥⇧/ arrives as `¿` with the
    /// key it was made on, `?` (2026-10-29: the chord was tried only in the
    /// shortcut registry, which has no ⌥? — the help key is the input
    /// chain's own — so it rang the bell).
    @Test("⌥? that Option composed into ¿ shows every tooltip too")
    mutating func composedOptionHelpKey() {
        let app = launched(HelpfulApp())
        let composed = KeyEvent(
            key: .character("¿"), shift: false, pasteAttachments: [], optionComposedKey: .character("?"))
        #expect(app.send(composed))
        frame(app)
        #expect(shows("Explains the label", app), "\(app.screen.lines)")
    }

    @Test("Shift-F1 shows every tooltip, and again hides them, where Option does not arrive")
    mutating func shiftF1() {
        let app = launched(HelpfulApp())
        #expect(app.send(KeyEvent(key: .f1, shift: true)))
        frame(app)
        #expect(shows("Explains the label", app), "\(app.screen.lines)")
        app.send(KeyEvent(key: .f1, shift: true))
        frame(app)
        frame(app)
        #expect(!shows("Explains the label", app), "\(app.screen.lines)")
    }

    /// Shift-F1 is the chain's last resort: a handler of the app's on the
    /// focused view hears it first, and keeps it.
    @Test("An app's own handler on Shift-F1 takes it before Show All Tooltips")
    mutating func shiftF1GivesWay() {
        FieldProbe.shared.text = ""
        let app = launched(KeyHungryApp())
        app.send(KeyEvent(key: .f1, shift: true))
        frame(app)
        #expect(FieldProbe.shared.text == "k")
        #expect(!shows("Explains the label", app), "\(app.screen.lines)")
    }

    @Test("Inside a text field, which types ?, ⌥? still shows every tooltip, typing nothing")
    mutating func optionHelpKeyInAField() {
        FieldProbe.shared.text = ""
        let app = launched(FieldHelpApp())
        #expect(app.send(KeyEvent(key: .character("?"), alt: true)))
        frame(app)
        #expect(shows("Explains the field", app), "\(app.screen.lines)")
        #expect(FieldProbe.shared.text.isEmpty)
    }

    @Test("With Show Tooltips off, the help key reveals nothing, and ⌥? shows nothing")
    mutating func showTooltipsOff() {
        let app = launched(HelpfulApp())
        chooseHelp(item: 0, in: app)
        #expect(!app.services.tooltipState.showsTooltips)
        app.send(KeyEvent(key: .character("?")))
        frame(app)
        #expect(!shows("Explains the button", app), "\(app.screen.lines)")
        #expect(!app.send(KeyEvent(key: .character("?"), alt: true)), "nothing to show: the key falls through")
        chooseHelp(item: 0, in: app)
        #expect(app.services.tooltipState.showsTooltips, "Show Tooltips stays enabled to turn them back on")
    }

    /// Opens the Help menu, the bar's last.
    private mutating func openHelp(in app: TestApp) {
        for key in [Key.f10, .down, .left] {
            app.send(KeyEvent(key: key))
            frame(app)
        }
    }

    @Test("In an app that has shown no view with help, the Help menu has no tooltip items, and ⌥? does nothing")
    mutating func noTooltipsNoItems() {
        let app = launched(HelplessApp())
        openHelp(in: app)
        #expect(shows("Keyboard Shortcuts", app), "sanity: the Help menu is open: \(app.screen.lines)")
        #expect(!shows("Tooltips", app), "\(app.screen.lines)")
        app.send(KeyEvent(key: .escape))
        frame(app)
        #expect(!app.send(KeyEvent(key: .character("?"), alt: true)))
    }

    @Test("Once a page has had help the items stay, disabled on a page with none")
    mutating func itemsStay() {
        let app = launched(TurningApp())
        app.send(KeyEvent(key: .enter))
        frame(app)
        frame(app)
        #expect(shows("LAST", app), "sanity: the page without help: \(app.screen.lines)")
        openHelp(in: app)
        #expect(shows("Show Tooltips", app) && shows("Show All Tooltips", app), "\(app.screen.lines)")
        app.send(KeyEvent(key: .escape))
        frame(app)
        chooseHelp(item: 0, in: app)
        #expect(app.services.tooltipState.showsTooltips, "Show Tooltips was disabled")
        #expect(!app.services.tooltipState.showsAllTooltips)
    }

    @Test("With tooltips off, the switch is there whatever the app has shown")
    mutating func switchIsAlwaysThereWhenOff() {
        let app = launched(HelplessApp())
        app.services.tooltipState.showsTooltips = false
        app.services.appState.setNeedsRender()
        frame(app)
        chooseHelp(item: 0, in: app)
        #expect(app.services.tooltipState.showsTooltips, "\(app.screen.lines)")
    }
}
