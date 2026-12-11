//  🖥️ TUI — A Terminal UI framework for Swift
//  TableCopyTests.swift
//
//  `tableCopyCommands(_:)`: a table's Copy and Copy As — the selected rows,
//  or every row, in the columns shown, under a line of their titles, as plain
//  text, tab-separated text, CSV (RFC 4180) or Markdown — from the Copy key,
//  the row menu and the header's menu. Off unless asked for, as a SwiftUI
//  table copies nothing of its own, where `.copyable(_:)` around it still
//  copies what the app gives.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Observation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUILists
@testable import TUITables
import TUITesting
@testable import TUITestSupport

// MARK: - The text

@MainActor
@Suite("A table's copied text")
struct TableCopyTextTests {
    private let text = _TableCopyText(
        columns: [
            .init(title: "Name", alignment: .leading),
            .init(title: "Note", alignment: .center),
            .init(title: "Size", alignment: .trailing),
        ],
        rows: [
            ["alpha", "a, \"quoted\"", "7"],
            ["b|c", "two\nlines", "1234"],
            ["tab\there", "", "56"],
        ])

    @Test("CSV quotes a field with a comma, a quote or a line break, doubles its quotes, and ends records with CR LF")
    func csv() {
        #expect(
            text.text(as: .csv)
                == "Name,Note,Size\r\nalpha,\"a, \"\"quoted\"\"\",7\r\nb|c,\"two\nlines\",1234\r\ntab\there,,56")
    }

    @Test("Markdown escapes a bar, breaks a cell's lines with <br>, and marks each column's alignment")
    func markdown() {
        #expect(
            text.text(as: .markdown)
                == """
                | Name | Note | Size |
                | --- | :---: | ---: |
                | alpha | a, "quoted" | 7 |
                | b\\|c | two<br>lines | 1234 |
                | tab\there |  | 56 |
                """)
    }

    @Test("Tab-separated text puts a space for a tab or a line break inside a cell")
    func tabSeparated() {
        #expect(
            text.text(as: .tabSeparated)
                == "Name\tNote\tSize\nalpha\ta, \"quoted\"\t7\nb|c\ttwo lines\t1234\ntab here\t\t56")
    }

    @Test("Plain text lines the columns up as they align, two spaces apart, with no trailing blanks")
    func plainText() {
        #expect(
            text.text(as: .plainText)
                == """
                Name         Note      Size
                alpha     a, "quoted"     7
                b|c        two lines   1234
                tab here                 56
                """)
    }
}

// MARK: - The commands

@Observable
@MainActor
private final class Model {
    var selection: Set<Int> = []
    var copies: Visibility = .visible
    var selectionMenu = false
    var outerCopyable = false
    var ran: [String] = []
}

private struct Item: Identifiable, Equatable {
    let id: Int
    var name: String { "item\(id)" }
    var note: String { id == 2 ? "a, \"b\"" : "n\(id)" }
}

private struct CopyApp: App {
    let model: Model?

    init() { model = nil }

    init(_ model: Model) { self.model = model }

    var body: some Scene {
        // Regular size classes in any terminal, so the table keeps its columns and header.
        WindowGroup {
            if let model { CopyPage(model: model) }
        }
        .inRegularSizeClasses()
    }
}

private struct CopyPage: View {
    let model: Model
    private let items = (1...3).map(Item.init)

    var body: some View {
        if model.outerCopyable {
            menued.copyable(["outer"])
        } else {
            menued
        }
    }

    @ViewBuilder private var menued: some View {
        if model.selectionMenu {
            table.contextMenu(forSelectionType: Int.self) { ids in
                Button("act \(ids.sorted().description)") { model.ran.append("act") }
            }
        } else {
            table
        }
    }

    private var table: some View {
        Table(items, selection: Bindable(model).selection) {
            TableColumn("Name", value: \.name)
            TableColumn("Note", value: \.note)
            // A view cell: its copy is the text it draws.
            TableColumn("Tag") { (item: Item) in
                HStack(spacing: 0) {
                    Text(verbatim: "t")
                    Text(verbatim: "\(item.id)")
                }
            }
        }
        .frame(height: 9)
        .tableCopyCommands(model.copies)
    }
}

@MainActor
private final class Harness {
    let model = Model()
    let app: TestApp
    private var now: Int64 = 0

    init(_ configure: (Model) -> Void = { _ in }) {
        configure(model)
        app = TestApp(CopyApp(model), width: 60, height: 14)
        frame()
        frame()
    }

    func frame() {
        now += 16_666_667
        app.frame(atNanos: now)
    }

    var lines: [String] { app.screen.lines }

    var screen: String { lines.joined(separator: "\n") }

    func shows(_ text: String) -> Bool { lines.contains { $0.contains(text) } }

    func position(of text: String) throws -> (x: Int, y: Int) {
        let y = try #require(lines.firstIndex { $0.contains(text) }, "\(text) is not drawn:\n\(screen)")
        let range = try #require(lines[y].range(of: text))
        return (lines[y].distance(from: lines[y].startIndex, to: range.lowerBound), y)
    }

    func key(_ event: KeyEvent) {
        app.send(event)
        frame()
    }

    func copyKey() { key(KeyEvent(key: .character("c"), ctrl: true)) }

    func rightClick(_ point: (x: Int, y: Int)) {
        app.send(MouseEvent(button: .right, phase: .pressed, x: point.x, y: point.y))
        app.send(MouseEvent(button: .right, phase: .released, x: point.x, y: point.y))
        frame()
    }
}

private let header = "Name\tNote\tTag"

@MainActor
@Suite("A table's Copy and Copy As")
struct TableCopyCommandTests {
    @Test("Off unless asked for: no menu on a row, and the Copy key goes on to .copyable around the table")
    func offByDefault() throws {
        let harness = Harness {
            $0.copies = .automatic
            $0.selection = [2]
            $0.outerCopyable = true
        }
        harness.copyKey()
        #expect(harness.app.clipboard == "outer", "SwiftUI's own copyable copies what the app gives")
        harness.rightClick(try harness.position(of: "item1"))
        #expect(!harness.shows("Copy As"), "\(harness.screen)")
    }

    @Test("The Copy key copies the selected rows, tab-separated under the titles; with none it goes on")
    func copyKey() {
        let harness = Harness {
            $0.selection = [3, 2]
            $0.outerCopyable = true
        }
        harness.copyKey()
        #expect(harness.app.clipboard == "\(header)\nitem2\ta, \"b\"\tt2\nitem3\tn3\tt3")
        harness.model.selection = []
        harness.frame()
        harness.copyKey()
        #expect(harness.app.clipboard == "outer", "with nothing selected, the key goes on to what is around")
    }

    @Test("A row's menu offers Copy for that row, and Copy As in each form")
    func rowMenu() throws {
        let harness = Harness()
        harness.rightClick(try harness.position(of: "item2"))
        #expect(harness.shows("Copy As"), "\(harness.screen)")
        harness.key(KeyEvent(key: .down))
        harness.key(KeyEvent(key: .enter))
        #expect(harness.app.clipboard == "\(header)\nitem2\ta, \"b\"\tt2")

        harness.rightClick(try harness.position(of: "item2"))
        // Copy As, then its submenu: Plain Text, Tab-Separated, CSV.
        for _ in 0..<2 { harness.key(KeyEvent(key: .down)) }
        harness.key(KeyEvent(key: .enter))
        #expect(harness.shows("Markdown"), "the submenu is open:\n\(harness.screen)")
        for _ in 0..<2 { harness.key(KeyEvent(key: .down)) }
        harness.key(KeyEvent(key: .enter))
        #expect(harness.app.clipboard == "Name,Note,Tag\r\nitem2,\"a, \"\"b\"\"\",t2")
    }

    @Test("Shift+F10 opens the menu on the cursor row, acting on the selection it is in")
    func keyboardRowMenu() {
        let harness = Harness { $0.selection = [1, 2] }
        harness.key(KeyEvent(key: .f10, shift: true))
        #expect(harness.shows("Copy As"), "\(harness.screen)")
        // Opened from the keyboard, on its first item: Copy.
        harness.key(KeyEvent(key: .enter))
        #expect(harness.app.clipboard == "\(header)\nitem1\tn1\tt1\nitem2\ta, \"b\"\tt2")
    }

    @Test("A selection menu keeps its items, with Copy and Copy As after them")
    func afterTheSelectionMenu() throws {
        let harness = Harness { $0.selectionMenu = true }
        harness.rightClick(try harness.position(of: "item3"))
        #expect(harness.shows("act [3]") && harness.shows("Copy As"), "\(harness.screen)")
        harness.key(KeyEvent(key: .down))
        harness.key(KeyEvent(key: .enter))
        #expect(harness.model.ran == ["act"])
    }

    @Test("The header's menu copies every row as Markdown where none is selected")
    func headerMenu() throws {
        let harness = Harness()
        harness.rightClick(try harness.position(of: "Note"))
        #expect(harness.shows("Copy As"), "\(harness.screen)")
        // Copy is disabled with nothing selected: Copy As is the row the
        // arrows reach.
        harness.key(KeyEvent(key: .down))
        harness.key(KeyEvent(key: .enter))
        for _ in 0..<3 { harness.key(KeyEvent(key: .down)) }
        harness.key(KeyEvent(key: .enter))
        #expect(
            harness.app.clipboard
                == """
                | Name | Note | Tag |
                | --- | --- | --- |
                | item1 | n1 | t1 |
                | item2 | a, "b" | t2 |
                | item3 | n3 | t3 |
                """)
    }

    @Test("Ctrl-K and Return open the header's menu from the keyboard on a table with no customization")
    func headerMenuFromTheKeyboard() throws {
        let harness = Harness { $0.selection = [3] }
        harness.key(KeyEvent(key: .character("k"), ctrl: true))
        // Move to the third column ("Tag"): the menu opens anchored under it,
        // not back at column 0.
        harness.key(KeyEvent(key: .right))
        harness.key(KeyEvent(key: .right))
        let tagX = try harness.position(of: "Tag").x
        harness.key(KeyEvent(key: .enter))
        #expect(harness.shows("Copy As"), "\(harness.screen)")
        let copyAsX = try harness.position(of: "Copy As").x
        #expect(copyAsX >= tagX, "menu opened at x=\(copyAsX) instead of under Tag at x=\(tagX):\n\(harness.screen)")
        harness.key(KeyEvent(key: .enter))
        #expect(harness.app.clipboard == "\(header)\nitem3\tn3\tt3")
    }

    private struct FixedAndFormattedPage: View {
        static let sampleDate = Date(timeIntervalSince1970: 1_700_000_000)
        @State private var selection: Set<Int> = [1]

        var body: some View {
            Table([Item(id: 1), Item(id: 2)], selection: $selection) {
                TableColumn("Name", value: \.name).width(10)
                TableColumn("When") { _ in
                    Text(Self.sampleDate, style: .date)
                }
                .width(18)
            }
            .tableCopyCommands(.visible)
            .environment(\.locale, Locale(identifier: "de_DE"))
            .environment(\.timeZone, TimeZone(identifier: "UTC")!)
        }
    }

    private struct FixedAndFormattedApp: App {
        var body: some Scene {
            WindowGroup { FixedAndFormattedPage() }
                .inRegularSizeClasses()
        }
    }

    @Test("Ctrl-K opens the header menu even when all columns have fixed widths, and Copy formats live Text in the table's locale and time zone")
    func fixedWidthColumnsAndLocaleFormattedText() {
        var now: Int64 = 0
        let app = TestApp(FixedAndFormattedApp(), width: 50, height: 12)
        now += 16_666_667
        app.frame(atNanos: now)
        now += 16_666_667
        app.frame(atNanos: now)

        var style = Date.FormatStyle(date: .long, time: .omitted)
        style.timeZone = TimeZone(identifier: "UTC")!
        let expectedDate = FixedAndFormattedPage.sampleDate.formatted(style.locale(Locale(identifier: "de_DE")))

        app.send(KeyEvent(key: .character("c"), ctrl: true))
        now += 16_666_667
        app.frame(atNanos: now)
        #expect(app.clipboard == "Name\tWhen\nitem1\t\(expectedDate)")

        app.send(KeyEvent(key: .character("k"), ctrl: true))
        now += 16_666_667
        app.frame(atNanos: now)
        app.send(KeyEvent(key: .enter))
        now += 16_666_667
        app.frame(atNanos: now)
        let screen = app.screen.lines.joined(separator: "\n")
        #expect(screen.contains("Kopieren als"), "Ctrl-K + Return did not open header menu on fixed-width table:\n\(screen)")

        app.send(KeyEvent(key: .enter))
        now += 16_666_667
        app.frame(atNanos: now)
        #expect(app.clipboard == "Name\tWhen\nitem1\t\(expectedDate)")
    }
}
