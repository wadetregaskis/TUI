//  🖥️ TUI — A Terminal UI framework for Swift
//  RowContextMenuTests.swift
//
//  Context menus on a table's and a list's rows: a `TableRow`'s own
//  `.contextMenu`, and `contextMenu(forSelectionType:menu:primaryAction:)`
//  around either container — the set of rows it acts on (measured on macOS
//  15.8: a selected row → the selection, an unselected row → that row, empty
//  space → none), which menu wins, Shift+F10 on the cursor row, and the
//  primary action that replaced `onRowActivate` (decisions A30).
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
import TUIMenus
import TUITables
import TUITesting
@testable import TUITestSupport

@Observable
@MainActor
private final class Rows {
    var selection: Set<Int> = [2, 3]
    var ran: [String] = []
    var opened: [[Int]] = []
    var shape: Shape = .selectionMenu

    enum Shape {
        /// A table with a selection menu and a primary action.
        case selectionMenu
        /// A table whose rows 1 and 2 have menus of their own, inside a view
        /// with a `.contextMenu` of its own.
        case rowMenus
        /// Both: a selection menu around rows with menus, and a cell view
        /// with one.
        case both
        /// A selection menu naming a type that is not the rows' ids.
        case wrongType
        /// A selection menu that builds nothing for empty space.
        case emptyForNone
        /// A list with a selection menu, a section header, and rows whose
        /// views carry a `.contextMenu`.
        case list
        /// A table whose selection menu builds nothing, kept for its primary
        /// action — the shape that replaced `onRowActivate`.
        case emptyMenuTable
        /// The same, on a list.
        case emptyMenuList
        /// A list with no selection binding, a selection menu around it and a
        /// `.contextMenu` around that.
        case selectionlessList
        /// A table with no selection binding and a selection menu around it.
        case selectionlessTable
        /// The selection-menu table, inside a view with a `.contextMenu`.
        case selectionMenuInMenu
        /// A list with a selection binding and no menu of its own, under a
        /// text with a `.contextMenu`.
        case listUnderMenu
        /// A list with no selection menu whose rows' views carry a
        /// `.contextMenu` each.
        case listRowMenusOnly
        /// A pull-down `Menu` above a scroll view holding a list with no menu
        /// of its own and its scrolling disabled, with lines below it to
        /// scroll to.
        case menuAboveList
    }
}

private struct Item: Identifiable, Equatable {
    let id: Int
    var name: String { "item\(id)" }
}

private struct RowsApp: App {
    let rows: Rows?

    init() { rows = nil }

    init(_ rows: Rows) { self.rows = rows }

    var body: some Scene {
        // Regular size classes in any terminal, so the table keeps its columns and header.
        WindowGroup {
            if let rows { RowsPage(rows: rows) }
        }
        .inRegularSizeClasses()
        // Motion too, for the hover a list hears.
        .mouseSupport(.full)
    }
}

private struct RowsPage: View {
    let rows: Rows
    private let items = (1...4).map(Item.init)

    var body: some View {
        switch rows.shape {
        case .selectionMenu: selectionMenuTable
        case .rowMenus: rowMenuTable.contextMenu { Button("outer") { rows.ran.append("outer") } }
        case .both: bothTable
        case .wrongType: wrongTypeTable.contextMenu { Button("outer") { rows.ran.append("outer") } }
        case .emptyForNone: emptyForNoneTable
        case .list: list
        case .emptyMenuTable: emptyMenuTable
        case .emptyMenuList: emptyMenuList
        case .selectionlessList: selectionlessList.contextMenu { Button("outer") { rows.ran.append("outer") } }
        case .selectionlessTable: selectionlessTable
        case .selectionMenuInMenu:
            selectionMenuTable.contextMenu { Button("outer") { rows.ran.append("outer") } }
        case .listUnderMenu: listUnderMenu
        case .menuAboveList: menuAboveList
        case .listRowMenusOnly:
            List(selection: Bindable(rows).selection) {
                ForEach(items) { item in
                    Text(item.name).contextMenu { Button("view \(item.id)") {} }
                }
            }
            .frame(height: 10)
        }
    }

    private func menu(_ ids: Set<Int>) -> some View {
        Button("sel \(ids.sorted().description)") { rows.ran.append("sel \(ids.sorted())") }
    }

    private var selectionMenuTable: some View {
        Table(items, selection: Bindable(rows).selection) {
            TableColumn("Name", value: \.name)
        }
        .contextMenu(forSelectionType: Int.self) { ids in
            menu(ids)
        } primaryAction: { ids in
            rows.opened.append(ids.sorted())
        }
        .frame(height: 9)
    }

    private var rowMenuTable: some View {
        Table(of: Item.self, selection: Bindable(rows).selection) {
            TableColumn("Name", value: \.name)
        } rows: {
            ForEach(items) { item in
                if item.id <= 2 {
                    TableRow(item).contextMenu { Button("row \(item.id)") { rows.ran.append("row \(item.id)") } }
                } else {
                    TableRow(item)
                }
            }
        }
        .frame(height: 9)
    }

    private var bothTable: some View {
        Table(of: Item.self, selection: Bindable(rows).selection) {
            TableColumn("Name", value: \.name)
            TableColumn("View") { item in
                Text(verbatim: "cell\(item.id)").contextMenu { Button("cellmenu") {} }
            }
        } rows: {
            ForEach(items) { item in
                TableRow(item).contextMenu { Button("row \(item.id)") {} }
            }
        }
        .contextMenu(forSelectionType: Int.self) { ids in menu(ids) }
        .frame(height: 9)
    }

    private var wrongTypeTable: some View {
        Table(items, selection: Bindable(rows).selection) {
            TableColumn("Name", value: \.name)
            TableColumn("View") { item in
                Text(verbatim: "cell\(item.id)").contextMenu { Button("cellmenu \(item.id)") {} }
            }
        }
        .contextMenu(forSelectionType: String.self) { ids in
            Button("wrong \(ids.count)") {}
        } primaryAction: { _ in
            rows.ran.append("wrong primary")
        }
        .frame(height: 9)
    }

    private var emptyForNoneTable: some View {
        Table(items, selection: Bindable(rows).selection) {
            TableColumn("Name", value: \.name)
        }
        .contextMenu(forSelectionType: Int.self) { ids in
            if !ids.isEmpty { menu(ids) }
        }
        .frame(height: 9)
    }

    private var list: some View {
        List(selection: Bindable(rows).selection) {
            Section("Header") {
                ForEach(items) { item in
                    Text(item.name).contextMenu { Button("view \(item.id)") {} }
                }
            }
        }
        .contextMenu(forSelectionType: Int.self) { ids in
            menu(ids)
        } primaryAction: { ids in
            rows.opened.append(ids.sorted())
        }
        .frame(height: 10)
    }

    private var emptyMenuTable: some View {
        Table(items, selection: Bindable(rows).selection) {
            TableColumn("Name", value: \.name)
        }
        .contextMenu(forSelectionType: Int.self) { _ in
        } primaryAction: { ids in
            rows.opened.append(ids.sorted())
        }
        .frame(height: 9)
    }

    private var emptyMenuList: some View {
        List(selection: Bindable(rows).selection) {
            ForEach(items) { item in Text(item.name) }
        }
        .contextMenu(forSelectionType: Int.self) { _ in
        } primaryAction: { ids in
            rows.opened.append(ids.sorted())
        }
        .frame(height: 9)
    }

    private var selectionlessList: some View {
        List(items) { item in
            if item.id <= 2 {
                Text(item.name).contextMenu { Button("view \(item.id)") { rows.ran.append("view \(item.id)") } }
            } else {
                Text(item.name)
            }
        }
            .contextMenu(forSelectionType: Int.self) { ids in
                menu(ids)
            } primaryAction: { ids in
                rows.opened.append(ids.sorted())
            }
            .frame(height: 9)
    }

    private var listUnderMenu: some View {
        VStack {
            Text("trigger").contextMenu { Button("outer") { rows.ran.append("outer") } }
            List(selection: Bindable(rows).selection) {
                ForEach(items) { item in Text(item.name) }
            }
            .frame(height: 8)
        }
    }

    private var menuAboveList: some View {
        VStack {
            Menu("pull") { Button("pulled") { rows.ran.append("pulled") } }
            ScrollView {
                VStack {
                    List(selection: Bindable(rows).selection) {
                        ForEach(items) { item in Text(item.name) }
                    }
                    .scrollDisabled(true)
                    .frame(height: 6)
                    ForEach(1...12, id: \.self) { Text(verbatim: "below\($0)") }
                }
            }
            .frame(height: 9)
        }
    }

    private var selectionlessTable: some View {
        Table(items) {
            TableColumn("Name", value: \.name)
        }
        .contextMenu(forSelectionType: Int.self) { ids in
            menu(ids)
        } primaryAction: { ids in
            rows.opened.append(ids.sorted())
        }
        .frame(height: 9)
    }
}

@MainActor
private final class Harness {
    let rows = Rows()
    let app: TestApp
    private var now: Int64 = 0

    init(_ shape: Rows.Shape) {
        rows.shape = shape
        app = TestApp(RowsApp(rows), width: 40, height: 16)
        frame()
        frame()
    }

    func frame() {
        now += 16_666_667
        app.frame(atNanos: now)
    }

    func position(of text: String) throws -> (x: Int, y: Int) {
        let y = try #require(app.screen.styledLines.firstIndex { $0.stripped.contains(text) }, "\(text) is not drawn")
        let line = app.screen.styledLines[y].stripped
        let range = try #require(line.range(of: text))
        return (line.distance(from: line.startIndex, to: range.lowerBound), y)
    }

    func shows(_ text: String) -> Bool { app.screen.contains(text) }

    var screen: String { app.screen.lines.joined(separator: "\n") }

    /// A secondary click — the right button, or Ctrl with the left.
    func secondaryClick(_ point: (x: Int, y: Int), ctrl: Bool = false) {
        let button: MouseButton = ctrl ? .left : .right
        app.send(MouseEvent(button: button, phase: .pressed, x: point.x, y: point.y, ctrl: ctrl))
        app.send(MouseEvent(button: button, phase: .released, x: point.x, y: point.y, ctrl: ctrl))
        frame()
    }

    /// A Ctrl-click with a frame between its press and its release — the
    /// frame on which a menu that built nothing closes. `ctrlHeldOnRelease`
    /// false lets Ctrl go before the button.
    func ctrlClickAcrossAFrame(_ point: (x: Int, y: Int), ctrlHeldOnRelease: Bool = true) {
        app.send(MouseEvent(button: .left, phase: .pressed, x: point.x, y: point.y, ctrl: true))
        frame()
        app.send(
            MouseEvent(button: .left, phase: .released, x: point.x, y: point.y, ctrl: ctrlHeldOnRelease))
        frame()
    }

    func key(_ event: KeyEvent) {
        app.send(event)
        frame()
    }

    /// Puts the cursor on row 0 (item1, unselected). Every shape starts with
    /// rows 2 and 3 selected, and a list's cursor starts on the first row of
    /// the selection it starts with — item2 — since stage 1 of
    /// `Documentation/Historical/Lists, tables and tabs/The first key from an empty selection.md`
    /// (2026-11-16, both modes; none of these lists uses
    /// `.selectionFollowsCursor()`, so Up only moves the cursor). Before it the
    /// cursor started on row 0, which these tests counted on.
    func cursorToFirstRow() { key(KeyEvent(key: .up)) }

    /// Closes whatever menu is up.
    func escape() { key(KeyEvent(key: .escape)) }
}

@MainActor
@Suite("Context menus on a table's and a list's rows")
struct RowContextMenuTests {
    @Test("A right-click on a selected row acts on the selection, on another row on that row, on empty space on none")
    func selectionMenuSets() throws {
        let harness = Harness(.selectionMenu)
        harness.secondaryClick(try harness.position(of: "item2"))
        #expect(harness.shows("sel [2, 3]"), "\(harness.screen)")
        harness.escape()
        harness.secondaryClick(try harness.position(of: "item1"))
        #expect(harness.shows("sel [1]"), "\(harness.screen)")
        harness.escape()
        let below = try harness.position(of: "item4")
        harness.secondaryClick((below.x, below.y + 2))
        #expect(harness.shows("sel []"), "\(harness.screen)")
        harness.escape()
        #expect(harness.rows.selection == [2, 3], "a menu click changed the selection")
    }

    @Test("Choosing an item runs it; a Ctrl-click opens the menu as a right-click does")
    func chooseAndCtrlClick() throws {
        let harness = Harness(.selectionMenu)
        harness.secondaryClick(try harness.position(of: "item4"), ctrl: true)
        #expect(harness.shows("sel [4]"), "\(harness.screen)")
        #expect(harness.rows.selection == [2, 3], "the Ctrl-click toggled a row instead")
        harness.key(KeyEvent(key: .down))
        harness.key(KeyEvent(key: .enter))
        #expect(harness.rows.ran == ["sel [4]"] as [String])
        #expect(!harness.shows("sel [4]"))
    }

    @Test("Shift+F10, and the Menu key, open the menu on the cursor row by the same rule")
    func keyboardOpens() throws {
        // The cursor starts on the selection's first row (item2, stage 1), so
        // a fresh table's Shift+F10 acts on the selection.
        let fresh = Harness(.selectionMenu)
        fresh.key(KeyEvent(key: .f10, shift: true))
        #expect(fresh.shows("sel [2, 3]"), "\(fresh.screen)")
        // On row 0 (item1), which is not selected, it acts on that row.
        let first = Harness(.selectionMenu)
        first.cursorToFirstRow()
        first.key(KeyEvent(key: .f10, shift: true))
        #expect(first.shows("sel [1]"), "\(first.screen)")
        let second = Harness(.selectionMenu)
        second.cursorToFirstRow()
        second.key(KeyEvent(key: .down))
        second.key(KeyEvent(key: .f10, shift: true))
        #expect(second.shows("sel [2, 3]"), "\(second.screen)")
        // The Menu key, where the terminal reports it, is the same key; on a
        // list too.
        let third = Harness(.selectionMenu)
        third.cursorToFirstRow()
        third.key(KeyEvent(key: .menu))
        #expect(third.shows("sel [1]"), "\(third.screen)")
        let list = Harness(.list)
        list.key(KeyEvent(key: .down))
        list.key(KeyEvent(key: .menu))
        #expect(list.shows("sel ["), "\(list.screen)")
    }

    @Test("primaryAction: Return on a selected cursor row acts on the selection, on another on that row; a double-click on its row")
    func primaryAction() throws {
        let harness = Harness(.selectionMenu)
        // From row 0: without it the cursor starts on item2 (stage 1), the
        // Down below lands on item3, and the two after it wrap past item4 to
        // item1.
        harness.cursorToFirstRow()
        harness.key(KeyEvent(key: .down))
        harness.key(KeyEvent(key: .enter))
        #expect(harness.rows.opened == [[2, 3]] as [[Int]])
        harness.key(KeyEvent(key: .down))
        harness.key(KeyEvent(key: .down))
        harness.key(KeyEvent(key: .enter))
        #expect(harness.rows.opened == [[2, 3], [4]] as [[Int]])
        #expect(harness.rows.selection == [2, 3] as Set<Int>, "Return selected as well as activating")
        let row = try harness.position(of: "item1")
        for _ in 0..<2 {
            harness.app.send(MouseEvent(button: .left, phase: .pressed, x: row.x, y: row.y))
            harness.app.send(MouseEvent(button: .left, phase: .released, x: row.x, y: row.y))
            harness.frame()
        }
        #expect(harness.rows.opened == [[2, 3], [4], [1]] as [[Int]], "\(harness.rows.opened)")
    }

    @Test("A row's own menu opens on it; a row without one leaves the click to the menu around the table")
    func rowMenus() throws {
        let harness = Harness(.rowMenus)
        harness.secondaryClick(try harness.position(of: "item2"))
        #expect(harness.shows("row 2"), "\(harness.screen)")
        harness.escape()
        harness.secondaryClick(try harness.position(of: "item3"))
        #expect(harness.shows("outer"), "\(harness.screen)")
        #expect(!harness.shows("row 3"))
        harness.escape()
        // A click puts the cursor on item1 (and the focus on the table), whose
        // own menu Shift+F10 opens; a row without one opens nothing.
        let first = try harness.position(of: "item1")
        harness.app.send(MouseEvent(button: .left, phase: .pressed, x: first.x, y: first.y))
        harness.app.send(MouseEvent(button: .left, phase: .released, x: first.x, y: first.y))
        harness.frame()
        harness.key(KeyEvent(key: .f10, shift: true))
        #expect(harness.shows("row 1"), "Shift+F10 did not open the cursor row's menu:\n\(harness.screen)")
        harness.escape()
        harness.key(KeyEvent(key: .down))
        harness.key(KeyEvent(key: .down))
        harness.key(KeyEvent(key: .f10, shift: true))
        #expect(!harness.shows("row 3"), "\(harness.screen)")
    }

    /// A `.contextMenu` on a list row's view is no focus stop of its own —
    /// three of them used to be three Tab stops ahead of the list (DEVS known
    /// defect 30) — and the list's Shift+F10 opens the cursor row's.
    @Test("A list row's own context menu opens from the list's Shift+F10, and is no focus stop")
    func listRowMenuOpensFromTheList() throws {
        let harness = Harness(.listRowMenusOnly)
        harness.cursorToFirstRow()
        harness.key(KeyEvent(key: .f10, shift: true))
        #expect(harness.shows("view 1"), "the cursor row's menu: \(harness.screen)")
        harness.escape()
        // The cursor stayed on the row whose menu it was.
        harness.key(KeyEvent(key: .f10, shift: true))
        #expect(harness.shows("view 1"), "again, after the menu closed: \(harness.screen)")
        harness.escape()
        harness.key(KeyEvent(key: .down))
        harness.key(KeyEvent(key: .f10, shift: true))
        #expect(harness.shows("view 2") && !harness.shows("view 1"), "\(harness.screen)")
        harness.escape()
        // A right-click still opens the menu of the row it lands on.
        harness.secondaryClick(try harness.position(of: "item3"))
        #expect(harness.shows("view 3"), "\(harness.screen)")
        harness.escape()
        // And Tab has nowhere else to go: the list is the only stop.
        harness.key(KeyEvent(key: .tab))
        harness.key(KeyEvent(key: .f10, shift: true))
        #expect(harness.shows("view 2"), "the list kept the focus: \(harness.screen)")
    }

    @Test("The selection menu wins over a row's own menu and a cell view's")
    func selectionMenuWins() throws {
        let harness = Harness(.both)
        harness.secondaryClick(try harness.position(of: "cell1"))
        #expect(harness.shows("sel [1]"), "\(harness.screen)")
        #expect(!harness.shows("cellmenu") && !harness.shows("row 1"))
        harness.escape()
        harness.secondaryClick(try harness.position(of: "item3"))
        #expect(harness.shows("sel [2, 3]"), "\(harness.screen)")
    }

    @Test("A selection menu for another item type never activates")
    func wrongType() throws {
        let harness = Harness(.wrongType)
        harness.secondaryClick(try harness.position(of: "item1"))
        #expect(!harness.shows("wrong"), "\(harness.screen)")
        #expect(harness.shows("outer"), "the click did not reach the menu around the table")
        harness.escape()
        // The menu that never activates leaves a cell view's own menu be.
        harness.secondaryClick(try harness.position(of: "cell2"))
        #expect(harness.shows("cellmenu 2"), "\(harness.screen)")
        harness.escape()
        harness.key(KeyEvent(key: .enter))
        #expect(!harness.rows.ran.contains("wrong primary"))
    }

    @Test("A menu that builds nothing does not open, and leaves the keyboard alone")
    func emptyMenu() throws {
        let harness = Harness(.emptyForNone)
        let below = try harness.position(of: "item4")
        harness.secondaryClick((below.x, below.y + 2))
        harness.frame()
        #expect(!harness.shows("sel ["), "\(harness.screen)")
        // The table still takes its keys: no menu section holds the keyboard.
        harness.cursorToFirstRow()
        harness.key(KeyEvent(key: .f10, shift: true))
        #expect(harness.shows("sel [1]"), "\(harness.screen)")
    }

    @Test("A list's selection menu: the same rule, a header is empty space, and a row view's menu yields")
    func listSelectionMenu() throws {
        let harness = Harness(.list)
        harness.secondaryClick(try harness.position(of: "item3"))
        #expect(harness.shows("sel [2, 3]"), "\(harness.screen)")
        #expect(!harness.shows("view 3"))
        harness.escape()
        harness.secondaryClick(try harness.position(of: "item4"))
        #expect(harness.shows("sel [4]"), "\(harness.screen)")
        harness.escape()
        harness.secondaryClick(try harness.position(of: "Header"))
        #expect(harness.shows("sel []"), "\(harness.screen)")
        harness.escape()
        harness.key(KeyEvent(key: .down))
        harness.key(KeyEvent(key: .down))
        harness.key(KeyEvent(key: .enter))
        #expect(harness.rows.opened.count == 1, "\(harness.rows.opened)")
    }

    @Test(
        "A Ctrl-click on a menu that builds nothing is spent, though the menu closed before the release",
        arguments: [false, true])
    func emptyMenuCtrlClickIsSpent(onList: Bool) throws {
        let harness = Harness(onList ? .emptyMenuList : .emptyMenuTable)
        harness.ctrlClickAcrossAFrame(try harness.position(of: "item1"))
        #expect(harness.rows.selection == [2, 3], "the release toggled the row:\n\(harness.screen)")
        harness.ctrlClickAcrossAFrame(try harness.position(of: "item4"), ctrlHeldOnRelease: false)
        #expect(harness.rows.selection == [2, 3], "the release selected the row:\n\(harness.screen)")
        // An Option-click still toggles: the menu has the Ctrl-click only.
        let row = try harness.position(of: "item1")
        harness.app.send(MouseEvent(button: .left, phase: .pressed, x: row.x, y: row.y, meta: true))
        harness.app.send(MouseEvent(button: .left, phase: .released, x: row.x, y: row.y, meta: true))
        harness.frame()
        #expect(harness.rows.selection == [1, 2, 3], "\(harness.screen)")
    }

    @Test("A list with no selection binding takes no selection menu and no primary action, as SwiftUI's")
    func selectionlessListTakesNoMenu() throws {
        let harness = Harness(.selectionlessList)
        harness.secondaryClick(try harness.position(of: "item3"))
        #expect(!harness.shows("sel ["), "\(harness.screen)")
        #expect(harness.shows("outer"), "the click did not go on to the menu around the list:\n\(harness.screen)")
        harness.escape()
        // A row view's own menu is its own again.
        harness.secondaryClick(try harness.position(of: "item2"))
        #expect(harness.shows("view 2"), "\(harness.screen)")
        #expect(!harness.shows("sel ["))
        harness.escape()
        harness.key(KeyEvent(key: .down))
        harness.key(KeyEvent(key: .enter))
        let row = try harness.position(of: "item3")
        for _ in 0..<2 {
            harness.app.send(MouseEvent(button: .left, phase: .pressed, x: row.x, y: row.y))
            harness.app.send(MouseEvent(button: .left, phase: .released, x: row.x, y: row.y))
            harness.frame()
        }
        #expect(harness.rows.opened.isEmpty, "\(harness.rows.opened)")
    }

    @Test("A table with no selection binding takes the menu and the primary action, per row: Return on the cursor row")
    func selectionlessTableActsPerRow() throws {
        // B-D4T-1: where macOS's Return does nothing, TUI's acts on the
        // cursor row; a double-click and a right-click act on the row clicked,
        // as macOS's do.
        let harness = Harness(.selectionlessTable)
        harness.key(KeyEvent(key: .down))
        harness.key(KeyEvent(key: .enter))
        #expect(harness.rows.opened == [[2]] as [[Int]], "\(harness.rows.opened)")
        let row = try harness.position(of: "item3")
        for _ in 0..<2 {
            harness.app.send(MouseEvent(button: .left, phase: .pressed, x: row.x, y: row.y))
            harness.app.send(MouseEvent(button: .left, phase: .released, x: row.x, y: row.y))
            harness.frame()
        }
        #expect(harness.rows.opened == [[2], [3]] as [[Int]], "\(harness.rows.opened)")
        harness.secondaryClick(try harness.position(of: "item4"))
        #expect(harness.shows("sel [4]"), "\(harness.screen)")
    }

    @Test("A right-click on a table's column header opens no row menu: it goes on to the menu around the table")
    func headerIsNotEmptySpace() throws {
        let harness = Harness(.selectionMenuInMenu)
        harness.secondaryClick(try harness.position(of: "Name"))
        #expect(!harness.shows("sel ["), "\(harness.screen)")
        #expect(harness.shows("outer"), "\(harness.screen)")
        harness.escape()
        // Below the rows is still the table's empty space.
        let below = try harness.position(of: "item4")
        harness.secondaryClick((below.x, below.y + 2))
        #expect(harness.shows("sel []"), "\(harness.screen)")
    }

    @Test(
        "The release of a press that opened a menu elsewhere selects no row of a list without one, with or without a frame between",
        arguments: [false, true])
    func menuOpeningPressSpendsItsReleaseOnAList(frameBetween: Bool) throws {
        // The list has no selection menu, so its handler had none to ask about
        // the gesture: a release that reached a row before a frame drew the
        // `.contextMenu` was a click there, carrying the press's Ctrl.
        let harness = Harness(.listUnderMenu)
        let trigger = try harness.position(of: "trigger")
        let row = try harness.position(of: "item1")
        harness.app.send(MouseEvent(button: .left, phase: .pressed, x: trigger.x, y: trigger.y, ctrl: true))
        if frameBetween { harness.frame() }
        harness.app.send(MouseEvent(button: .left, phase: .released, x: row.x, y: row.y))
        harness.frame()
        #expect(harness.rows.selection == [2, 3], "the release toggled the row:\n\(harness.screen)")
        #expect(harness.shows("outer"), "a click's release closed the menu:\n\(harness.screen)")
    }

    @Test("A menu's press that outlived its gesture leaves a list's motion and wheel alone")
    func staleMenuPressLeavesMotionAndWheel() throws {
        // The press opens the menu and its release never comes — lost — so the
        // record that the press opened a pop-up stands until the next press.
        // Motion and the wheel over a list in that time are nobody's gesture.
        let harness = Harness(.menuAboveList)
        let pull = try harness.position(of: "pull")
        harness.app.send(MouseEvent(button: .left, phase: .pressed, x: pull.x, y: pull.y))
        harness.frame()
        #expect(harness.shows("pulled"), "\(harness.screen)")
        harness.escape()
        #expect(!harness.shows("pulled"), "\(harness.screen)")
        let row = try harness.position(of: "item2")
        harness.app.send(MouseEvent(button: .none, phase: .moved, x: row.x, y: row.y))
        harness.frame()
        // A move within the row changes nothing, and asks for no render.
        #expect(
            !harness.app.send(MouseEvent(button: .none, phase: .moved, x: row.x + 1, y: row.y)),
            "the list spent the move")
        // The list cannot scroll, so the wheel goes on to the scroll view
        // around it.
        let below = try harness.position(of: "below1")
        harness.app.send(MouseEvent(button: .scrollDown, phase: .scrolled, x: row.x + 1, y: row.y))
        harness.frame()
        let scrolled = try harness.position(of: "below1")
        #expect(scrolled.y < below.y, "the list ate the wheel:\n\(harness.screen)")
        #expect(harness.rows.ran.isEmpty && harness.rows.selection == [2, 3])
    }

    @Test(
        "A row menu let go of away from it closes, with or without a frame between press and release",
        arguments: [false, true], [false, true])
    func heldRowMenuLetGoCloses(onList: Bool, frameBetween: Bool) throws {
        // A Ctrl-press on item3 opens the menu at the press, hanging below it;
        // a drag up to item1 and a release there is a hold let go away from
        // the menu. Drawn, the menu's backdrop takes that release and closes
        // the menu; in one input batch, before any frame has drawn it, the
        // release lands on the rows — and closes it all the same, running
        // nothing.
        let harness = Harness(onList ? .list : .selectionMenu)
        let press = try harness.position(of: "item3")
        let away = try harness.position(of: "item1")
        harness.app.send(MouseEvent(button: .left, phase: .pressed, x: press.x, y: press.y, ctrl: true))
        if frameBetween { harness.frame() }
        harness.app.send(MouseEvent(button: .left, phase: .dragged, x: away.x, y: away.y))
        if frameBetween { harness.frame() }
        harness.app.send(MouseEvent(button: .left, phase: .released, x: away.x, y: away.y))
        harness.frame()
        #expect(!harness.shows("sel ["), "letting go left the menu up:\n\(harness.screen)")
        #expect(harness.rows.ran.isEmpty, "\(harness.rows.ran)")
        #expect(harness.rows.selection == [2, 3], "\(harness.screen)")
        // A press that never moved is a click, and leaves the menu up either way.
        harness.app.send(MouseEvent(button: .left, phase: .pressed, x: press.x, y: press.y, ctrl: true))
        if frameBetween { harness.frame() }
        harness.app.send(MouseEvent(button: .left, phase: .released, x: press.x, y: press.y))
        harness.frame()
        #expect(harness.shows("sel [2, 3]"), "a click closed the menu:\n\(harness.screen)")
    }

    @Test("Shift+F10 on a list hangs the menu under the cursor row")
    func listKeyboardMenuHangsUnderTheCursorRow() throws {
        let harness = Harness(.list)
        // Up onto item1, past the header, then Down twice onto item3.
        harness.cursorToFirstRow()
        harness.key(KeyEvent(key: .down))
        harness.key(KeyEvent(key: .down))
        let row = try harness.position(of: "item3")
        harness.key(KeyEvent(key: .f10, shift: true))
        let menu = try harness.position(of: "sel [")
        #expect(menu.y > row.y && menu.y <= row.y + 2, "\(harness.screen)")
    }
}
