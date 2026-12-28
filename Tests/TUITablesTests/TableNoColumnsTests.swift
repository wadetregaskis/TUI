//  🖥️ TUI — A Terminal UI framework for Swift
//  TableNoColumnsTests.swift
//
//  A table whose customisation hides every column it declares keeps a way
//  back: its header line takes the secondary click, and the column key opens
//  the same menu, which lists every column to be shown again.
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

private struct File: Identifiable, Equatable {
    let id: Int
    var name: String { "alfa\(id)" }
}

@Observable
@MainActor
private final class Model {
    var selection: Set<Int> = []
    var columns = TableColumnCustomization<File>()
    /// A setting of the app's: whether it declares the Size column at all.
    var showsSize = true
}

private struct Page: View {
    @Bindable var model: Model

    var body: some View {
        Table((1...3).map(File.init), selection: $model.selection, columnCustomization: $model.columns) {
            TableColumn("Name", value: \File.name).width(8).customizationID("name")
            TableColumn("Kind") { (file: File) in Text("k\(file.id)") }.width(6).customizationID("kind")
            if model.showsSize {
                TableColumn("Size") { (file: File) in Text("s\(file.id)") }.width(6).customizationID("size")
            }
        }
        .frame(height: 12)
    }
}

@MainActor
@Suite("A table whose customisation hides every column")
struct TableNoColumnsTests {
    /// A table left showing no column: Name and Kind hidden while Size
    /// showed, as the menu allows, and then Size no longer declared.
    private func emptied() -> (Model, TestApp) {
        let model = Model()
        let app = TestApp(width: 60, height: 20) { [model] in Page(model: model).inRegularSizeClasses() }
        model.columns[visibility: "name"] = .hidden
        model.columns[visibility: "kind"] = .hidden
        app.advance(by: .milliseconds(20))
        #expect(app.screen.contains("Size") && !app.screen.contains("Name"), "precondition:\n\(app.screen)")
        model.showsSize = false
        app.advance(by: .milliseconds(20))
        return (model, app)
    }

    private func showsNoColumn(_ app: TestApp) -> Bool {
        !["Name", "Kind", "Size", "alfa1", "k1", "s1"].contains { app.screen.contains($0) }
    }

    @Test("A secondary click on its header line opens the column menu, which shows a column again")
    func headerLineTakesTheSecondaryClick() throws {
        let (model, app) = emptied()
        #expect(showsNoColumn(app), "precondition:\n\(app.screen)")
        // The header line: under the top border, inside the side one. With
        // no column the table is its border and padding, four cells wide.
        app.click(at: CellPoint(x: 1, y: 1), button: .right)
        #expect(app.screen.contains("Name") && app.screen.contains("Kind"), "the menu lists them:\n\(app.screen)")
        #expect(!app.screen.contains("Size"), "and not one the app no longer declares:\n\(app.screen)")
        try app.click("Kind")
        #expect(model.columns[visibility: "kind"] == .visible)
        #expect(app.screen.contains("k1") && !app.screen.contains("alfa1"), "\(app.screen)")
    }

    @Test("The column key opens the same menu, and Return shows its first column")
    func columnKeyOpensTheMenu() throws {
        let (model, app) = emptied()
        #expect(app.press(.character("k"), modifiers: .control))
        #expect(app.screen.contains("Name") && app.screen.contains("Kind"), "the menu lists them:\n\(app.screen)")
        app.press(.enter)
        #expect(model.columns[visibility: "name"] == .visible)
        #expect(app.screen.contains("alfa1"), "\(app.screen)")
        // With a column to pick, the key picks it again and opens nothing.
        app.press(.escape)
        let before = app.screen.text
        #expect(app.press(.character("k"), modifiers: .control))
        #expect(!app.screen.contains("Kind"), "no menu:\n\(app.screen)")
        app.press(.escape)
        #expect(app.screen.text == before)
    }

    @Test("A secondary click on the header line of a table that shows a column opens nothing past its titles")
    func onlyWhereNoColumnShows() {
        let model = Model()
        let app = TestApp(width: 60, height: 20) { [model] in Page(model: model).inRegularSizeClasses() }
        model.columns[visibility: "name"] = .hidden
        model.columns[visibility: "kind"] = .hidden
        app.advance(by: .milliseconds(20))
        let before = app.screen.text
        app.click(at: CellPoint(x: 40, y: 1), button: .right)
        #expect(app.screen.text == before, "\(app.screen)")
    }
}
