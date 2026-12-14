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

import Foundation
import Observation
import Testing

import TUILists
import TUINavigation
import TUITesting

@Observable
private final class Model: @unchecked Sendable {
    var path: [String] = []
    var selection: String?
    var names = ["a", "b", "c"]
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

/// A list of rows "a" and "b" of two links each, and row "c" of one, sized to
/// fit its rows beside a column of text: from data (`ForEach` rows) or as
/// static rows.
private struct HuggingRows: View {
    let selecting: Bool
    let fromData: Bool
    var model = Model()
    @State private var selection: String?

    var body: some View {
        NavigationStack {
            HStack(spacing: 0) {
                list.fixedSize(horizontal: true, vertical: false)
                Text("|next")
            }
            .navigationDestination(for: String.self) { Text("screen \($0)") }
        }
    }

    @ViewBuilder private var list: some View {
        if fromData {
            if selecting {
                List(model.names, id: \.self, selection: $selection) { row($0) }
            } else {
                List(model.names, id: \.self) { row($0) }
            }
        } else if selecting {
            List(selection: $selection) {
                row("a").tag("a")
                row("b").tag("b")
                row("c").tag("c")
            }
        } else {
            List {
                row("a")
                row("b")
                row("c")
            }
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
            #expect(model.path == [link] as [String], "\(app.screen)")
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

    /// HUNT-FITWIDTH: the list's width walk measured a row of several links
    /// as labels, where the row draws buttons, so a list sized to fit its rows
    /// cut the second button off.
    @Test(
        "A list sized to fit its rows holds a row of several links whole",
        arguments: [(false, false), (false, true), (true, false), (true, true)])
    func hugHoldsButtons(selecting: Bool, fromData: Bool) {
        let app = TestApp(width: 60, height: 12) { HuggingRows(selecting: selecting, fromData: fromData) }
        for name in ["a", "b"] {
            // Both buttons on one line, whole: neither wrapped, nor cut short
            // of the second's closing edge.
            let drawn = line(app, "second-\(name)")
            let second = drawn.range(of: "second-\(name)")
            #expect(drawn.contains("▐ first-\(name) ▌"), "\(app.screen)")
            #expect(second.map { drawn[$0.upperBound...].contains("▌") } == true, "\(app.screen)")
        }
    }

    /// The rows' sizes are kept by no memo while their links note
    /// themselves: kept, a row served when the rows changed noted nothing, and
    /// was measured as labels again.
    @Test("It still holds them whole when its rows change", arguments: [false, true])
    func hugHoldsButtonsOverAChange(selecting: Bool) {
        let model = Model()
        let app = TestApp(width: 60, height: 12) {
            HuggingRows(selecting: selecting, fromData: true, model: model)
        }
        #expect(line(app, "second-a").contains("▐ second-a ▌"), "\(app.screen)")
        model.names.append("d")
        #expect(line(app, "second-d").contains("▐ second-d ▌"), "\(app.screen)")
        #expect(line(app, "second-a").contains("▐ second-a ▌"), "\(app.screen)")
    }

    @Test("A row of one link is still followed from the row")
    func oneLinkRow() {
        let model = Model()
        let app = app(model, selecting: false)
        app.press(.down)
        app.press(.down)
        app.press(.enter)
        #expect(model.path == ["only-c"] as [String], "\(app.screen)")
    }
}
