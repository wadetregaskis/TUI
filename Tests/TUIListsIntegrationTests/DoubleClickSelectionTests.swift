//  🖥️ TUI — A Terminal UI framework for Swift
//  DoubleClickSelectionTests.swift
//
//  A double-click on a row of a single-selection `List` or `Table` leaves the
//  row selected: the click that clears a single selection is a second,
//  separate one.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIApp
import TUIFoundation
import TUILists
import TUITables
import TUITesting
@testable import TUITestSupport

@MainActor
@Suite("A double-click and a single selection")
struct DoubleClickSelectionTests {
    private struct Person: Identifiable {
        let id: String
    }

    private static let people = ["Ada", "Mei", "Tom"].map(Person.init(id:))

    /// What the app chose and opened.
    @MainActor
    private final class Model {
        var chosen: String?
        var opened: [String] = []
    }

    private func binding(_ model: Model) -> Binding<String?> {
        Binding(get: { model.chosen }, set: { model.chosen = $0 })
    }

    private func list(_ model: Model, opens: Bool) -> TestApp {
        let chosen = binding(model)
        return TestApp(width: 30, height: 10) {
            if opens {
                List(Self.people, selection: chosen) { Text($0.id) }
                    .contextMenu(forSelectionType: String.self) { _ in } primaryAction: {
                        model.opened += $0.sorted()
                    }
            } else {
                List(Self.people, selection: chosen) { Text($0.id) }
            }
        }
    }

    private func table(_ model: Model, opens: Bool) -> TestApp {
        let chosen = binding(model)
        return TestApp(width: 30, height: 10) {
            if opens {
                Table(Self.people, selection: chosen) { TableColumn("Name", value: \Person.id) }
                    .contextMenu(forSelectionType: String.self) { _ in } primaryAction: {
                        model.opened += $0.sorted()
                    }
            } else {
                Table(Self.people, selection: chosen) { TableColumn("Name", value: \Person.id) }
            }
        }
    }

    @Test("It leaves the row selected, from none selected and from that row selected", arguments: [false, true])
    func doubleClickKeepsTheRow(isTable: Bool) throws {
        let model = Model()
        let app = isTable ? table(model, opens: false) : list(model, opens: false)
        // Two clicks with no time between them: one double-click.
        try app.click("Mei")
        #expect(model.chosen == "Mei")
        try app.click("Mei")
        #expect(model.chosen == "Mei", "the second click of the pair does not clear it")
        // And from the row selected, well after that gesture.
        app.advance(by: .seconds(5))
        try app.click("Mei")
        try app.click("Mei")
        #expect(model.chosen == "Mei")
    }

    @Test("A second, separate click still clears it", arguments: [false, true])
    func separateClickClears(isTable: Bool) throws {
        let model = Model()
        let app = isTable ? table(model, opens: false) : list(model, opens: false)
        try app.click("Mei")
        #expect(model.chosen == "Mei")
        app.advance(by: .seconds(5))
        try app.click("Mei")
        #expect(model.chosen == nil)
    }

    @Test("A double-click that opens the selected row leaves it selected", arguments: [false, true])
    func openingKeepsTheRow(isTable: Bool) throws {
        let model = Model()
        let app = isTable ? table(model, opens: true) : list(model, opens: true)
        try app.click("Mei")
        #expect(model.chosen == "Mei")
        app.advance(by: .seconds(5))
        try app.click("Mei")
        try app.click("Mei")
        #expect(model.opened == ["Mei"])
        #expect(model.chosen == "Mei")
    }
}
