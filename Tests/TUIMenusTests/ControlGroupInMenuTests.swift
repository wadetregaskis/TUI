//  🖥️ TUI — A Terminal UI framework for Swift
//  ControlGroupInMenuTests.swift
//
//  A ControlGroup in a pop-up menu draws as macOS draws one there (measured on
//  macOS 15.8, `Tools/SwiftUIProbes/Control groups in menus/groups.out`): a
//  `.palette` group as one row of its buttons side by side, and every other
//  style as a submenu its label opens — an unlabelled default one titled by
//  its buttons' titles, joined by " / ". And an empty group outside a menu
//  draws nothing.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
import TUIMenus
import TUITesting
@testable import TUITestSupport

@MainActor
private final class MenuActionLog {
    var items: [String] = []
}

@MainActor
@Suite("ControlGroup inside and outside Menu")
struct ControlGroupInMenuTests {
    /// A menu with a palette group between two plain rows.
    private func paletteMenu(_ log: MenuActionLog) -> TestApp {
        TestApp(width: 40, height: 16) {
            Menu("Edit") {
                Button("Before") { log.items.append("before") }
                ControlGroup("Format") {
                    Button("First") { log.items.append("first") }
                    Button("Second") { log.items.append("second") }
                }
                .controlGroupStyle(.palette)
                Button("After") { log.items.append("after") }
            }
        }
    }

    /// A menu whose rows each choose what they are: a button, a rule, a
    /// group of two, or nothing.
    private func chosenMenu(_ log: MenuActionLog) -> TestApp {
        TestApp(width: 40, height: 16) {
            Menu("Edit") {
                ForEach(0..<5) { row in
                    if row == 0 {
                        Button("Zero") { log.items.append("zero") }
                    } else if row == 1 {
                        Divider()
                    } else if row == 2 {
                        Group {
                            Button("Two") { log.items.append("two") }
                            Button("Too") { log.items.append("too") }
                        }
                    } else if row == 4 {
                        Button("Four") { log.items.append("four") }
                    }
                }
                ForEach(["a", "b"], id: \.self) { row in
                    if row == "b" { Button("Bee") { log.items.append("bee") } }
                }
            }
        }
    }

    @Test("A menu's rows chosen in a ForEach are each a row of the menu, in order")
    func chosenRows() throws {
        let log = MenuActionLog()
        let app = chosenMenu(log)
        for downs in 1...5 {
            try app.click("Edit")
            for _ in 0..<downs { app.press(.down) }
            app.press(.enter)
        }
        #expect(log.items == ["zero", "two", "too", "four", "bee"])
        try app.click("Edit")
        let rows = try ["Zero", "Two", "Too", "Four", "Bee"].map { try #require(app.screen.location(of: $0)).y }
        #expect(rows.map { $0 - rows[0] } == [0, 2, 3, 4, 5], "a rule under Zero, no blank row:\n\(app.screen.text)")
    }

    @Test("A control group's submenu is titled by the buttons its rows chose")
    func titledByChosenButtons() throws {
        let app = TestApp(width: 40, height: 16) {
            Menu("Edit") {
                ControlGroup {
                    ForEach(["Cut", "Copy"], id: \.self) { title in
                        if title == "Cut" { Button("Cut Out") {} } else { Button(title) {} }
                    }
                }
            }
        }
        try app.click("Edit")
        #expect(app.screen.contains("Cut Out / Copy"), "\(app.screen.text)")
    }

    @Test("A palette group in a menu is one row of its buttons, with no title and no caps")
    func paletteIsOneRow() throws {
        let log = MenuActionLog()
        let app = paletteMenu(log)
        try app.click("Edit")
        let before = try #require(app.screen.location(of: "Before"), "\(app.screen.text)")
        let first = try #require(app.screen.location(of: "First"), "\(app.screen.text)")
        let second = try #require(app.screen.location(of: "Second"), "\(app.screen.text)")
        let after = try #require(app.screen.location(of: "After"), "\(app.screen.text)")
        #expect(first.y == second.y && first.x < second.x, "side by side:\n\(app.screen.text)")
        #expect(before.y + 1 == first.y && first.y + 1 == after.y, "a row between its neighbours:\n\(app.screen.text)")
        #expect(first.x == before.x, "the row's first label lines up with the other rows':\n\(app.screen.text)")
        #expect(!app.screen.contains("Format"), "macOS draws no title for a palette:\n\(app.screen.text)")
        #expect(!app.screen.contains("│ Second"), "no segmented face:\n\(app.screen.text)")

        try app.click("Second")
        #expect(log.items == ["second"], "each cell is a choice of its own")
    }

    @Test("Left and Right move along a palette row; Up and Down leave it, entering a row at its first cell")
    func paletteKeys() throws {
        let log = MenuActionLog()
        let app = paletteMenu(log)
        // From a pointer-opened menu, Down takes the first row.
        func choose(_ keys: [Key]) throws {
            try app.click("Edit")
            for key in keys { app.press(key) }
            app.press(.enter)
        }
        try choose([.down, .down])
        try choose([.down, .down, .right])
        try choose([.down, .down, .right, .down])
        try choose([.down, .down, .right, .up])
        try choose([.down, .down, .down, .up])
        try choose([.down, .down, .left])
        try choose([.down, .down, .right, .right])
        #expect(log.items == ["first", "second", "after", "before", "first", "first", "second"])
    }

    @Test("A typed letter finds a palette cell by its own title, not the whole row's")
    func paletteTypeSelect() throws {
        let log = MenuActionLog()
        let app = paletteMenu(log)
        func choose(_ typed: String) throws {
            try app.click("Edit")
            for character in typed { app.press(.character(character)) }
            app.press(.enter)
            // A pause, so the next menu's letters start a title afresh.
            app.advance(by: .seconds(2))
        }
        // "s" begins only the second cell's title; the row's whole line
        // ("First  Second") does not begin with it.
        try choose("s")
        // A second "f" finds the next title beginning with "f" after the
        // first cell's. There is none, so it stays on "First"; the second
        // cell's title does not begin with "f".
        try choose("ff")
        try choose("a")
        #expect(log.items == ["second", "first", "after"], "\(app.screen.text)")
    }

    @Test("The wheel over a palette row lights the cell under the pointer, not the row's first")
    func paletteWheel() throws {
        let log = MenuActionLog()
        // Taller than the screen, so the menu scrolls, with the palette on
        // its third row.
        let app = TestApp(width: 40, height: 10) {
            Menu("Edit") {
                Button("Top") { log.items.append("top") }
                Button("Before") { log.items.append("before") }
                ControlGroup("Format") {
                    Button("First") { log.items.append("first") }
                    Button("Second") { log.items.append("second") }
                }
                .controlGroupStyle(.palette)
                ForEach(0..<20, id: \.self) { index in
                    Button("Item \(index)") { log.items.append("item \(index)") }
                }
            }
        }
        try app.click("Edit")
        let second = try #require(app.screen.location(of: "Second"), "\(app.screen.text)")
        // Three ticks down, over a plain row, take the palette up off the
        // screen; three up, over the plain row now where the palette was,
        // bring it back under the pointer, at its second cell. The pointer
        // has not moved there, so only the wheel lights a row.
        try app.scroll(.down, by: 3, over: "Item 1")
        #expect(app.screen.location(of: "Second") == nil, "the palette scrolled away:\n\(app.screen.text)")
        app.scroll(.up, by: 3, at: CellPoint(x: second.x + 1, y: second.y))
        #expect(app.screen.location(of: "Second") == second, "back where it was:\n\(app.screen.text)")
        app.press(.enter)
        #expect(log.items == ["second"], "\(app.screen.text)")
    }

    @Test(
        "Every other style in a menu is a submenu its label opens",
        arguments: ["automatic", "navigation", "menu", "compactMenu", "default"])
    func otherStylesAreSubmenus(style: String) throws {
        let log = MenuActionLog()
        let group = ControlGroup("Format") {
            Button("First") { log.items.append("first") }
            Button("Second") { log.items.append("second") }
        }
        let app = TestApp(width: 40, height: 16) {
            Menu("Edit") {
                Button("Before") { log.items.append("before") }
                switch style {
                case "automatic": group.controlGroupStyle(.automatic)
                case "navigation": group.controlGroupStyle(.navigation)
                case "menu": group.controlGroupStyle(.menu)
                case "compactMenu": group.controlGroupStyle(.compactMenu)
                default: group
                }
            }
        }
        try app.click("Edit")
        #expect(app.screen.contains("Format"), "the submenu's row, under the label:\n\(app.screen.text)")
        #expect(!app.screen.contains("First"), "the controls stay in the closed submenu:\n\(app.screen.text)")
        app.press(.down)
        app.press(.down)
        app.press(.right)
        #expect(app.screen.contains("First") && app.screen.contains("Second"), "\(app.screen.text)")
        app.press(.down)
        app.press(.enter)
        #expect(log.items == ["second"], "\(style)")
    }

    /// A menu holding one unlabelled group, drawn in `style` (`nil` for the
    /// default), of `buttons`.
    private func unlabelledMenu(
        _ log: MenuActionLog, style: String? = nil, @ViewBuilder buttons: () -> some View
    ) -> TestApp {
        let group = ControlGroup(content: buttons)
        return TestApp(width: 40, height: 16) {
            Menu("Edit") {
                Button("Before") { log.items.append("before") }
                switch style {
                case "automatic": group.controlGroupStyle(.automatic)
                case "navigation": group.controlGroupStyle(.navigation)
                case "menu": group.controlGroupStyle(.menu)
                default: group
                }
            }
        }
    }

    @Test("An unlabelled group in a menu is a submenu titled by its buttons' titles, joined by a slash")
    func unlabelledTitle() throws {
        let log = MenuActionLog()
        let app = unlabelledMenu(log) {
            Button("Cut") { log.items.append("cut") }
            Button("Copy") { log.items.append("copy") }
        }
        try app.click("Edit")
        let row = try #require(app.screen.lines.first { $0.contains("Cut / Copy") }, "\(app.screen.text)")
        #expect(row.contains("▸"), "a submenu's row: \(row)")
        app.press(.down)
        app.press(.down)
        app.press(.right)
        app.press(.down)
        app.press(.enter)
        #expect(log.items == ["copy"], "its submenu holds the buttons:\n\(app.screen.text)")
    }

    @Test(
        "An unlabelled group's title skips a button with no words, and an icon's title counts",
        arguments: ["default", "automatic"])
    func unlabelledTitleSkipsImages(style: String) throws {
        let app = unlabelledMenu(MenuActionLog(), style: style) {
            Button("Cut") {}
            Button {} label: { Image(systemName: "heart") }
            Button("Paste", systemImage: "doc.on.clipboard") {}
            Button("Hidden", systemImage: "star") {}.labelStyle(.iconOnly)
        }
        try app.click("Edit")
        let row = try #require(app.screen.lines.first { $0.contains("Cut / Paste") }, "\(app.screen.text)")
        #expect(!row.contains("Paste /") && !row.contains("/ /"), "nothing joined for the others: \(row)")
        #expect(!app.screen.contains("Hidden"), "an icon-only label has no title:\n\(app.screen.text)")
    }

    @Test("An unlabelled group in another style has an untitled submenu", arguments: ["navigation", "menu"])
    func unlabelledOtherStyles(style: String) throws {
        let app = unlabelledMenu(MenuActionLog(), style: style) {
            Button("Cut") {}
            Button("Copy") {}
        }
        try app.click("Edit")
        #expect(!app.screen.contains("Cut"), "no title of the buttons':\n\(app.screen.text)")
        #expect(app.screen.contains("▸"), "still a submenu:\n\(app.screen.text)")
    }

    /// A palette in a menu whose first button has a symbol icon and whose
    /// second has none. Whether symbols draw is stated, not left to the
    /// platform: off Apple platforms they don't by default.
    private func paletteMenu(drawingSymbols: Bool) -> TestApp {
        TestApp(width: 40, height: 16) {
            Menu("Edit") {
                ControlGroup("Marks") {
                    Button("Favourite", systemImage: "star") {}
                    Button("Plain") {}
                }
                .controlGroupStyle(.palette)
            }
            .environment(\.drawsSFSymbols, drawingSymbols)
        }
    }

    // CI run 131: stating `\.drawsSFSymbols` was not enough off Apple
    // platforms, where the symbol name table is not compiled in, so no name
    // maps to a glyph. The fallback test below covers what shows there.
    /// Skipped rather than asserted where symbols can't draw at all: there the
    /// title shows, which `paletteShowsTitleWhereSymbolsDoNotDraw` pins.
    @Test(
        "A palette's buttons show only their icons where they have them",
        .enabled(if: SFSymbol.glyph(named: "star") != nil, "needs the symbol name table, on Apple platforms only"))
    func paletteShowsIcons() throws {
        let app = paletteMenu(drawingSymbols: true)
        try app.click("Edit")
        #expect(!app.screen.contains("Favourite"), "the icon, not the title:\n\(app.screen.text)")
        #expect(app.screen.contains("Plain"), "a button with no icon keeps its title:\n\(app.screen.text)")
    }

    @Test("A palette button whose symbol can't be drawn shows its title")
    func paletteShowsTitleWhereSymbolsDoNotDraw() throws {
        let app = paletteMenu(drawingSymbols: false)
        try app.click("Edit")
        #expect(app.screen.contains("Favourite"), "the title, as there is no icon to show:\n\(app.screen.text)")
        #expect(app.screen.contains("Plain"), "a button with no icon keeps its title:\n\(app.screen.text)")
    }

    @Test("Empty ControlGroup outside a menu collapses to zero size without bare caps")
    func emptyControlGroupCollapses() {
        let empty = ControlGroup {}
        let buffer = renderToBuffer(empty, context: makeBareRenderContext(width: 30, height: 5))
        let stripped = buffer.lines.map(\.stripped).joined()
        #expect(buffer.width == 0 || stripped.trimmingCharacters(in: .whitespaces).isEmpty, "\(buffer.lines.map(\.stripped))")
        #expect(!stripped.contains("▐") && !stripped.contains("▌"), "no bare caps: \(stripped)")
    }

    @Test("A palette group outside a menu stays a segmented face")
    func paletteOutsideAMenu() {
        let group = ControlGroup("Format") {
            Button("First") {}
            Button("Second") {}
        }
        .controlGroupStyle(.palette)
        let line = renderToBuffer(group, context: makeRenderContext(width: 40, height: 3)).lines.first?.stripped ?? ""
        #expect(line.hasPrefix("▐ First │ Second ▌"), "\(line)")
    }
}
