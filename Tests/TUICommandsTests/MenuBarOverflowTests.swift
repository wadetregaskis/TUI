//  🖥️ TUI — A Terminal UI framework for Swift
//  MenuBarOverflowTests.swift
//
//  A menu bar wider than the terminal: the menus that don't fit are in one
//  last menu, "More »", as its submenus, which the keys, the pointer and the
//  shortcuts all reach.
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

// MARK: - Fixtures

/// What the fixtures' items did, reachable from an `App`.
private final class Chosen: @unchecked Sendable {
    static let shared = Chosen()
    var log: [String] = []
}

/// Six menus, wider together than a 30-column terminal, the scene's own
/// commands taken away.
private struct SixMenusApp: App {
    init() {}
    var body: some Scene {
        WindowGroup { Button("PAGE") { Chosen.shared.log.append("page") } }
            .commandsRemoved()
            .commands {
                CommandMenu("Alpha") { Button("A1") { Chosen.shared.log.append("a1") } }
                CommandMenu("Beta") { Button("B1") { Chosen.shared.log.append("b1") } }
                CommandMenu("Gamma") {
                    Button("G1") { Chosen.shared.log.append("g1") }.keyboardShortcut("g", modifiers: .control)
                    Divider()
                    Toggle("G2", isOn: .constant(true))
                    Button("G3") {}.disabled(true)
                }
                CommandMenu("Delta") { Button("D1 is a longer one") { Chosen.shared.log.append("d1") } }
                CommandMenu("Epsilon") { Button("E1") { Chosen.shared.log.append("e1") } }
                CommandMenu("Zeta") { Button("Z1") { Chosen.shared.log.append("z1") } }
            }
    }
}

/// The scene's own menus, whose names are the app's language's.
private struct OwnMenusApp: App {
    init() {}
    var body: some Scene {
        WindowGroup { Text("PAGE") }.commands { TextEditingCommands() }
            .aboutPanel(applicationName: "Notes")
    }
}

// MARK: - Tests

@MainActor
@Suite("A menu bar wider than the terminal", .serialized)
struct MenuBarOverflowTests {
    private static let titles = ["Alpha", "Beta", "Gamma", "Delta", "Epsilon", "Zeta"]

    /// A fresh app `width` columns wide, after its first frames.
    private func launched(width: Int = 30, height: Int = 14) -> TestApp {
        Chosen.shared.log = []
        let app = TestApp(SixMenusApp(), width: width, height: height)
        app.advance(by: .milliseconds(40))
        return app
    }

    private func press(_ key: Key, _ app: TestApp, times: Int = 1) {
        for _ in 0..<times {
            app.press(KeyEvent(key: key))
            app.advance(by: .milliseconds(40))
        }
    }

    private func shows(_ text: String, _ app: TestApp) -> Bool {
        app.screen.lines.dropFirst().contains { $0.contains(text) }
    }

    // MARK: The row

    @Test("The titles that fit are drawn whole, and the last menu's after them")
    func rowOfTitles() {
        let bar = launched().screen.lines[0]
        #expect(bar.trimmingCharacters(in: .whitespaces) == "Alpha  Beta  Gamma  More »", "\(bar.debugDescription)")
    }

    @Test("Where every title fits, there is no last menu")
    func allFit() {
        let bar = launched(width: 42).screen.lines[0]
        #expect(Self.titles.allSatisfy(bar.contains), "\(bar.debugDescription)")
        #expect(!bar.contains("»"), "\(bar.debugDescription)")
    }

    @Test("The bar stays within the terminal, its last menu titled in words where there is room", arguments: 1...45)
    func anyWidth(width: Int) {
        let app = launched(width: width)
        let bar = app.screen.lines[0]
        #expect(bar.count <= width, "\(bar.debugDescription)")
        let missing = Self.titles.filter { !bar.contains($0) }
        #expect(missing.isEmpty != bar.contains("»"), "the sign says menus are missing: \(bar.debugDescription)")
        if width >= 8, !missing.isEmpty {
            #expect(bar.contains(missing.count == Self.titles.count ? "Menu »" : "More »"), "\(bar.debugDescription)")
        }
        // Cut in two, a title would leave a piece of itself.
        let words = bar.split(separator: " ").map(String.init)
        #expect(words.allSatisfy { (Self.titles + ["More", "Menu", "»"]).contains($0) }, "\(bar.debugDescription)")
        // And the first menu's first item is reached, whatever the width.
        press(.f10, app)
        press(.down, app)
        if missing.count == Self.titles.count { press(.right, app) }
        press(.enter, app)
        #expect(Chosen.shared.log == ["a1"], "\(app.screen)")
    }

    // MARK: The keys

    @Test("F10 and the arrows walk to the last menu, into a menu in it, and out to the next")
    func walk() {
        let app = launched()
        press(.f10, app)
        press(.left, app)
        press(.down, app)
        #expect(shows("Delta", app) && shows("Epsilon", app) && shows("Zeta", app), "\(app.screen)")
        #expect(!shows("Gamma", app), "a menu with its own title isn't in it: \(app.screen)")
        #expect(!shows("D1", app))
        press(.right, app)
        #expect(shows("D1", app), "Right goes into the menu: \(app.screen)")
        press(.left, app)
        #expect(!shows("D1", app) && shows("Delta", app), "Left comes back out: \(app.screen)")
        press(.down, app)
        press(.right, app)
        press(.enter, app)
        #expect(Chosen.shared.log == ["e1"], "\(app.screen)")
        #expect(!shows("Epsilon", app), "choosing closes the lot: \(app.screen)")
        press(.f10, app)
        press(.left, app)
        press(.down, app)
        press(.right, app)
        press(.right, app)
        #expect(shows("A1", app), "past a submenu's item is the bar's next menu, round the end: \(app.screen)")
    }

    @Test("⌥ and a hidden menu's letter opens the last menu with that menu open in it", arguments: [false, true])
    func letterOfAHiddenMenu(fromBarMode: Bool) {
        let app = launched()
        if fromBarMode { press(.f10, app) }
        app.press(KeyEvent(key: .character("e"), alt: !fromBarMode))
        app.advance(by: .milliseconds(40))
        #expect(shows("Epsilon", app) && shows("E1", app), "\(app.screen)")
        press(.enter, app)
        #expect(Chosen.shared.log == ["e1"], "its first item was highlighted")
    }

    @Test("With a menu open, ⌥ and a hidden menu's letter goes to it, and to a menu with a title of its own")
    func letterWithAMenuOpen() {
        let app = launched()
        for (letter, item) in [("a", "A1"), ("z", "Z1"), ("d", "D1"), ("b", "B1")] {
            app.press(KeyEvent(key: .character(Character(letter)), alt: true))
            app.advance(by: .milliseconds(40))
            #expect(shows(item, app), "⌥\(letter): \(app.screen)")
        }
        #expect(!shows("Zeta", app), "\(app.screen)")
    }

    @Test("A hidden menu's shortcut works with every menu closed, with the last menu open, and with another open")
    func shortcuts() {
        let app = launched(width: 20)
        #expect(!app.screen.lines[0].contains("Gamma"), "sanity: \(app.screen.lines[0])")
        let chord = KeyEvent(key: .character("g"), ctrl: true)
        app.press(chord)
        #expect(Chosen.shared.log == ["g1"])
        press(.f10, app)
        press(.down, app)
        app.press(chord)
        app.advance(by: .milliseconds(40))
        #expect(Chosen.shared.log == ["g1", "g1"])
        press(.f10, app)
        press(.left, app)
        press(.down, app)
        #expect(shows("Gamma", app), "sanity: the last menu is open: \(app.screen)")
        app.press(chord)
        app.advance(by: .milliseconds(40))
        #expect(Chosen.shared.log == ["g1", "g1", "g1"])
    }

    @Test("A menu in the last menu keeps its keys, checks, dividers and disabled items")
    func itemsLook() throws {
        let app = launched(width: 20)
        app.press(KeyEvent(key: .character("g"), alt: true))
        app.advance(by: .milliseconds(40))
        let first = try #require(app.screen.lines.firstIndex { $0.contains("G1") }, "\(app.screen)")
        #expect(app.screen.lines[first].contains("⌃G"), "\(app.screen)")
        #expect(app.screen.lines[first + 1].contains("──"), "the divider: \(app.screen)")
        #expect(app.screen.lines[first + 2].contains("■ G2"), "the check: \(app.screen)")
        #expect(app.screen.lines[first + 3].contains("G3"), "\(app.screen)")
    }

    // MARK: The list of keys

    @Test("The list of keys names a hidden menu's items under that menu's name")
    func listed() throws {
        let app = launched(width: 20, height: 40)
        press(.f1, app)
        let lines = app.screen.lines
        let heading = try #require(lines.firstIndex { $0.contains("Gamma") }, "\(app.screen)")
        #expect(lines[heading + 1].contains("⌃G  G1"), "\(app.screen)")
    }

    // MARK: The pointer

    @Test("A click opens the last menu, the pointer over a row its menu, and a click there chooses")
    func pointer() throws {
        let app = launched(width: 30)
        try app.click("More »")
        app.advance(by: .milliseconds(40))
        try app.hover(over: "Epsilon")
        app.advance(by: .milliseconds(40))
        #expect(shows("E1", app), "\(app.screen)")
        try app.click("E1")
        app.advance(by: .milliseconds(40))
        #expect(Chosen.shared.log == ["e1"])
    }

    @Test("Where a menu would hide the list it's in, passing over its row leaves it closed, and a click opens it")
    func narrowPointer() throws {
        let app = launched(width: 14)
        try app.click("Menu »")
        app.advance(by: .milliseconds(40))
        for title in Self.titles {
            // A short menu lies over the end of the list, and leaves its rows in reach.
            try app.hover(over: String(title.prefix(4)))
            app.advance(by: .milliseconds(40))
            #expect(Self.titles.allSatisfy { shows(String($0.prefix(4)), app) }, "over \(title): \(app.screen)")
        }
        try app.click("Delta")
        app.advance(by: .milliseconds(40))
        #expect(shows("D1", app), "\(app.screen)")
        try app.click("D1")
        app.advance(by: .milliseconds(40))
        #expect(Chosen.shared.log == ["d1"])
    }

    // MARK: Resizing

    @Test("Narrowing the terminal closes an open menu that loses its title, and keeps one that doesn't")
    func resize() {
        let app = launched(width: 42)
        app.press(KeyEvent(key: .character("z"), alt: true))
        app.advance(by: .milliseconds(40))
        #expect(shows("Z1", app))
        app.resize(width: 30, height: 14)
        app.advance(by: .milliseconds(40))
        #expect(!shows("Z1", app) && !shows("Zeta", app), "\(app.screen)")
        // And the last menu, holding others now, rather than show another of them.
        app.press(KeyEvent(key: .character("z"), alt: true))
        app.advance(by: .milliseconds(40))
        #expect(shows("Z1", app), "\(app.screen)")
        app.resize(width: 24, height: 14)
        app.advance(by: .milliseconds(40))
        #expect(!shows("Zeta", app), "\(app.screen)")
        app.press(KeyEvent(key: .character("a"), alt: true))
        app.advance(by: .milliseconds(40))
        app.resize(width: 20, height: 14)
        app.advance(by: .milliseconds(40))
        #expect(shows("A1", app), "\(app.screen)")
    }

    // MARK: Languages

    @Test("In a language of longer names the last menu is titled in it, at every width")
    func german() {
        for width in 1...60 {
            let app = TestApp(OwnMenusApp(), width: width, height: 12, locale: Locale(identifier: "de"))
            app.advance(by: .milliseconds(40))
            let bar = app.screen.lines[0]
            #expect(bar.count <= width, "\(app.screen)")
            if bar.contains("Mehr") { #expect(bar.contains("Mehr »"), "\(app.screen)") }
            if width == 12 { #expect(bar.contains("Menü »"), "\(app.screen)") }
            if width == 30 { #expect(bar.contains("Mehr »"), "\(app.screen)") }
        }
    }

    // MARK: The fit

    @Test(
        "Which titles the row has room for, and what the last menu is called",
        arguments: [
            ([5, 5], 10, MenuBarFit(shown: 2, overflow: nil)),
            ([5, 5, 5], 14, MenuBarFit(shown: 1, overflow: .more)),
            // Room for the last title alone is no use: the menu's title is wider.
            ([5, 5, 5], 12, MenuBarFit(shown: 1, overflow: .more)),
            ([5, 9, 5], 11, MenuBarFit(shown: 0, overflow: .menu)),
            ([5, 9, 5], 7, MenuBarFit(shown: 0, overflow: .sign)),
            ([5, 9, 5], 2, MenuBarFit(shown: 0, overflow: .bareSign)),
            ([], 10, MenuBarFit(shown: 0, overflow: nil)),
        ])
    func fit(widths: [Int], width: Int, expected: MenuBarFit) {
        let titles: (MenuBarFit.OverflowTitle) -> Int = { [.more: 7, .menu: 8, .sign: 3, .bareSign: 1][$0]! }
        #expect(MenuBarFit(widths: widths, overflowWidths: titles, width: width) == expected)
    }
}
