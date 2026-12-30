//  🖥️ TUI — A Terminal UI framework for Swift
//  TableColumnCustomizationTests.swift
//
//  Which columns a table shows: a column's default visibility, and a
//  TableColumnCustomization the table is bound to — what SwiftUI measured on
//  macOS 26.2 does with each.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUITables
@testable import TUITestSupport

@MainActor
@Suite("Table column customization")
struct TableColumnCustomizationTests {

    private struct Row: Identifiable, Sendable {
        let id: Int
        let name: String
        let age: Int
    }

    private static let rows = [Row(id: 1, name: "alpha", age: 30)]

    /// The titles in a table's header line.
    private func headers<V: View>(_ view: V) -> [String] {
        let buffer = renderToBuffer(view, context: makeRenderContext(width: 50, height: 8))
        guard buffer.lines.count > 1 else { return [] }
        return buffer.lines[1].stripped.split(separator: " ").map(String.init).filter { $0 != "│" }
    }

    @Test("A column hidden by default is not shown, with no customization bound")
    func defaultHidden() {
        let table = Table(Self.rows) {
            TableColumn("Name", value: \Row.name)
            TableColumn("Age") { (row: Row) in Text(verbatim: "\(row.age)") }
                .defaultVisibility(.hidden)
        }
        #expect(headers(table) == ["Name"])
    }

    @Test("A customization shows, hides, and leaves to the default")
    func customizationDecides() {
        var customization = TableColumnCustomization<Row>()
        func table() -> some View {
            Table(
                Self.rows,
                columnCustomization: Binding(get: { customization }, set: { customization = $0 })
            ) {
                TableColumn("Name", value: \Row.name).customizationID("name")
                TableColumn("Age") { (row: Row) in Text(verbatim: "\(row.age)") }
                    .customizationID("age")
                    .defaultVisibility(.hidden)
                TableColumn("Fixed", value: \Row.name)
            }
        }
        #expect(headers(table()) == ["Name", "Fixed"] as [String])
        customization[visibility: "age"] = .visible
        #expect(headers(table()) == ["Name", "Age", "Fixed"] as [String])
        customization[visibility: "name"] = .hidden
        #expect(headers(table()) == ["Age", "Fixed"] as [String])
        customization[visibility: "age"] = .automatic
        #expect(headers(table()) == ["Fixed"] as [String])
    }

    @Test("A customization reads automatic until something is stated, whatever the column's default")
    func readsAutomatic() {
        var customization = TableColumnCustomization<Row>()
        #expect(customization[visibility: "anything"] == .automatic)
        customization[visibility: "x"] = .hidden
        #expect(customization[visibility: "x"] == .hidden)
        #expect(customization != TableColumnCustomization<Row>())
        customization[visibility: "x"] = .automatic
        #expect(customization == TableColumnCustomization<Row>())
    }

    @Test("A customization survives encoding, and resetOrder keeps its visibility")
    func codable() throws {
        var customization = TableColumnCustomization<Row>()
        customization[visibility: "age"] = .visible
        customization[visibility: "name"] = .hidden
        let data = try JSONEncoder().encode(customization)
        var decoded = try JSONDecoder().decode(TableColumnCustomization<Row>.self, from: data)
        #expect(decoded == customization)
        decoded.resetOrder()
        #expect(decoded[visibility: "age"] == .visible)
    }

    /// An order saved before the table declared "new": c, a, b.
    private func savedOrder() throws -> TableColumnCustomization<Row> {
        try JSONDecoder().decode(TableColumnCustomization<Row>.self, from: Data(#"{"order":["c","a","b"]}"#.utf8))
    }

    @Test("A column the saved order does not name keeps its own place, and a move starts from the order shown")
    func moveAfterANewColumn() throws {
        var customization = try savedOrder()
        let declared = ["a", "new", "b", "c"]
        #expect(customization.currentOrder(declared: declared) == ["c", "new", "a", "b"] as [String])
        customization.move("c", toPlaceOf: "new", declared: declared)
        #expect(customization.currentOrder(declared: declared) == ["new", "c", "a", "b"] as [String])
    }

    @Test("The order drawn is the order a move starts from, with a column hidden too")
    func drawnOrderIsTheMovedOrder() throws {
        var customization = try savedOrder()
        func table() -> some View {
            Table(
                Self.rows,
                columnCustomization: Binding(get: { customization }, set: { customization = $0 })
            ) {
                TableColumn("A", value: \Row.name).customizationID("a")
                TableColumn("New", value: \Row.name).customizationID("new")
                TableColumn("B", value: \Row.name).customizationID("b")
                TableColumn("C", value: \Row.name).customizationID("c")
            }
        }
        #expect(headers(table()) == ["C", "New", "A", "B"] as [String])
        // Hidden, a column keeps its place in the order: the others stay as
        // they were, and it comes back where it was.
        customization[visibility: "a"] = .hidden
        #expect(headers(table()) == ["C", "New", "B"] as [String])
        customization.move("c", toPlaceOf: "new", declared: ["a", "new", "b", "c"])
        #expect(headers(table()) == ["New", "C", "B"] as [String])
        customization[visibility: "a"] = .automatic
        #expect(headers(table()) == ["New", "C", "A", "B"] as [String])
    }

    @Test("An order that names every column is the order, as it is stated")
    func wholeOrderIsKept() throws {
        let customization = try JSONDecoder().decode(
            TableColumnCustomization<Row>.self, from: Data(#"{"order":["c","gone","a","b","a"]}"#.utf8))
        #expect(customization.currentOrder(declared: ["a", "b", "c"]) == ["c", "a", "b"] as [String])
    }

    @Test("The columns of one identifier move past another's together, either way")
    func aGroupMovesAsOne() {
        let declared = ["a", "g", "g", "b"]
        var customization = TableColumnCustomization<Row>()
        customization.move("g", toPlaceOf: "b", declared: declared)
        #expect(customization.currentOrder(declared: declared) == ["a", "b", "g", "g"] as [String])
        customization.move("g", toPlaceOf: "a", declared: declared)
        #expect(customization.currentOrder(declared: declared) == ["g", "g", "a", "b"] as [String])
        customization.move("a", toPlaceOf: "g", declared: declared)
        #expect(customization.currentOrder(declared: declared) == ["a", "g", "g", "b"] as [String])
    }

    @Test("A modifier on a group of columns yields to one a column states itself")
    func nearestStatementWins() {
        let columns = _TableColumnList(
            of: Group {
                TableColumn("A", value: \Row.name).customizationID("a").defaultVisibility(.visible)
                TableColumn("B", value: \Row.name)
            }
            .customizationID("group")
            .defaultVisibility(.hidden)
            .disabledCustomizationBehavior(.resize)).specs
        #expect(columns.map(\.customizationID) == ["a", "group"] as [String?])
        #expect(columns.map(\.defaultVisibility) == [.visible, .hidden] as [Visibility?])
        #expect(columns.map(\.disabledCustomizationBehavior) == [.resize, .resize] as [TableColumnCustomizationBehavior?])
    }

    /// The width `saved` cells come to in a column declared `width`.
    private func shownWidth(
        saved: Int, _ column: some TableColumnContent<Row, Never>
    ) throws -> (applied: Int?, record: Int?) {
        let customization = try JSONDecoder().decode(
            TableColumnCustomization<Row>.self, from: Data(#"{"width":{"kind":\#(saved)}}"#.utf8))
        let shown = customization.shownColumns(_TableColumnList(of: column).specs)
        return (shown.first?.resizedWidth, customization[width: "kind"])
    }

    @Test("A saved width is held to what the column allows now, and kept as it was saved")
    func savedWidthIsHeld() throws {
        func column() -> TableColumn<Row, Never, Text, Text> { TableColumn("Kind", value: \Row.name) }
        #expect(try shownWidth(saved: 30, column().customizationID("kind")) == (30, 30))
        #expect(try shownWidth(saved: 30, column().width(6).customizationID("kind")) == (nil, 30))
        #expect(try shownWidth(saved: 30, column().width(min: 8, max: 12).customizationID("kind")) == (12, 30))
        #expect(try shownWidth(saved: 3, column().width(min: 8, max: 12).customizationID("kind")) == (8, 3))
        // One a user may no longer resize keeps the width it was given, as in SwiftUI.
        #expect(
            try shownWidth(saved: 30, column().customizationID("kind").disabledCustomizationBehavior(.resize)) == (30, 30))
    }

    @Test("The customization behaviors are a set")
    func behaviorSet() {
        var behaviors = TableColumnCustomizationBehavior()
        #expect(behaviors.isEmpty)
        #expect(behaviors.insert(.reorder).inserted)
        #expect(!behaviors.insert(.reorder).inserted)
        behaviors.formUnion(.visibility)
        #expect(behaviors.contains(.visibility) && !behaviors.contains(.resize))
        #expect(TableColumnCustomizationBehavior.all == [.reorder, .resize, .visibility])
        #expect(TableColumnCustomizationBehavior.all.subtracting(behaviors) == .resize)
        #expect(behaviors.remove(.reorder) == .reorder)
        #expect(behaviors.remove(.reorder) == nil)
        #expect(behaviors.symmetricDifference(.all) == [.reorder, .resize])
    }
}
