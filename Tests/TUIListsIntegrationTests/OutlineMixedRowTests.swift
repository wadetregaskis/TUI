//  🖥️ TUI — A Terminal UI framework for Swift
//  OutlineMixedRowTests.swift
//
//  An `OutlineGroup` among a list's other rows (`List { OutlineGroup(…);
//  Text("x") }`, in a section beside a row, beside a `ForEach`, under a
//  modifier) is an outline of that list, as one that is the list's whole
//  content is (OutlineLinkRowTests): a leaf's `NavigationLink` is drawn as its
//  label and followed from the row; a branch keeps its link as a button, its
//  own Tab stop and click; Return, Right and Left open and close a branch from
//  the list's cursor, and Left walks out of it; the triangle is no Tab stop of
//  its own (owner ruling OUTLINE-LINKFACE (a), 2026-12-01; OUTLINE-MIXED).
//  With a selection and without one; a list sized to fit holds what it draws.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

import TUILists
import TUINavigation
import TUITesting

private struct Node: Identifiable, Hashable {
    let id: String
    var children: [Self]?
}

@Observable
private final class Model: @unchecked Sendable {
    var path: [String] = []
    var selection: String?
}

/// Where the outline stands among the list's other rows.
enum OutlineMixedShape: CaseIterable, Sendable {
    /// `List { OutlineGroup(…); Text("x") }`.
    case amongRows
    /// `List { Section("S") { OutlineGroup(…); Text("x") } }`.
    case inSectionAmongRows
    /// `List { OutlineGroup(…); ForEach(["x"]) { Text($0) } }`.
    case besideForEach
    /// `List { OutlineGroup(…).foregroundStyle(.primary) }`: one view, taken
    /// apart through its modifier.
    case modified
}

/// A list of the tree "branch" (holding "inner") and the leaf "solo", each
/// row a link to its node's id, then (but for `.modified`) a row "x", tagged
/// so that a list's cursor lands on it under a selection, beside a column of
/// text; `fitted` sizes the list to its rows.
private struct Page: View {
    let model: Model
    let shape: OutlineMixedShape
    let selecting: Bool
    var fitted = false
    let tree = [Node(id: "branch", children: [Node(id: "inner")]), Node(id: "solo")]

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

    private var selection: Binding<String?> { Binding(get: { model.selection }, set: { model.selection = $0 }) }

    @ViewBuilder private var list: some View {
        if selecting {
            List(selection: selection) { rows }
        } else {
            List { rows }
        }
    }

    @ViewBuilder private var rows: some View {
        switch shape {
        case .amongRows:
            outline
            Text("x").tag("x")
        case .inSectionAmongRows:
            Section("S") {
                outline
                Text("x").tag("x")
            }
        case .besideForEach:
            outline
            ForEach(["x"], id: \.self) { Text($0) }
        case .modified:
            outline.foregroundStyle(.primary)
        }
    }

    private var outline: some View {
        OutlineGroup(tree, children: \.children) { NavigationLink("link-\($0.id)", value: $0.id) }
    }
}

/// Each shape, with a selection and without one.
private let arms: [(OutlineMixedShape, Bool)] = OutlineMixedShape.allCases.flatMap { [($0, false), ($0, true)] }

@MainActor
@Suite("An outline among a list's other rows")
struct OutlineMixedRowTests {
    private func app(_ model: Model, _ shape: OutlineMixedShape, _ selecting: Bool) -> TestApp {
        TestApp(width: 50, height: 12) { Page(model: model, shape: shape, selecting: selecting) }
    }

    /// The line of the screen showing `text`.
    private func line(_ app: TestApp, _ text: String) -> String {
        app.screen.styledLines.first { $0.stripped.contains(text) }?.stripped ?? ""
    }

    @Test("A leaf's link is drawn as its label, a branch's as its button", arguments: arms)
    func faces(shape: OutlineMixedShape, selecting: Bool) {
        let app = app(Model(), shape, selecting)
        let leaf = line(app, "link-solo")
        #expect(leaf.contains("link-solo") && !leaf.contains("▐"), "\(app.screen)")
        #expect(line(app, "link-branch").contains("▐ link-branch ▌"), "\(app.screen)")
    }

    @Test("Return, Space or a click on a leaf follows its link", arguments: arms)
    func leafIsFollowed(shape: OutlineMixedShape, selecting: Bool) throws {
        for gesture in ["return", "space", "click"] {
            let model = Model()
            let app = app(model, shape, selecting)
            switch gesture {
            case "return":
                app.press(.down)
                app.press(.enter)
            case "space":
                app.press(.down)
                app.press(.space)
            default:
                try app.click("link-solo")
            }
            #expect(model.path == ["solo"], "\(gesture): \(app.screen)")
        }
    }

    @Test("Return on a branch opens and closes it, and follows nothing", arguments: arms)
    func branchReturnDiscloses(shape: OutlineMixedShape, selecting: Bool) {
        let model = Model()
        let app = app(model, shape, selecting)
        app.press(.enter)
        #expect(app.screen.contains("link-inner"), "\(app.screen)")
        #expect(model.path.isEmpty, "\(app.screen)")
        app.press(.enter)
        #expect(!app.screen.contains("link-inner"), "\(app.screen)")
        #expect(model.path.isEmpty, "\(app.screen)")
    }

    @Test("Right opens a branch, Left walks out of it and closes it", arguments: arms)
    func rightAndLeftDisclose(shape: OutlineMixedShape, selecting: Bool) {
        let model = Model()
        let app = app(model, shape, selecting)
        app.press(.right)
        #expect(app.screen.contains("link-inner"), "\(app.screen)")
        // Down to the inner leaf, Left back out to its branch, Left closes it.
        app.press(.down)
        app.press(.left)
        app.press(.left)
        #expect(!app.screen.contains("link-inner"), "\(app.screen)")
        #expect(model.path.isEmpty, "\(app.screen)")
        // The cursor is on the branch again: Return opens it.
        app.press(.enter)
        #expect(app.screen.contains("link-inner"), "\(app.screen)")
    }

    @Test("A leaf under an opened branch is followed from its row", arguments: arms)
    func innerLeafIsFollowed(shape: OutlineMixedShape, selecting: Bool) {
        let model = Model()
        let app = app(model, shape, selecting)
        app.press(.enter)
        let inner = line(app, "link-inner")
        #expect(inner.contains("link-inner") && !inner.contains("▐"), "\(app.screen)")
        app.press(.down)
        app.press(.enter)
        #expect(model.path == ["inner"], "\(app.screen)")
    }

    @Test("A branch's link is its own Tab stop and click; its triangle is none", arguments: arms)
    func branchLinkIsAButton(shape: OutlineMixedShape, selecting: Bool) throws {
        let clicked = Model()
        let app = app(clicked, shape, selecting)
        try app.click("link-branch")
        #expect(clicked.path == ["branch"], "\(app.screen)")
        // Space on the branch's row selects it, or nothing, and follows no link.
        let spaced = Model()
        let spacedApp = self.app(spaced, shape, selecting)
        spacedApp.press(.space)
        #expect(spaced.path.isEmpty, "\(spacedApp.screen)")
        // The one Tab stop in the list's rows, after the list itself: not the
        // triangle, whose Return would open the branch and follow nothing.
        let tabbed = Model()
        let tabbedApp = self.app(tabbed, shape, selecting)
        tabbedApp.press(.tab)
        tabbedApp.press(.enter)
        #expect(tabbed.path == ["branch"], "\(tabbedApp.screen)")
    }

    @Test("Return on the row after the outline opens no branch", arguments: arms.filter { $0.0 != .modified })
    func otherRowOpensNothing(shape: OutlineMixedShape, selecting: Bool) {
        let model = Model()
        let app = app(model, shape, selecting)
        app.press(.down)
        app.press(.down)
        app.press(.enter)
        app.press(.right)
        #expect(!app.screen.contains("link-inner"), "\(app.screen)")
        #expect(model.path.isEmpty, "\(app.screen)")
    }

    @Test("A list sized to fit holds each row as it is drawn", arguments: arms)
    func fitted(shape: OutlineMixedShape, selecting: Bool) {
        let app = TestApp(width: 50, height: 12) {
            Page(model: Model(), shape: shape, selecting: selecting, fitted: true)
        }
        // Whole, each in the face it is drawn with: neither cut short (`link…`).
        let leaf = line(app, "link-solo")
        #expect(leaf.contains("link-solo") && !leaf.contains("▐") && !leaf.contains("…"), "\(app.screen)")
        let branch = line(app, "link-branch")
        #expect(branch.contains("▐ link-branch ▌") && !branch.contains("…"), "\(app.screen)")
    }

    @Test("A click on a leaf's row selects it by its node's id")
    func selectsByNodeID() throws {
        let model = Model()
        let app = TestApp(width: 50, height: 12) {
            SelectingPage(model: model)
        }
        try app.click("solo")
        #expect(model.selection == "solo", "\(app.screen)")
    }

    /// An outline of plain rows beside a row, under a selection of the nodes'
    /// ids.
    private struct SelectingPage: View {
        let model: Model
        let tree = [Node(id: "branch", children: [Node(id: "inner")]), Node(id: "solo")]

        var body: some View {
            List(selection: Binding(get: { model.selection }, set: { model.selection = $0 })) {
                OutlineGroup(tree, children: \.children) { Text($0.id) }
                Text("x")
            }
        }
    }
}
