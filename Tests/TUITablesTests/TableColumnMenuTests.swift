//  🖥️ TUI — A Terminal UI framework for Swift
//  TableColumnMenuTests.swift
//
//  `tableColumnMenu(forSelectionType:replacesColumnList:menu:)`: the app's items in a table's
//  column menu and in its rows' menus, for the column that was clicked.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Observation
import Testing

@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUILists
@testable import TUITables
import TUITesting
@testable import TUITestSupport

private struct Item: Identifiable, Equatable {
    let id: Int
    var name: String { "alfa\(id)" }
}

/// What a page's table is given.
@Observable
@MainActor
private final class Model {
    var selection: Set<Int> = []
    var columns = TableColumnCustomization<Item>()
    var customizes = false
    var columnMenu = true
    var selectionMenu = false
    var rowsOwnMenu = false
    var copies = false
    /// Whether the items are one view of the app's own, holding several.
    var wrapsItems = false
    /// The columns the closure builds something for: every one, if `nil`.
    var only: Set<String?>?
    var ran: [String] = []

    /// How the items name what they were built for.
    static func label(_ rows: Set<Int>, _ column: String?) -> String {
        "added \(rows.sorted()) \(column ?? "none")"
    }
}

/// Items of the app's own in one view, with a divider and a section among them.
private struct WrappedItems: View {
    let label: String

    var body: some View {
        Button(label) {}
        Divider()
        Section { Button("sectioned") {} }
    }
}

private struct Page: View {
    @Bindable var model: Model
    var width: Int?

    var body: some View {
        copying.frame(width: width, height: 12)
    }

    @ViewBuilder private var copying: some View {
        if model.copies { menued.tableCopyCommands(.visible) } else { menued }
    }

    @ViewBuilder private var menued: some View {
        if model.columnMenu {
            selecting.tableColumnMenu(forSelectionType: Int.self) { rows, column in items(rows, column) }
        } else {
            selecting
        }
    }

    @ViewBuilder
    private func items(_ rows: Set<Int>, _ column: String?) -> some View {
        if model.only?.contains(column) ?? true {
            if model.wrapsItems {
                WrappedItems(label: Model.label(rows, column))
            } else {
                Button(Model.label(rows, column)) { model.ran.append(Model.label(rows, column)) }
            }
        }
    }

    @ViewBuilder private var selecting: some View {
        if model.selectionMenu {
            table.contextMenu(forSelectionType: Int.self) { ids in
                if !ids.isEmpty { Button(String("own \(ids.sorted())")) {} }
            }
        } else {
            table
        }
    }

    @ViewBuilder private var table: some View {
        let rows = (1...3).map(Item.init)
        if model.rowsOwnMenu {
            Table(of: Item.self, selection: $model.selection) {
                columns
            } rows: {
                ForEach(rows) { item in
                    TableRow(item).contextMenu { Button("row \(item.id)") {} }
                }
            }
        } else if model.customizes {
            Table(rows, selection: $model.selection, columnCustomization: $model.columns) { columns }
        } else {
            Table(rows, selection: $model.selection) { columns }
        }
    }

    @TableColumnBuilder<Item, Never>
    private var columns: some TableColumnContent<Item, Never> {
        TableColumn("Name", value: \Item.name).width(8).customizationID("name")
        TableColumn("CPU") { (item: Item) in Text("c\(item.id)") }.width(6).customizationID("cpu")
        TableColumn("Mem") { (item: Item) in Text("m\(item.id)") }
            .width(6).customizationID("mem").disabledCustomizationBehavior(.resize)
        TableColumn("Tag") { (item: Item) in Text("t\(item.id)") }.width(6)
    }
}

@MainActor
private struct Harness {
    let model = Model()
    let app: TestApp

    init(width: Int = 60, _ configure: (Model) -> Void = { _ in }) {
        configure(model)
        app = TestApp(width: width, height: 20) { [model] in Page(model: model).inRegularSizeClasses() }
    }

    func rightClick(_ text: String) throws { try app.click(text, button: .right) }

    func escape() { app.press(.escape) }

    /// The words on the rows of the open menu, with `---` for a divider: read
    /// from the innermost box that holds `text`.
    func menu(holding text: String) throws -> [String] {
        let lines = app.screen.lines.map(Array.init)
        let at = try #require(app.screen.location(of: text), "\(text) isn't shown:\n\(app.screen)")
        let sides: Set<Character> = ["│", "┃", "║", "├", "┤", "▏", "▕"]
        let left = try #require((0..<at.x).last { sides.contains(lines[at.y][$0]) }, "no box:\n\(app.screen)")
        let right = try #require((at.x..<lines[at.y].count).first { sides.contains(lines[at.y][$0]) })
        func row(_ y: Int) -> String? {
            guard lines.indices.contains(y), lines[y].count > right, sides.contains(lines[y][left]) else { return nil }
            let inside = String(lines[y][(left + 1)..<right]).trimmingCharacters(in: .whitespaces)
            return !inside.isEmpty && inside.allSatisfy { "─━═╌┄-".contains($0) } ? "---" : inside
        }
        var top = at.y
        while row(top - 1) != nil { top -= 1 }
        var rows: [String] = []
        while let words = row(top) {
            rows.append(words)
            top += 1
        }
        return rows
    }
}

@MainActor
@Suite("A table's menus take the app's items for a column")
struct TableColumnMenuTests {
    // MARK: On a title

    @Test("On a title, the items follow Hide and come before the columns, with a divider either side")
    func titleOfACustomizedTable() throws {
        let harness = Harness { $0.customizes = true; $0.selection = [2] }
        try harness.rightClick("CPU")
        let menu = try harness.menu(holding: "added")
        #expect(menu.count == 8, "\(menu)")
        #expect(menu.first?.contains("Hide “CPU”") == true)
        #expect(Array(menu.dropFirst().prefix(3)) == ["---", "added [] cpu", "---"], "\(menu)")
        #expect(menu.last?.contains("Tag") == true)
        // Down to Hide, then to the app's item.
        harness.app.press(.down, times: 2)
        harness.app.press(.enter)
        #expect(harness.model.ran == ["added [] cpu"])
    }

    @Test("On a table with no customization the title's menu holds the items alone")
    func titleOfAPlainTable() throws {
        let harness = Harness()
        for (title, column) in [("Name", "name"), ("CPU", "cpu"), ("Mem", "mem"), ("Tag", "none")] {
            try harness.rightClick(title)
            #expect(try harness.menu(holding: "added") == ["added [] \(column)"], "\(title)")
            harness.escape()
        }
    }

    @Test("Copy follows the items in a title's menu, after a divider")
    func titleBeforeCopy() throws {
        let harness = Harness { $0.copies = true }
        try harness.rightClick("CPU")
        let menu = try harness.menu(holding: "added")
        #expect(menu.count == 4 && Array(menu.prefix(2)) == ["added [] cpu", "---"], "\(menu)")
    }

    @Test("Where the closure builds nothing, a title's menu is as it is without it, and one left empty doesn't open")
    func titleWithNothingAdded() throws {
        let with = Harness { $0.customizes = true; $0.only = ["cpu"] }
        try with.rightClick("Name")
        let without = Harness { $0.customizes = true; $0.columnMenu = false }
        try without.rightClick("Name")
        #expect(with.app.screen.contains("Hide “Name”"))
        #expect(with.app.screen.lines == without.app.screen.lines, "\(with.app.screen)")

        let plain = Harness { $0.only = ["cpu"] }
        let before = plain.app.screen.lines
        try plain.rightClick("Name")
        plain.app.press(.escape)
        #expect(plain.app.screen.contains("alfa1") && !plain.app.screen.contains("added"))
        #expect(plain.app.screen.lines.map(\.count) == before.map(\.count))
    }

    @Test("⌃K and Return open it from the keyboard, on every column, resizable or not", arguments: [false, true])
    func titleFromTheKeyboard(customizes: Bool) throws {
        let harness = Harness { $0.customizes = customizes }
        for (steps, column) in ["name", "cpu", "mem", "none"].enumerated() {
            harness.app.press(.character("k"), modifiers: .control)
            harness.app.press(.right, times: steps)
            harness.app.press(.enter)
            #expect(harness.app.screen.contains("added [] \(column)"), "\(column):\n\(harness.app.screen)")
            // The menu, then the column.
            harness.escape()
            harness.escape()
            #expect(!harness.app.screen.contains("added"))
        }
    }

    // MARK: On a row

    @Test("On a row, the items are for the rows its menu acts on and the column whose cell was pressed")
    func rowAlone() throws {
        let harness = Harness { $0.selection = [1, 3] }
        for (cell, label) in [
            ("alfa1", "added [1, 3] name"), ("c3", "added [1, 3] cpu"), ("m2", "added [2] mem"), ("t2", "added [2] none"),
        ] {
            try harness.rightClick(cell)
            #expect(try harness.menu(holding: "added") == [label])
            harness.escape()
        }
        try harness.rightClick("c2")
        harness.app.press(.down)
        harness.app.press(.enter)
        #expect(harness.model.ran == ["added [2] cpu"])
        #expect(harness.model.selection == [1, 3], "a secondary click selects nothing")
    }

    @Test("They follow the app's own menu for the rows, and come before Copy")
    func rowAfterTheSelectionMenu() throws {
        let harness = Harness { $0.selectionMenu = true; $0.copies = true }
        try harness.rightClick("c2")
        let menu = try harness.menu(holding: "added")
        #expect(menu.count == 6, "\(menu)")
        #expect(Array(menu.prefix(4)) == ["own [2]", "---", "added [2] cpu", "---"], "\(menu)")
    }

    @Test("They follow a TableRow's own menu")
    func rowAfterItsOwnMenu() throws {
        let harness = Harness { $0.rowsOwnMenu = true }
        try harness.rightClick("m3")
        #expect(try harness.menu(holding: "added") == ["row 3", "---", "added [3] mem"])
    }

    @Test("A group that builds nothing leaves no divider")
    func rowWithNothingInAGroup() throws {
        let nothingAdded = Harness { $0.selectionMenu = true; $0.only = ["cpu"] }
        try nothingAdded.rightClick("m2")
        #expect(try nothingAdded.menu(holding: "own") == ["own [2]"])

        // Below the rows the selection menu builds nothing: the items alone.
        let nothingOwn = Harness { $0.selectionMenu = true; $0.copies = true }
        let row = try #require(nothingOwn.app.screen.location(of: "c3"))
        nothingOwn.app.click(at: CellPoint(x: row.x, y: row.y + 3), button: .right)
        let menu = try nothingOwn.menu(holding: "added")
        #expect(Array(menu.prefix(2)) == ["added [] none", "---"], "\(menu)")

        let nothingAtAll = Harness { $0.only = [] }
        try nothingAtAll.rightClick("m2")
        #expect(!nothingAtAll.app.screen.contains("added"))
        nothingAtAll.app.press(.down)
        #expect(nothingAtAll.app.screen.contains("alfa1"), "the table still has the keyboard")
    }

    @Test("The gap between two columns is the nearer one's, and the table's margins are no column's")
    func gapsAndMargins() throws {
        let harness = Harness()
        let name = try #require(harness.app.screen.location(of: "alfa1"))
        let cpu = try #require(harness.app.screen.location(of: "c1"))
        func column(atX x: Int) -> String? {
            harness.app.click(at: CellPoint(x: x, y: name.y), button: .right)
            defer { harness.escape() }
            return harness.app.screen.lines.lazy.compactMap { line in
                line.range(of: "added [1] ").map { String(line[$0.upperBound...].prefix { $0.isLetter }) }
            }.first
        }
        #expect(cpu.x == name.x + 8 + 2, "8 cells of Name and a gap of 2")
        #expect(column(atX: cpu.x - 3) == "name")
        #expect(column(atX: cpu.x - 2) == "name", "the gap's first cell")
        #expect(column(atX: cpu.x - 1) == "cpu", "the gap's last cell")
        #expect(column(atX: name.x - 1) == "none", "the gutter")
        let tag = try #require(harness.app.screen.location(of: "t1"))
        #expect(column(atX: tag.x - 3) == "mem")
        #expect(column(atX: tag.x + 6) == "none", "past the last column")
    }

    @Test("⇧F10 names no column, and the picked one while ⌃K has picked it")
    func rowFromTheKeyboard() throws {
        let harness = Harness { $0.selection = [2] }
        harness.app.press(.f10, modifiers: .shift)
        #expect(harness.app.screen.contains("added [2] none"), "\(harness.app.screen)")
        harness.escape()
        harness.app.press(.character("k"), modifiers: .control)
        harness.app.press(.right)
        harness.app.press(.f10, modifiers: .shift)
        #expect(harness.app.screen.contains("added [2] cpu"), "\(harness.app.screen)")
        // The column goes with the pick: the next menu names none.
        harness.escape()
        harness.escape()
        harness.app.press(.f10, modifiers: .shift)
        #expect(harness.app.screen.contains("added [2] none"), "\(harness.app.screen)")
    }

    // MARK: Columns that aren't where they were declared

    @Test("Moved and hidden columns: the column named is the one drawn there")
    func movedAndHidden() throws {
        let harness = Harness { model in
            model.customizes = true
            model.columns.move("mem", toPlaceOf: "name", declared: ["name", "cpu", "mem"])
            model.columns[visibility: "name"] = .hidden
        }
        let mem = try #require(harness.app.screen.location(of: "m1"))
        let cpu = try #require(harness.app.screen.location(of: "c1"))
        #expect(mem.x < cpu.x && !harness.app.screen.contains("alfa1"), "\(harness.app.screen)")
        for (cell, column) in [("m1", "mem"), ("c1", "cpu")] {
            try harness.rightClick(cell)
            #expect(harness.app.screen.contains("added [1] \(column)"), "\(harness.app.screen)")
            harness.escape()
        }
        try harness.rightClick("Mem")
        #expect(harness.app.screen.contains("added [] mem"), "\(harness.app.screen)")
    }

    @Test("A table scrolled sideways names the column under the pointer, on a title and on a row")
    func scrolledSideways() throws {
        let app = TestApp(width: 34, height: 16) {
            Table([Item(id: 1)]) {
                TableColumnForEach(0..<8, id: \.self) { index in
                    TableColumn("T\(index)") { (_: Item) in Text("v\(index)") }
                        .width(min: 8, ideal: 8, max: 8).customizationID("column\(index)")
                }
            }
            .tableColumnMenu(forSelectionType: Int.self) { rows, column in
                Button("\(rows.count) \(column ?? "none")") {}
            }
            .scrollIndicators(.hidden)
            .frame(height: 6)
            .inRegularSizeClasses()
        }
        #expect(app.screen.contains("v0"))
        try app.scroll(.right, by: 3, over: "v0")
        #expect(!app.screen.contains("v0"), "scrolled:\n\(app.screen)")
        let shown = (1..<8).filter { app.screen.contains("v\($0)") }
        try #require(!shown.isEmpty, "\(app.screen)")
        for index in shown {
            try app.click("v\(index)", button: .right)
            #expect(app.screen.contains("1 column\(index)"), "\(app.screen)")
            app.press(.escape)
            try app.click("T\(index)", button: .right)
            #expect(app.screen.contains("0 column\(index)"), "\(app.screen)")
            app.press(.escape)
        }
        // The gutter, where a column scrolled off to the left would be.
        let first = try #require(app.screen.location(of: "v\(shown[0])"))
        app.click(at: CellPoint(x: first.x - 1, y: first.y), button: .right)
        #expect(app.screen.contains("1 none"), "\(app.screen)")
    }

    @Test("A compact table names the columns it kept")
    func compact() throws {
        let app = TestApp(width: 20, height: 16) {
            Table([Item(id: 1)]) {
                TableColumn("Name", value: \.name).width(min: 8, ideal: 8).customizationID("name")
                TableColumn("CPU") { (_: Item) in Text("c1") }.width(min: 8, ideal: 8).customizationID("cpu")
                TableColumn("Mem") { (_: Item) in Text("m1") }.width(min: 8, ideal: 8).customizationID("mem")
            }
            .tableColumnMenu(forSelectionType: Int.self) { _, column in Button("add \(column ?? "none")") {} }
            .environment(\.horizontalSizeClass, .compact)
            .frame(height: 6)
        }
        #expect(app.screen.contains("alfa1") && !app.screen.contains("Mem"), "\(app.screen)")
        try app.click("alfa1", button: .right)
        #expect(app.screen.contains("add name"), "\(app.screen)")
    }

    @Test("With its headers hidden, a table still names a cell's column")
    func hiddenHeaders() throws {
        let model = Model()
        let app = TestApp(width: 60, height: 20) {
            Page(model: model).tableColumnHeaders(.hidden).inRegularSizeClasses()
        }
        try app.click("c2", button: .right)
        #expect(app.screen.contains("added [2] cpu"), "\(app.screen)")
    }

    @Test("The app's items can stand in for the list of columns, which comes back where it's needed")
    func replacingTheList() throws {
        let customization = Binding.constant(TableColumnCustomization<Item>())
        var hidden = TableColumnCustomization<Item>()
        hidden[visibility: "name"] = .hidden
        hidden[visibility: "cpu"] = .hidden
        func app(_ customization: Binding<TableColumnCustomization<Item>>) -> TestApp {
            TestApp(width: 50, height: 20) {
                Table([Item(id: 1)], columnCustomization: customization) {
                    TableColumn("Name", value: \.name).customizationID("name")
                    TableColumn("CPU") { (_: Item) in Text("c1") }.customizationID("cpu")
                }
                .tableColumnMenu(forSelectionType: Int.self, replacesColumnList: true) { _, column in
                    if column != "cpu" { Button("Columns…") {} }
                }
                .inRegularSizeClasses()
                .frame(height: 6)
            }
        }
        let replaced = app(customization)
        try replaced.click("Name", button: .right)
        #expect(replaced.screen.contains("Hide “Name”") && replaced.screen.contains("Columns…"), "\(replaced.screen)")
        #expect(!replaced.screen.contains("■"), "a toggle for each column:\n\(replaced.screen)")
        replaced.press(.escape)
        // The closure builds nothing for this one.
        try replaced.click("CPU", button: .right)
        #expect(replaced.screen.contains("■ Name") && replaced.screen.contains("■ CPU"), "\(replaced.screen)")

        // None shown: the header line takes the click, under the border of a table that is no wider than that.
        let empty = app(.constant(hidden))
        let corner = try #require(empty.screen.locations(of: "╭").first)
        empty.click(at: CellPoint(x: corner.x + 1, y: corner.y + 1), button: .right)
        #expect(empty.screen.contains("Columns…") && empty.screen.contains("□ Name"), "\(empty.screen)")
    }

    // MARK: Whose items they are

    @Test("Items that are one view of the app's own keep their divider and section, and the menu their width")
    func wrappedItems() throws {
        let harness = Harness { $0.wrapsItems = true; $0.selectionMenu = true }
        try harness.rightClick("c2")
        let menu = try harness.menu(holding: "added")
        #expect(menu == ["own [2]", "---", "added [2] cpu", "---", "sectioned"], "\(harness.app.screen)")
        let top = try #require(harness.app.screen.location(of: "own [2]"))
        let line = Array(harness.app.screen.lines[top.y])
        let right = try #require((top.x..<line.count).first { "│┃║▕".contains(line[$0]) })
        #expect(right - top.x < 24, "as wide as its items:\n\(harness.app.screen)")
    }

    @Test("A table whose rows are identified by another type takes no items, and one in a cell not its parent's")
    func whoseTheyAre() throws {
        let other = TestApp(width: 40, height: 12) {
            Table([Item(id: 1)]) { TableColumn("Name", value: \.name) }
                .tableColumnMenu(forSelectionType: String.self) { _, _ in Button("added") {} }
                .inRegularSizeClasses()
        }
        try other.click("alfa1", button: .right)
        try other.click("Name", button: .right)
        #expect(!other.screen.contains("added"), "\(other.screen)")

        let inner = TestApp(width: 40, height: 12) {
            Table([Item(id: 1)]) { TableColumn("Name", value: \.name) }
                .tableColumnMenu(forSelectionType: Int.self) { _, _ in Button("inner") {} }
                .tableColumnMenu(forSelectionType: Int.self) { _, _ in Button("outer") {} }
                .inRegularSizeClasses()
        }
        try inner.click("alfa1", button: .right)
        #expect(inner.screen.contains("inner") && !inner.screen.contains("outer"), "\(inner.screen)")

        // A table in a cell: a click on its row is the outer table's.
        let nested = TestApp(width: 40, height: 14) {
            Table([Item(id: 1)]) {
                TableColumn("Outer") { (_: Item) in
                    Table([Item(id: 9)]) { TableColumn("Inner", value: \.name) }.frame(height: 5)
                }
                .lineLimit(5)
                .customizationID("outer")
            }
            .tableColumnMenu(forSelectionType: Int.self) { rows, column in
                Button(Model.label(rows, column)) {}
            }
            .inRegularSizeClasses()
        }
        try nested.click("alfa9", button: .right)
        #expect(nested.screen.contains("added [1] outer"), "\(nested.screen)")
    }

    @Test("Written on a group, it reaches each table in it")
    func onAGroup() throws {
        let app = TestApp(width: 40, height: 20) {
            VStack {
                Group {
                    Table([Item(id: 1)]) { TableColumn("One", value: \.name) }.frame(height: 5)
                    Table([Item(id: 2)]) { TableColumn("Two", value: \.name) }.frame(height: 5)
                }
                .tableColumnMenu { (rows: Set<Int>, _) in Button(String("added \(rows.sorted())")) {} }
            }
            .inRegularSizeClasses()
        }
        try app.click("alfa2", button: .right)
        #expect(app.screen.contains("added [2]"), "\(app.screen)")
        app.press(.escape)
        try app.click("alfa1", button: .right)
        #expect(app.screen.contains("added [1]"), "\(app.screen)")
    }

    @Test("The items a table reads keep one identity from body to body, so no memo is turned off")
    func keepsItsIdentity() {
        let menu = TableColumnMenu()
        let reference = TableColumnMenuReference(menu: menu)
        menu.refresh(replacesColumnList: false) { (_: Set<Int>, _) in Text("one") }
        #expect(reference == TableColumnMenuReference(menu: menu))
        #expect(reference != TableColumnMenuReference(menu: TableColumnMenu()))
    }

    @Test("Which column a cell is in, by its place", arguments: [
        (spacing: 0, expected: "aabbb-"), (spacing: 1, expected: "aaabbb-"), (spacing: 2, expected: "aaabbbb-"),
        (spacing: 3, expected: "aaaabbbb-"),
    ])
    func columnByPlace(spacing: Int, expected: String) {
        let columns = Table([Item(id: 1)]) {
            TableColumn("A", value: \.name).customizationID("a")
            TableColumn("B", value: \.name).customizationID("b")
        }.columns
        func column(_ x: Int) -> String {
            _TableColumnSpec.identifier(atX: x, among: columns, widths: [2, 3], left: 4, spacing: spacing) ?? "-"
        }
        #expect((4..<(4 + expected.count)).map(column).joined() == expected)
        #expect(column(3) == "-")
    }
}
