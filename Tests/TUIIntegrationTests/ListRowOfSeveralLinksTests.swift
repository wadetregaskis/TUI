//  🖥️ TUI — A Terminal UI framework for Swift
//  ListRowOfSeveralLinksTests.swift
//
//  A `List` row holding two `NavigationLink`s keeps them as buttons, each a Tab
//  stop with its own click, with a selection or without one. Drawn as labels,
//  as a row of one link is (owner ruling PL-LINKFACE (a), 2026-11-30), the row
//  followed only its first: a click on the second followed the first, and no
//  key reached the second.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

import TUI
import TUITesting

@Observable
private final class Model: @unchecked Sendable {
    var path: [String] = []
    var selection: String?
}

/// Rows "a" and "b" of two links each, and row "c" of one, at a stack's root.
private struct Rows: View {
    let model: Model
    let selecting: Bool

    var body: some View {
        NavigationStack(path: Binding(get: { model.path }, set: { model.path = $0 })) {
            Group {
                if selecting {
                    List(["a", "b", "c"], id: \.self, selection: Binding(
                        get: { model.selection }, set: { model.selection = $0 })
                    ) { row($0) }
                } else {
                    List(["a", "b", "c"], id: \.self) { row($0) }
                }
            }
            .navigationDestination(for: String.self) { Text("screen \($0)") }
        }
    }

    @ViewBuilder private func row(_ name: String) -> some View {
        if name == "c" {
            NavigationLink("only-c", value: "only-c")
        } else {
            HStack {
                NavigationLink("first-\(name)", value: "first-\(name)")
                NavigationLink("second-\(name)", value: "second-\(name)")
            }
        }
    }
}

@MainActor
@Suite("A List row of several NavigationLinks")
struct ListRowOfSeveralLinksTests {
    private func app(_ model: Model, selecting: Bool) -> TestApp {
        TestApp(width: 60, height: 12) { Rows(model: model, selecting: selecting) }
    }

    /// The line of the screen showing `text`.
    private func line(_ app: TestApp, _ text: String) -> String {
        app.screen.styledLines.first { $0.stripped.contains(text) }?.stripped ?? ""
    }

    @Test("Its links are buttons from the first frame; a row of one link is its label", arguments: [false, true])
    func faces(selecting: Bool) {
        let app = app(Model(), selecting: selecting)
        #expect(line(app, "second-a").contains("▐"), "\(app.screen)")
        #expect(line(app, "second-b").contains("▐"), "\(app.screen)")
        #expect(!line(app, "only-c").contains("▐"), "\(app.screen)")
    }

    @Test("A click on each link follows its own", arguments: [false, true])
    func clicks(selecting: Bool) throws {
        for link in ["first-a", "second-a", "second-b"] {
            let model = Model()
            let app = app(model, selecting: selecting)
            try app.click(link)
            #expect(model.path == [link], "\(app.screen)")
        }
    }

    @Test("Tab reaches each link, and Return on it follows that one", arguments: [false, true])
    func tabs(selecting: Bool) {
        var reached: [String] = []
        for stops in 1...4 {
            let model = Model()
            let app = app(model, selecting: selecting)
            app.press(.tab, times: stops)
            app.press(.enter)
            reached += model.path
        }
        #expect(reached.contains("first-a"), "\(reached)")
        #expect(reached.contains("second-a"), "\(reached)")
        #expect(reached.contains("second-b"), "\(reached)")
    }

    @Test("Return on the row, with the list focused, follows its first link")
    func returnOnTheRow() {
        let model = Model()
        let app = app(model, selecting: false)
        app.press(.down)
        app.press(.enter)
        #expect(model.path == ["first-b"], "\(app.screen)")
    }

    @Test("A row of one link is still followed from the row")
    func oneLinkRow() {
        let model = Model()
        let app = app(model, selecting: false)
        app.press(.down)
        app.press(.down)
        app.press(.enter)
        #expect(model.path == ["only-c"], "\(app.screen)")
    }
}
