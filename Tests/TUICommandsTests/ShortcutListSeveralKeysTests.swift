//  🖥️ TUI — A Terminal UI framework for Swift
//  ShortcutListSeveralKeysTests.swift
//
//  F1's list names a command once, with every key for it — "⇥ | F7  Next
//  Control" — and never two commands as one, whatever they are called.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICommands
import TUICore
@testable import TUIFoundation
import TUIPresentation
import TUITesting
import TUIView

/// A bar whose items name two keys each, one of them a bar itself.
private struct PairsApp: App {
    init() {}
    var body: some Scene {
        WindowGroup {
            VStack {
                Button("Same Name") {}.keyboardShortcut("s", modifiers: .control)
                Button("Same Name") {}.keyboardShortcut("e", modifiers: .control)
            }
            .statusBarItems([
                StatusBarItem(shortcut: "c|C", label: "colour", key: .character("c")) {},
                StatusBarItem(shortcut: "C", label: "colour back", displayInStatusBar: false) {},
                StatusBarItem(shortcut: "|", label: "pipe") {},
            ])
        }
    }
}

@MainActor
@Suite("The keyboard shortcut list's commands with several keys")
struct ShortcutListSeveralKeysTests {
    private func listed<A: App>(_ app: A, width: Int = 80) -> TestApp {
        let app = TestApp(app, width: width, height: 40)
        app.advance(by: .milliseconds(40))
        app.press(KeyEvent(key: .f1))
        app.advance(by: .milliseconds(40))
        return app
    }

    private func rows(_ text: String, in app: TestApp) -> [String] {
        app.screen.lines.filter { $0.contains(text) }
    }

    @Test("Tab and F7 are one row, Tab first, and with Shift another")
    func focusKeys() throws {
        let app = listed(PairsApp())
        let next = rows("Next Control", in: app)
        #expect(next.count == 1, "\(app.screen)")
        #expect(next.first?.contains("⇥ | F7  Next Control") == true, "\(next)")
        let previous = rows("Previous Control", in: app)
        #expect(previous.count == 1, "\(app.screen)")
        #expect(previous.first?.contains("⇧⇥ | ⇧F7  Previous Control") == true, "\(previous)")
    }

    @Test("What parts two keys is dimmer than the keys, and not bold or a key's colour")
    func separatorIsDimmer() throws {
        let app = listed(PairsApp())
        let place = try #require(app.screen.location(of: "⇥ | F7"), "\(app.screen)")
        let key = try #require(app.screen.style(at: place))
        let bar = try #require(app.screen.style(at: CellPoint(x: place.x + 2, y: place.y)))
        let second = try #require(app.screen.style(at: CellPoint(x: place.x + 4, y: place.y)))
        #expect(key.foreground == second.foreground)
        #expect(bar.foreground != key.foreground || bar.isFaint, "\(bar) beside \(key)")
    }

    @Test("A status bar item written for two keys has both, and the hidden item for the second no row of its own")
    func statusBarPair() throws {
        let app = listed(PairsApp())
        let colour = rows("colour", in: app)
        #expect(colour.count == 1, "\(colour)")
        #expect(colour.first?.contains("C | ⇧C  colour") == true, "\(colour)")
    }

    @Test("A key that is itself a bar is that key")
    func barKey() throws {
        let app = listed(PairsApp())
        let pipe = try #require(rows("pipe", in: app).first, "\(app.screen)")
        #expect(pipe.contains(" |  pipe"), "\(pipe)")
        #expect(KeyLetterCase.capital.statusBarItemKeys("|") == ["|"])
        #expect(KeyLetterCase.capital.statusBarItemKeys("a||") == ["A", "|"])
        #expect(KeyLetterCase.capital.statusBarItemKeys("||A") == ["|", "⇧A"])
        #expect(KeyLetterCase.asTyped.statusBarItemKeys("+|-") == ["+", "-"])
        #expect(KeyLetterCase.asTyped.statusBarItemKeys("1-9") == ["1-9"])
        #expect(KeyLetterCase.asTyped.statusBarItemKeys("") == [""])
    }

    @Test("Two commands that share a name are two rows")
    func sameNameTwoCommands() {
        let app = listed(PairsApp())
        #expect(rows("Same Name", in: app).count == 2, "\(app.screen)")
        var listing = ShortcutOverlayListing()
        listing.add(ListedShortcut(keys: ["⌃S"], title: "Save", command: .registration(1)), to: "File")
        listing.add(ListedShortcut(keys: ["⌃E"], title: "Save", command: .registration(2)), to: "File")
        listing.add(ListedShortcut(keys: ["F2"], title: "Save"), to: "File")
        listing.add(ListedShortcut(keys: ["F3"], title: "Save"), to: "File")
        #expect(listing.sections.first?.rows.map(\.key) == ["⌃S", "⌃E", "F2", "F3"])
    }

    @Test("One registration on two keys is one row in its section, less a key another row has")
    func sameCommand() {
        var listing = ShortcutOverlayListing()
        listing.add(ListedShortcut(keys: ["F9"], title: "Other"), to: "File")
        listing.add(ListedShortcut(keys: ["⌃S"], title: "Save", command: .registration(1)), to: "File")
        listing.add(ListedShortcut(keys: ["⌘S", "F9"], title: "Save", command: .registration(1)), to: "File")
        #expect(listing.sections.first?.rows.map(\.key) == ["F9", "⌃S | ⌘S"])
        // In another section, or under another name, it's a row of its own.
        listing.add(ListedShortcut(keys: ["F8"], title: "Save", command: .registration(1)), to: "Edit")
        listing.add(ListedShortcut(keys: ["F7"], title: "Save All", command: .registration(1)), to: "File")
        #expect(listing.sections.map { $0.rows.map(\.key) } == [["F9", "⌃S | ⌘S", "F7"], ["F8"]])
    }

    @Test("A registration's key comes before the real ⌘ it is on as well")
    func commandChordAfter() {
        let registry = KeyboardShortcutRegistry()
        registry.register(
            KeyboardShortcut("r", modifiers: .control), commandChord: KeyboardShortcut("r", modifiers: .command),
            title: { "Archive" }, action: {})
        let listed = registry.listing()
        #expect(listed.map(\.keys) == [["⌃R"], ["⌘R"]])
        #expect(listed.count == 2 && listed[0].command == listed[1].command && listed[0].command != nil)
    }

    @Test("At 80 columns the wider keys cost a list no column it had")
    func stillTwoColumns() throws {
        let app = listed(PairsApp())
        let headings = ["On This Screen", "General"].compactMap { app.screen.location(of: $0)?.x }
        #expect(headings.count == 2 && headings[0] != headings[1], "side by side: \(app.screen)")
    }

    @Test("In a window too narrow for a row, its keys go one to a line, and no title is broken")
    func brokenOverLines() throws {
        let app = listed(PairsApp(), width: 30)
        for _ in 0..<8 where !app.screen.contains("Previous Control") {
            app.press(KeyEvent(key: .pageDown))
            app.advance(by: .milliseconds(40))
        }
        let lines = app.screen.lines
        let first = try #require(lines.firstIndex { $0.contains("Previous Control") }, "\(app.screen)")
        #expect(lines[first].contains("⇧⇥ |"), "\(app.screen)")
        #expect(!lines[first].contains("F7") && lines[first + 1].contains("⇧F7"), "\(app.screen)")
    }

    @Test("The keys line up down a column where it has room, and only cost a section its own width")
    func keyColumns() {
        func row(_ keys: [String], _ title: String) -> ListedShortcut { ListedShortcut(keys: keys, title: title) }
        let pairs = ShortcutSectionWidths([row(["⇧⇥", "⇧F7"], "Back")], spelling: .asWritten)
        let single = ShortcutSectionWidths([row(["F1"], "A longer title")], spelling: .asWritten)
        #expect((pairs.keys, pairs.brokenKeys, pairs.titles) == (8, 4, 4))
        #expect(ShortcutSectionWidths.keyColumns(of: [pairs, single], width: 24) == [8, 8])
        #expect(ShortcutSectionWidths.keyColumns(of: [pairs, single], width: 23) == [8, 2])
        #expect(ShortcutSectionWidths.keyColumns(of: [pairs, single], width: 13) == [4, 2])
    }
}
