//  🖥️ TUI — A Terminal UI framework for Swift
//  TableTypeSelectColumnsTests.swift
//
//  Type select in a `Table` finds a row by any of its cells, row by row, each
//  row's cells read in column order, as a macOS table's does (owner ruling
//  TABLE-ANYCOL (b), 2026-12-01; measured,
//  `Tools/SwiftUIProbes/Type select by a row's text (HUNT-TYPESELECT)/`). A
//  cell whose stated equivalent is empty is out of it alone, and a column can
//  be taken out whole (`typeSelectSkipsCells()`, the file panel's).
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUILists
@testable import TUITables
@testable import TUITestSupport

@MainActor
@Suite("Type select over a table's columns")
struct TableTypeSelectColumnsTests {
    private struct Place: Identifiable {
        let id: String
        let city: String
    }

    /// The probe's tables: alpha/Bonn, bravo/Rome, charlie/Oslo, and
    /// alpha/Madrid, bravo/Paris, charlie/Tokyo.
    private static let order = [
        Place(id: "alpha", city: "Bonn"), Place(id: "bravo", city: "Rome"), Place(id: "charlie", city: "Oslo"),
    ]
    private static let cities = [
        Place(id: "alpha", city: "Madrid"), Place(id: "bravo", city: "Paris"), Place(id: "charlie", city: "Tokyo"),
    ]

    /// Renders `view` twice, the first pass registering and the second
    /// focusing, then hands back its handler and a function that types a key
    /// and renders again.
    private func harness<V: View>(_ view: V, height: Int = 10) -> (
        handler: ItemListHandler<String>?, type: (Character) -> Void
    ) {
        let context = makeRenderContext(width: 40, height: height)
        _ = renderToBuffer(view, context: context)
        _ = renderToBuffer(view, context: context)
        let manager = context.environment.focusManager
        let handler = manager?.currentFocused as? ItemListHandler<String>
        return (
            handler,
            { character in
                _ = manager?.dispatchKeyEvent(KeyEvent(key: .character(character)))
                _ = renderToBuffer(view, context: context)
            }
        )
    }

    private func table(_ places: [Place]) -> some View {
        Table(places, selection: .constant(String?.none)) {
            TableColumn("Name", value: \.id)
            TableColumn("City", value: \.city)
        }
    }

    @Test("From the last row, b finds the first row's second column before the second row's first")
    func rowByRow() {
        let (handler, type) = harness(table(Self.order))
        handler?.focusedIndex = 2
        type("b")
        #expect(handler?.focusedIndex == 0, "Bonn, alpha's city, as macOS finds it")
    }

    @Test("A letter only a later column starts with finds that row; its first column's still finds its own")
    func laterColumn() {
        let (handler, type) = harness(table(Self.cities))
        type("p")
        #expect(handler?.focusedIndex == 1, "Paris")
        let (again, typeAgain) = harness(table(Self.cities))
        typeAgain("c")
        #expect(again?.focusedIndex == 2, "charlie")
    }

    @Test("A letter inside words, starting no cell, finds nothing")
    func prefixOnly() {
        let (handler, type) = harness(table(Self.order))
        type("l")
        #expect(handler?.focusedIndex == 0)
    }

    @Test("A view cell's empty equivalent takes that cell out, and its row is still found by its others")
    func emptyEquivalent() {
        let view = Table(Self.order, selection: .constant(String?.none)) {
            TableColumn("Name", value: \.id)
            TableColumn("City") { (place: Place) in
                Text(verbatim: place.city).typeSelectEquivalent(place.id == "alpha" ? "" : place.city)
            }
        }
        let (handler, type) = harness(view)
        handler?.focusedIndex = 2
        type("b")
        #expect(handler?.focusedIndex == 1, "bravo: alpha's Bonn is out")
        let (again, typeAgain) = harness(view)
        again?.focusedIndex = 2
        typeAgain("a")
        #expect(again?.focusedIndex == 0, "alpha, by its name")
    }

    @Test("A column taken out of type select is read for none of its cells")
    func skippedColumn() {
        let view = Table(Self.cities, selection: .constant(String?.none)) {
            TableColumn("Name", value: \.id)
            TableColumn("City", value: \.city).typeSelectSkipsCells()
        }
        let (handler, type) = harness(view)
        type("p")
        #expect(handler?.focusedIndex == 0, "Paris is out")
    }

    @Test("A row far out of sight is found by a later column")
    func undrawnRow() {
        let places = (0..<1_000).map { Place(id: "row \($0)", city: $0 == 900 ? "Zagreb" : "Lima") }
        let (handler, type) = harness(table(places), height: 8)
        type("z")
        #expect(handler?.focusedIndex == 900)
    }
}
