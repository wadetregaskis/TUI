//  🖥️ TUI — A Terminal UI framework for Swift
//  ResizeChosenAndForcedTests.swift
//
//  What a smaller terminal forces, and what the person chose
//  (`Documentation/Layout and scrolling/Scroll anchoring.md` §6): a focused
//  row, control or caret is kept in view on a shrink (RESIZE-FOCUS (a), owner,
//  2026-12-01, a deliberate difference from AppKit), the position the person
//  chose comes back when there is room, and an action at the small size
//  chooses again. `ResizeRoundTripTests` takes every scenario through the
//  whole trip; these pin the steps of it.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

import TUIPickers
import TUIPresentation
import TUITables
import TUITesting
import TUITextInput

private struct TableItem: Identifiable {
    let id: Int
    var name: String { "Name \(id)" }
}

private struct ListPage: View {
    @State private var sel: Int?
    var body: some View { List(0..<100, id: \.self, selection: $sel) { i in Text("Row \(i)") } }
}

private struct TablePage: View {
    let items = (0..<100).map(TableItem.init)
    @State private var sel: TableItem.ID?
    var body: some View { Table(items, selection: $sel) { TableColumn("Name", value: \.name) } }
}

private struct EditorPage: View {
    @State private var text = (0..<40).map { "Paragraph \($0), long enough that it wraps at a narrow width." }
        .joined(separator: "\n")
    var body: some View { TextEditor(text: $text) }
}

/// The same three controls in two arrangements, as the Example's Pickers page
/// lays out its sections: a row where there is room for it, a column where
/// there is not.
private struct ArrangedPage: View {
    @State private var size = 1
    @State private var bold = false

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 2) { controls }
            VStack(alignment: .leading) { controls }
        }
    }

    @ViewBuilder private var controls: some View {
        Button("First") {}
        Picker("Size", selection: $size) {
            Text("Small").tag(0)
            Text("Large").tag(1)
        }
        .pickerStyle(.radioGroup)
        Toggle("Bold", isOn: $bold)
        Text("A note wide enough that the row needs a wide terminal to stand in")
    }
}

@MainActor
@Suite("A resize forces what it must, and gives back what the person chose")
struct ResizeChosenAndForcedTests {
    @Test("A shrink keeps a focused list's cursor row in view, and growing back shows the rows it showed")
    func listCursorKeptInView() {
        let app = TestApp { ListPage() }
        app.press(.tab)
        app.press(.down, times: 50)
        let before = app.screen
        app.resize(width: 40, height: 12)
        #expect(app.screen.contains("Row 50"), "\(app.screen)")
        app.resize(width: 80, height: 24)
        #expect(app.screen == before, "\(app.screen)")
    }

    @Test("A shrink keeps a focused table's cursor row in view, and growing back shows the rows it showed")
    func tableCursorKeptInView() {
        let app = TestApp { TablePage() }
        app.press(.tab)
        app.press(.down, times: 50)
        let before = app.screen
        app.resize(width: 40, height: 12)
        #expect(app.screen.contains("Name 50"), "\(app.screen)")
        app.resize(width: 80, height: 24)
        #expect(app.screen == before, "\(app.screen)")
    }

    @Test("A list without the focus is not scrolled by a shrink")
    func unfocusedListLeftAlone() throws {
        let app = TestApp {
            VStack {
                Button("Elsewhere") {}
                ListPage()
            }
        }
        app.press(.tab)
        app.press(.down, times: 50)
        app.press(.tab, modifiers: .shift)
        #expect(app.focusedID?.hasPrefix("button") == true, "\(app.focusedID ?? "nil")")
        let top = try #require(topRow(app))
        app.resize(width: 40, height: 12)
        #expect(topRow(app) == top, "\(app.screen)")
        #expect(!app.screen.contains("Row 50"), "\(app.screen)")
    }

    /// The first row a list shows, as "Row n".
    private func topRow(_ app: TestApp) -> String? {
        for line in app.screen.lines {
            guard let start = line.range(of: "Row ") else { continue }
            let digits = line[start.upperBound...].prefix { $0.isNumber }
            return "Row \(digits)"
        }
        return nil
    }

    @Test("An arrow at the small size chooses again: growing back keeps where it left the rows")
    func arrowAtTheSmallSizeChooses() throws {
        let app = TestApp { ListPage() }
        app.press(.tab)
        app.press(.down, times: 50)
        app.resize(width: 40, height: 12)
        app.press(.down)
        let top = try #require(topRow(app))
        app.resize(width: 80, height: 24)
        #expect(topRow(app) == top, "\(app.screen)")
        #expect(app.screen.contains("Row 51"))
    }

    @Test("A shrink keeps a text editor's caret in view, and growing back puts the same text at the top")
    func editorCaretKeptInView() {
        let app = TestApp { EditorPage() }
        app.press(.tab)
        app.press(.down, times: 20)
        let before = app.screen
        app.resize(width: 30, height: 6)
        app.resize(width: 50, height: 9)
        app.resize(width: 80, height: 24)
        #expect(app.screen == before, "\(app.screen)")
    }

    @Test("A sheet's Resize stop given no room hands the focus on, and takes it back when there is room")
    func focusComesBackToTheResizeStop() {
        let app = TestApp {
            Text("PAGE")
                .sheet(isPresented: .constant(true)) {
                    Dialog(title: "Sheet") {
                        Button("First") {}
                        Button("Second") {}
                    }
                }
        }
        for _ in 0..<6 where !(app.focusedID ?? "").hasPrefix("sheet-resize") { app.press(.tab) }
        let resize = app.focusedID
        #expect(resize?.hasPrefix("sheet-resize") == true)
        app.resize(width: 1, height: 1)
        #expect(app.focusedID != resize, "the stop has no room at 1x1")
        app.resize(width: 80, height: 24)
        #expect(app.focusedID == resize)
    }

    /// Each arrangement's controls are controls of their own: a resize that
    /// draws the other left the focus on a neighbour of the one it was on
    /// (the Example's Pickers page, from its radio group to its first picker).
    @Test("A resize that rearranges the controls keeps the focus on the same control, and gives it back")
    func rearrangedControlKeepsTheFocus() {
        let app = TestApp(width: 120, height: 24) { ArrangedPage() }
        for _ in 0..<4 where !(app.focusedID ?? "").hasPrefix("radio-group") { app.press(.tab) }
        let chosen = app.focusedID
        #expect(chosen?.hasPrefix("radio-group") == true)
        app.resize(width: 60, height: 24)
        #expect(app.focusedID?.hasPrefix("radio-group") == true, "\(app.focusedID ?? "nil")")
        #expect(app.focusedID != chosen, "the column's radio group is a control of its own")
        app.resize(width: 120, height: 24)
        #expect(app.focusedID == chosen)
    }

    @Test("A Tab at the small size chooses again: the focus stays where the Tab put it")
    func tabAtTheSmallSizeChoosesTheFocus() {
        let app = TestApp {
            Text("PAGE")
                .sheet(isPresented: .constant(true)) {
                    Dialog(title: "Sheet") {
                        Button("First") {}
                        Button("Second") {}
                    }
                }
        }
        for _ in 0..<6 where !(app.focusedID ?? "").hasPrefix("sheet-resize") { app.press(.tab) }
        let resize = app.focusedID
        app.resize(width: 1, height: 1)
        #expect(app.focusedID != resize, "the stop has no room at 1x1")
        app.press(.tab)
        let chosen = app.focusedID
        app.resize(width: 80, height: 24)
        #expect(app.focusedID == chosen)
    }
}
