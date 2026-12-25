//  🖥️ TUI — A Terminal UI framework for Swift
//  MenuLabelAlignmentTests.swift
//
//  In a menu with a mark in it — a toggle's ■, an inline picker's ✓ — every
//  item's label starts at one column, as a macOS menu's do: an item with no
//  mark is left blank where the mark would be. A menu with no marks keeps no
//  room for one.
//
//  Here rather than beside the menus' own tests because it takes the pickers'
//  module as well.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
import TUICore
@testable import TUIFoundation
import TUIMenus
import TUIPickers
import TUITesting
@testable import TUITestSupport

/// What a menu's items did.
@MainActor
private final class Chosen {
    var reloads = 0
    var wraps = true
    var wrap: Binding<Bool> { Binding(get: { self.wraps }, set: { self.wraps = $0 }) }
}

/// A toggle inside a view of the app's own.
private struct NumbersItem: View {
    var body: some View { Toggle("Numbers", isOn: .constant(false)) }
}

@MainActor
@Suite("A menu's labels line up")
struct MenuLabelAlignmentTests {
    @MainActor
    private struct Opened {
        let app: TestApp

        /// `items` in a menu, opened.
        init<Items: View>(width: Int = 60, height: Int = 24, @ViewBuilder _ items: @escaping () -> Items) {
            app = TestApp(width: width, height: height) { Menu("View") { items() } }
            app.advance(by: .milliseconds(40))
            key(.enter)
        }

        func key(_ key: Key) {
            app.send(KeyEvent(key: key))
            app.advance(by: .milliseconds(40))
        }

        /// The column `label` starts at.
        func column(_ label: String) throws -> Int {
            try #require(app.screen.location(of: label), "\(label) isn't drawn:\n\(app.screen)").x
        }

        /// Checks every one of `labels` starts at one column, and returns it.
        @discardableResult
        func aligned(_ labels: String...) throws -> Int {
            let columns = try labels.map(column)
            #expect(Set(columns).count == 1, "\(zip(labels, columns).map { "\($0) \($1)" }):\n\(app.screen)")
            return columns[0]
        }
    }

    @Test("Beside a toggle, a button, a submenu, a line of text and a section's button start where its label does")
    func besideAToggle() throws {
        let menu = Opened {
            Button("Reload") {}.keyboardShortcut("r", modifiers: .control)
            Toggle("Wrap", isOn: .constant(true))
            Toggle("Ruler", isOn: .constant(false))
            Menu("Zoom") { Button("Larger") {} }
            Section("Pane") {
                Button("Close") {}
                Text("Nothing hidden")
            }
        }
        let label = try menu.aligned("Reload", "Wrap", "Ruler", "Zoom", "Close")
        let mark = try menu.column("■")
        #expect(mark == label - 2, "the marks stand in the blank before the others:\n\(menu.app.screen)")
        #expect(try menu.column("□") == mark)
        // A heading and a line of text, which are no rows, stay a cell to the
        // left of the labels, as in a menu with no marks.
        #expect(try menu.aligned("Pane", "Nothing hidden") == label - 1, "\(menu.app.screen)")
    }

    @Test("A menu with no marks keeps no room for one, whatever its submenu has")
    func noMarks() throws {
        let menu = Opened {
            Button("Reload") {}
            Menu("Show") {
                Button("Everything") {}
                Toggle("Ruler", isOn: .constant(true))
            }
        }
        let wall = try menu.column("│")
        #expect(try menu.aligned("Reload", "Show") == wall + 2, "\(menu.app.screen)")
        // The submenu decides for itself, and its parent stays as it was.
        menu.key(.down)
        menu.key(.right)
        let inner = try menu.aligned("Everything", "Ruler")
        #expect(try menu.column("■") == inner - 2, "\(menu.app.screen)")
        #expect(try menu.column("Reload") == wall + 2, "\(menu.app.screen)")
    }

    @Test("A submenu with no marks, in a menu that has them, keeps no room for one")
    func submenuOfAMarkedMenu() throws {
        let menu = Opened {
            Toggle("Ruler", isOn: .constant(true))
            Menu("Zoom") {
                Button("Larger") {}
                Button("Smaller") {}
            }
        }
        menu.key(.down)
        menu.key(.right)
        let line = try #require(menu.app.screen.line(containing: "Smaller"))
        #expect(line.contains("│ Smaller"), "\(menu.app.screen)")
    }

    @Test("An inline picker's checks are marks: the button beside it lines up with its options")
    func besideAnInlinePicker() throws {
        let menu = Opened {
            Button("Reload") {}
            Picker("Sort", selection: .constant("Name")) {
                Text("Name").tag("Name")
                Text("Date").tag("Date")
            }
            .pickerStyle(.inline)
            Toggle("Ruler", isOn: .constant(true))
        }
        let label = try menu.aligned("Reload", "Name", "Date", "Ruler")
        #expect(try menu.column("✓") == label - 2, "\(menu.app.screen)")
        #expect(try menu.column("■") == label - 2, "\(menu.app.screen)")
    }

    @Test("Marks three cells wide, as in ASCII, set the others in by three and the blank after")
    func wideMarks() throws {
        let app = TestApp(width: 60, height: 24) {
            Menu("View") {
                Button("Reload") {}
                Toggle("Wrap", isOn: .constant(true))
                Picker("Sort", selection: .constant("Name")) {
                    Text("Name").tag("Name")
                    Text("Date").tag("Date")
                }
                .pickerStyle(.inline)
            }
            .toggleCharacterSet(.ascii)
        }
        app.advance(by: .milliseconds(40))
        app.send(KeyEvent(key: .enter))
        app.advance(by: .milliseconds(40))
        let columns = ["Reload", "Wrap", "Name", "Date"].map { app.screen.location(of: $0)?.x }
        #expect(Set(columns).count == 1 && columns[0] != nil, "\(columns)\n\(app.screen)")
        #expect(app.screen.location(of: "[x]")?.x == columns[0].map { $0 - 4 }, "\(app.screen)")
    }

    @Test("A toggle in a view of the app's own, in an `if` or in a `ForEach` counts as one written in the menu")
    func wrapped() throws {
        let shows = true
        let view = Opened {
            Button("Reload") {}
            NumbersItem()
        }
        try view.aligned("Reload", "Numbers")
        let condition = Opened {
            Button("Reload") {}
            if shows { Toggle("Wrap", isOn: .constant(true)).disabled(true) }
        }
        try condition.aligned("Reload", "Wrap")
        let each = Opened {
            Button("Reload") {}
            ForEach(["Wrap", "Ruler"], id: \.self) { name in Toggle(name, isOn: .constant(true)) }
        }
        try each.aligned("Reload", "Wrap", "Ruler")
        let erased = Opened {
            Button("Reload") {}
            ForEach(["Wrap", "Ruler"], id: \.self) { name in AnyView(Toggle(name, isOn: .constant(true))) }
        }
        try erased.aligned("Reload", "Wrap", "Ruler")
    }

    @Test("A contextual menu's labels line up too")
    func contextMenu() throws {
        let app = TestApp(width: 60, height: 24) {
            Text("page").contextMenu {
                Button("Reload") {}
                Toggle("Wrap", isOn: .constant(true))
            }
        }
        app.advance(by: .milliseconds(40))
        try app.click("page", button: .right)
        app.advance(by: .milliseconds(40))
        let reload = try #require(app.screen.location(of: "Reload"), "\(app.screen)")
        #expect(app.screen.location(of: "Wrap")?.x == reload.x, "\(app.screen)")
        #expect(app.screen.location(of: "■")?.x == reload.x - 2, "\(app.screen)")
    }

    @Test("The blank where a mark would be is the item's: a click there chooses it")
    func clickOnTheBlank() throws {
        let chosen = Chosen()
        let menu = Opened {
            Button("Reload") { chosen.reloads += 1 }
            Toggle("Wrap", isOn: chosen.wrap)
        }
        let reload = try #require(menu.app.screen.location(of: "Reload"))
        menu.app.click(at: CellPoint(x: reload.x - 2, y: reload.y))
        menu.app.advance(by: .milliseconds(40))
        #expect(chosen.reloads == 1)
        #expect(!menu.app.screen.contains("Reload"), "and the menu closed:\n\(menu.app.screen)")
    }

    @Test("The keys' column is one column, and the menu is as wide as its widest row and no wider")
    func keysAndWidth() throws {
        let menu = Opened {
            Button("Reload the page") {}.keyboardShortcut("r", modifiers: .control)
            Toggle("Wrap", isOn: .constant(true)).keyboardShortcut("w", modifiers: .control)
        }
        let line = try #require(menu.app.screen.line(containing: "Reload"))
        #expect(line.contains("│   Reload the page ⌃R │"), "\(menu.app.screen)")
        let plain = Opened { Button("Reload the page") {}.keyboardShortcut("r", modifiers: .control) }
        #expect(plain.app.screen.contains("│ Reload the page ⌃R │"), "the same, less the marks:\n\(plain.app.screen)")
        #expect(try menu.column("⌃W") == menu.column("⌃R"), "\(menu.app.screen)")
    }

    @Test("A label too long for the window is cut or wrapped inside the menu, still in the labels' column")
    func narrow() throws {
        let menu = Opened(width: 24) {
            Button("Reload every one of the pages") {}
            Toggle("Wrap", isOn: .constant(true))
        }
        try menu.aligned("Reload", "Wrap")
        for line in menu.app.screen.lines where line.contains("│") {
            #expect(line.filter { $0 == "│" }.count == 2, "the menu keeps its walls:\n\(menu.app.screen)")
        }
    }
}
