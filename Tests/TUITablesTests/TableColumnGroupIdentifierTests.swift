//  🖥️ TUI — A Terminal UI framework for Swift
//  TableColumnGroupIdentifierTests.swift
//
//  A group of columns that share a customization identifier is picked, moved
//  and hidden as one column is, by the keyboard, the pointer and the menu.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUITables
import TUITesting

private struct Item: Identifiable {
    let id: Int
}

/// A table whose second and third columns share an identifier.
private struct GroupPage: View {
    @State private var columns = TableColumnCustomization<Item>()

    var body: some View {
        Table([Item(id: 1)], columnCustomization: $columns) {
            TableColumn("Alfa") { (_: Item) in Text("a") }.width(6).customizationID("a")
            Group {
                TableColumn("Golf") { (_: Item) in Text("g") }.width(6)
                TableColumn("Hotel") { (_: Item) in Text("h") }.width(6)
            }
            .customizationID("g")
            TableColumn("Bravo") { (_: Item) in Text("b") }.width(6).customizationID("b")
        }
        .frame(width: 50, height: 8)
        .environment(\.horizontalSizeClass, .regular)
    }
}

@MainActor
@Suite("Columns that share a customization identifier")
struct TableColumnGroupIdentifierTests {
    private let app = TestApp(width: 50, height: 16) { GroupPage() }

    /// The titles shown, in order.
    private var titles: [String] {
        let words = ["Alfa", "Golf", "Hotel", "Bravo"]
        let header = app.screen.lines.first { line in words.contains { line.contains($0) } } ?? ""
        return words.filter { header.contains($0) }
            .sorted { header.range(of: $0)!.lowerBound < header.range(of: $1)!.lowerBound }
    }

    @Test("The keyboard's pick steps past the group, and moves it past its neighbour")
    func keyboard() {
        #expect(titles == ["Alfa", "Golf", "Hotel", "Bravo"], "\(app.screen)")
        app.press(.character("k"), modifiers: .control)
        app.press(.right)
        app.press(.character(">"))
        #expect(titles == ["Alfa", "Bravo", "Golf", "Hotel"], "\(app.screen)")
        app.press(.character("<"), times: 2)
        #expect(titles == ["Golf", "Hotel", "Alfa", "Bravo"], "\(app.screen)")
        // Alfa, then Bravo, one step each: moved before Alfa, Bravo is second to the group.
        app.press(.right, times: 2)
        app.press(.character("<"))
        #expect(titles == ["Golf", "Hotel", "Bravo", "Alfa"], "\(app.screen)")
    }

    @Test("A title dragged onto its neighbour takes the group with it")
    func pointer() throws {
        try app.drag(from: "Golf", to: "Bravo")
        #expect(titles == ["Alfa", "Bravo", "Golf", "Hotel"], "\(app.screen)")
        try app.drag(from: "Hotel", to: "Alfa")
        #expect(titles == ["Golf", "Hotel", "Alfa", "Bravo"], "\(app.screen)")
    }

    @Test("The last identifier shown cannot be hidden, however many columns have it")
    func lastIdentifier() throws {
        for title in ["Alfa", "Bravo"] {
            try app.click(title, button: .right)
            try app.click("Hide “\(title)”")
        }
        #expect(titles == ["Golf", "Hotel"], "\(app.screen)")
        try app.click("Golf", button: .right)
        try app.click("Hide “Golf”")
        app.press(.escape)
        #expect(titles == ["Golf", "Hotel"], "\(app.screen)")
    }
}
