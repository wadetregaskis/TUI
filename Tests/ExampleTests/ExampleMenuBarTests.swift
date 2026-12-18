//  🖥️ TUI — A Terminal UI framework for Swift
//  ExampleMenuBarTests.swift
//
//  The Example's menu bar: no File menu, a Go menu with its keys, the View
//  menu's submenus, and a customizable top bar.
//
//  Created by Wade Tregaskis
//  License: MIT

// Only where the package can depend on the app (see Package.swift).
#if canImport(Example)

import Foundation
import Testing

@testable import Example
import TUI
@testable import TUIFoundation
@testable import TUITesting

@MainActor
@Suite("The Example's menu bar", .serialized)
struct ExampleMenuBarTests {
    /// The Example's string for `key`: in this process its strings are not
    /// registered (another suite reads the keys themselves), so the key.
    private func text(_ key: String) -> String { L(key) }

    private func launched() -> TestApp {
        TestApp(ExampleApp(), width: 120, height: 40)
    }

    /// Opens the menu titled `title` with a click on it: the bar is the top
    /// row, the first place it is looked for.
    private func open(_ title: String, in app: TestApp) throws {
        try app.click(" \(title) ")
    }

    /// The Example opens several windows, so its File menu holds Close and
    /// Close All (owner ruling O9, 2026-10-26).
    @Test("The bar has File, View and Go, and Go shows its keys")
    func goMenu() throws {
        let app = launched()
        let bar = app.screen.lines[0]
        #expect(bar.contains(" View ") && bar.contains(" \(text("commands.go")) "), "\(bar)")
        #expect(bar.contains(" File "), "\(bar)")
        try open(text("commands.go"), in: app)
        #expect(app.screen.line(containing: text("commands.previousPage"))?.contains("⌃B") == true, "\(app.screen)")
        #expect(app.screen.line(containing: text("commands.nextPage"))?.contains("⌃T") == true, "\(app.screen)")
        app.press(.escape)
    }

    @Test("⌃T goes to the next page, and ⌃B back")
    func goKeys() {
        let app = launched()
        let before = app.screen
        app.press(.character("t"), modifiers: .control)
        #expect(app.screen.text != before.text, "a page other than the main menu")
        app.press(.character("b"), modifiers: .control)
        #expect(app.screen.text == before.text, "back on the main menu")
    }

    @Test("View holds TUI's display commands and the text styling toggles, each a submenu")
    func viewSubmenus() throws {
        let app = launched()
        try open("View", in: app)
        let titles = ["Palette", "Border Style", "Control Style", text("commands.textStyling")]
        for title in titles + ["Customise Toolbar"] {
            #expect(app.screen.contains(title), "\(title): \(app.screen)")
        }
        app.press(.escape)
    }

    /// Opens View with a click, goes to the submenu `row` rows down (a menu
    /// opened by a click has no row highlighted: Down highlights the first),
    /// opens it, and returns its rows; then chooses its `item`th option (from
    /// 0), or closes it where `item` is nil.
    private func submenu(row: Int, choosing item: Int?, in app: TestApp) throws -> [String] {
        try open("View", in: app)
        app.press(.down, times: row + 1)
        app.press(.right)
        let shown = app.screen.lines
        guard let item else {
            app.press(.escape, times: 2)
            return shown
        }
        app.press(.down, times: item)
        app.press(.enter)
        return shown
    }

    @Test("View ▸ Palette and Control Style choose into the app's own state; Border Style through the manager")
    func viewSubmenusChoose() throws {
        let app = launched()
        let amber = PaletteRegistry.all[1].name
        let palettes = try submenu(row: 0, choosing: nil, in: app)
        #expect(!palettes.contains { $0.contains("✓") && $0.contains(amber) }, "sanity: \(palettes)")
        _ = try submenu(row: 0, choosing: 1, in: app)
        let chosen = try submenu(row: 0, choosing: nil, in: app)
        #expect(chosen.contains { $0.contains("✓") && $0.contains(amber) }, "the app's palette: \(chosen)")
        _ = try submenu(row: 2, choosing: 2, in: app)
        let styles = try submenu(row: 2, choosing: nil, in: app)
        #expect(styles.contains { $0.contains("✓") && $0.contains("Lines") }, "the app's control style: \(styles)")
        _ = try submenu(row: 1, choosing: 3, in: app)
        let borders = try submenu(row: 1, choosing: nil, in: app)
        #expect(borders.contains { $0.contains("✓") && $0.contains("Heavy") }, "the manager's border: \(borders)")
    }

    /// The Example keeps its palette and control style with `@AppStorage`
    /// (the owner, 2026-11-10): TUI keeps only the choices it holds itself,
    /// and these the app holds.
    @Test("The palette and control style chosen in View are the ones the next launch starts in")
    func paletteAndControlStyleKept() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(
            "example-kept-\(UUID().uuidString)", isDirectory: true)
        let store = JSONFileStorage(fileURL: folder.appendingPathComponent("settings.json"))
        func launchedKeeping() -> TestApp {
            let app = launched()
            app.headless.configureEnvironment { $0.defaultAppStorage = DefaultAppStorage(store) }
            app.press(.escape)
            return app
        }
        let amber = PaletteRegistry.all[1].name
        let first = launchedKeeping()
        _ = try submenu(row: 0, choosing: 1, in: first)
        _ = try submenu(row: 2, choosing: 2, in: first)

        let next = launchedKeeping()
        let palettes = try submenu(row: 0, choosing: nil, in: next)
        #expect(palettes.contains { $0.contains("✓") && $0.contains(amber) }, "the palette kept: \(palettes)")
        let styles = try submenu(row: 2, choosing: nil, in: next)
        #expect(styles.contains { $0.contains("✓") && $0.contains("Lines") }, "the control style kept: \(styles)")
    }

    @Test("Every control-style picker offers Thick Braille, two dots thick, as the appearances do")
    func controlStylesOfferThickBraille() {
        // One list feeds View ▸ Control Style, the Theme page and the Buttons
        // page's looks grid (owner, 2026-10-24: "'Thick Braille' is missing").
        let thick = ExampleStyling.controlStyles.first { $0.style == .braille(thickness: 2) }
        #expect(thick?.key == "controlStyle.thickBraille")
        #expect(ExampleStrings.g20["en"]?["controlStyle.thickBraille"] == "Thick Braille")
    }

    /// The app menu's Settings… names F2, TUI's settings key, so F2 must
    /// reach it: the Example cycled its palette on F2, an app's own binding,
    /// which comes first, so the panel never opened on its key.
    @Test("F2 opens the settings panel on any page, and ⇧F2 cycles the palette")
    func settingsKey() {
        let app = launched()
        app.press(.f2)
        #expect(app.screen.contains(text("settings.title")), "the panel: \(app.screen)")
        app.press(.f2)
        #expect(!app.screen.contains(text("settings.title")), "F2 again takes it down: \(app.screen)")
        let before = app.screen.styledLines
        app.press(.f2, modifiers: .shift)
        #expect(app.screen.styledLines != before, "⇧F2 loads the next palette, which colours the screen anew")
        #expect(!app.screen.contains(text("settings.title")), "and opens no panel: \(app.screen)")
    }

    @Test("On TextInputPage, F1, F2 and F3 still reach Shortcuts, Settings and Borders while F4/F8/F9 cycle the cursor")
    func textInputPageLeavesGlobalFunctionKeysFree() throws {
        let app = TestApp(ExampleApp(), width: 160, height: 40)
        app.press(.down, times: DemoPage.textInput.rawValue - 1)
        app.press(.enter)
        #expect(app.screen.contains("page.textField.section.cursorDemo"), "sanity: on TextInputPage: \(app.screen)")

        app.press(.f2)
        #expect(app.screen.contains(text("settings.title")), "F2 must still open Settings: \(app.screen)")
        app.press(.f2)
        #expect(!app.screen.contains(text("settings.title")))

        app.press(.f1)
        #expect(app.screen.contains("Keyboard Shortcuts"), "F1 must still open Keyboard Shortcuts: \(app.screen)")
        app.press(.escape)
        #expect(!app.screen.contains("Keyboard Shortcuts"))

        // Status bar advertises F4, F8, F9 for cursor shape/animation/speed and clicking/pressing cycles them.
        #expect(app.screen.contains("F4") && app.screen.contains("page.textField.shape.block"))
        app.press(.f4)
        #expect(app.screen.contains("page.textField.shape.bar"), "F4 cycles shape: \(app.screen)")
        app.press(.f8)
        #expect(app.screen.contains("page.textField.animation.blink"), "F8 cycles animation: \(app.screen)")
        app.press(.f9)
        #expect(app.screen.contains("page.textField.speed.double"), "F9 cycles speed: \(app.screen)")
    }

    @Test("Vertical TextField counts U+2028 line breaks from Ctrl-Return on submit")
    func verticalFieldCountsLineSeparators() throws {
        let app = TestApp(width: 100, height: 120) { TextInputPage() }
        let prompt = try #require(app.screen.location(of: "page.textInput.verticalPrompt"), "\(app.screen)")
        app.click(at: prompt)
        app.press(.character("a"))
        app.press(.enter, modifiers: .control)
        app.press(.character("b"))
        app.press(.enter)
        #expect(app.screen.contains("page.textInput.verticalSubmitted 2"), "\(app.screen)")
    }

    @Test("The top bar is customizable: Customize Toolbar… opens its panel")
    func customizeToolbar() throws {
        let app = launched()
        try open("View", in: app)
        try app.click("Customise Toolbar")
        #expect(app.screen.contains(text("commands.nextPalette")), "the panel offers the hidden items: \(app.screen)")
    }
}

#endif
