//  🖥️ TUI — A Terminal UI framework for Swift
//  ListLoneRowTests.swift
//
//  A list whose whole content is one row, neither a loop nor several views
//  (`List { NavigationLink(…) }`, `Section("S") { … }`), is a row of the list
//  as each row of a two-row list is: a link in it is drawn as its label and
//  followed from the row (owner ruling PL-LINKFACE (a), 2026-11-30, applied to
//  lone rows, 2026-12-01), a row of two links keeps its buttons, and its
//  context menu, its drag and its refusal of selection report to the list.
//  Drawn without the list naming it, such a row drew its link as a button
//  that a list sized to fit measured as its words, and cut (HUNT-FITWIDTH).
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

import TUIDragAndDrop
import TUILists
import TUIMenus
import TUINavigation
import TUITesting

@Observable
private final class Model: @unchecked Sendable {
    var path: [String] = []
    var selection: Int?
    var pressed = 0
}

/// How the one row is written.
enum ListLoneRowShape: CaseIterable, Sendable {
    /// The list's whole content.
    case bare
    /// A section's whole content.
    case inSection
}

/// A list of one link row (or, with `second`, of that row and one more),
/// sized to fit beside a column of text when `fitted`.
private struct LinkPage: View {
    let model: Model
    let shape: ListLoneRowShape
    var selecting = false
    var fitted = false
    var twoLinks = false

    var body: some View {
        NavigationStack(path: Binding(get: { model.path }, set: { model.path = $0 })) {
            HStack(spacing: 0) {
                if fitted {
                    list.fixedSize(horizontal: true, vertical: false)
                } else {
                    list
                }
                Text("|next")
            }
            .navigationDestination(for: String.self) { Text("screen \($0)") }
        }
    }

    @ViewBuilder private var list: some View {
        if selecting {
            List(selection: Binding(get: { model.selection }, set: { model.selection = $0 })) { content }
        } else {
            List { content }
        }
    }

    @ViewBuilder private var content: some View {
        switch shape {
        case .bare: row
        case .inSection: Section("S") { row }
        }
    }

    @ViewBuilder private var row: some View {
        if twoLinks {
            HStack {
                NavigationLink("lone-link", value: "lone")
                NavigationLink("two-link", value: "two")
            }
        } else {
            NavigationLink("lone-link", value: "lone").tag(1)
        }
    }
}

/// Each shape, with a selection and without one.
private let loneArms: [(ListLoneRowShape, Bool)] = ListLoneRowShape.allCases.flatMap { [($0, false), ($0, true)] }

@MainActor
@Suite("A list's lone row is one of its rows")
struct ListLoneRowTests {
    /// The line of the screen showing `text`.
    private func line(_ app: TestApp, _ text: String) -> String {
        app.screen.styledLines.first { $0.stripped.contains(text) }?.stripped ?? ""
    }

    @Test("A lone link row draws its label, and Return on the row follows it", arguments: loneArms)
    func linkIsTheRow(shape: ListLoneRowShape, selecting: Bool) {
        let model = Model()
        let app = TestApp(width: 40, height: 10) { LinkPage(model: model, shape: shape, selecting: selecting) }
        let drawn = line(app, "lone-link")
        #expect(drawn.contains("lone-link") && !drawn.contains("▐"), "\(app.screen)")
        app.press(.enter)
        #expect(model.path == ["lone"], "\(app.screen)")
    }

    @Test("A list sized to fit measures a lone link row as its label", arguments: loneArms)
    func fittedLinkIsItsLabel(shape: ListLoneRowShape, selecting: Bool) {
        let app = TestApp(width: 40, height: 10) {
            LinkPage(model: Model(), shape: shape, selecting: selecting, fitted: true)
        }
        let drawn = line(app, "lone-link")
        #expect(drawn.contains("lone-link") && !drawn.contains("▐"), "\(app.screen)")
        // As wide as its words and the list's chrome: the next column follows
        // the list's right edge at once.
        #expect(drawn.contains("lone-link │") || drawn.contains("lone-link│"), "\(app.screen)")
    }

    @Test("A lone row of two links keeps its buttons, and a list sized to fit holds them", arguments: loneArms)
    func twoLinksKeepButtons(shape: ListLoneRowShape, selecting: Bool) {
        let app = TestApp(width: 50, height: 10) {
            LinkPage(model: Model(), shape: shape, selecting: selecting, fitted: true, twoLinks: true)
        }
        let drawn = line(app, "lone-link")
        #expect(drawn.contains("▐ lone-link ▌") && drawn.contains("▐ two-link ▌"), "\(app.screen)")
    }

    // MARK: - What else a lone row reports, as a row of a two-row list does

    /// One row, or that row and another, in a list with a button after it.
    private struct ReportingPage<Row: View>: View {
        let model: Model
        let rows: Int
        let selecting: Bool
        @ViewBuilder let row: () -> Row

        var body: some View {
            VStack {
                if selecting {
                    List(selection: Binding(get: { model.selection }, set: { model.selection = $0 })) { content }
                } else {
                    List { content }
                }
                Button("After") { model.pressed += 1 }
            }
        }

        @ViewBuilder private var content: some View {
            if rows == 1 {
                row()
            } else {
                row()
                Text("other").tag(2)
            }
        }
    }

    @Test("A lone row's context menu opens from the list's Shift+F10, and is no Tab stop", arguments: [1, 2])
    func contextMenu(rows: Int) {
        let model = Model()
        let app = TestApp(width: 40, height: 12) {
            ReportingPage(model: model, rows: rows, selecting: false) {
                Text("only").contextMenu { Button("menu-act") {} }
            }
        }
        app.press(.f10, modifiers: .shift)
        #expect(app.screen.contains("menu-act"), "\(app.screen)")
        app.press(.escape)
        app.press(.tab)
        app.press(.enter)
        #expect(model.pressed == 1, "Tab stopped inside the list: \(app.screen)")
    }

    @Test("Copy on the list copies a lone row's drag, and the drag is no Tab stop", arguments: [1, 2])
    func drag(rows: Int) {
        let model = Model()
        let app = TestApp(width: 40, height: 12) {
            ReportingPage(model: model, rows: rows, selecting: false) { Text("only").draggable("payload-1") }
        }
        app.press(.character("c"), modifiers: .control)
        #expect(app.clipboard == "payload-1", "\(app.screen)")
        app.press(.tab)
        app.press(.enter)
        #expect(model.pressed == 1, "Tab stopped inside the list: \(app.screen)")
    }

    @Test("A lone row's refusal of selection holds", arguments: [1, 2])
    func refusesSelection(rows: Int) {
        let model = Model()
        let app = TestApp(width: 40, height: 12) {
            ReportingPage(model: model, rows: rows, selecting: true) { Text("only").tag(1).selectionDisabled() }
        }
        app.press(.space)
        #expect(model.selection == nil, "\(app.screen)")
    }
}
