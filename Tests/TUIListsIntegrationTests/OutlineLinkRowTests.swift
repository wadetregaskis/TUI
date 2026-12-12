//  🖥️ TUI — A Terminal UI framework for Swift
//  OutlineLinkRowTests.swift
//
//  An outline's leaf row is one of its list's rows: a `NavigationLink` in it is
//  drawn as its label and followed from the row by Return, Space or a click,
//  as PL-LINKFACE (a) has any other list row's; a row of two links keeps its
//  buttons. A branch row keeps its link as a button, its own Tab stop and
//  click, and its Return still opens and closes it (owner ruling
//  OUTLINE-LINKFACE (a), 2026-12-01). With a selection and without one; a list
//  sized to fit holds what it draws.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

import TUILists
import TUIMenus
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

/// How the outline is written in its list.
enum OutlineLinkRowShape: CaseIterable, Sendable {
    /// `List(_:children:)`.
    case children
    /// `List { OutlineGroup(_:children:) }`.
    case outlineGroup
    /// `List { Section("S") { OutlineGroup(_:children:) } }`.
    case inSection
}

/// A list of the tree "branch" (holding "inner") and the leaf "solo", each
/// row a link to its node's id, beside a column of text; `fitted` sizes the
/// list to its rows, and `twoLinks` gives each row a second link.
private struct Page: View {
    let model: Model
    let shape: OutlineLinkRowShape
    let selecting: Bool
    var fitted = false
    var twoLinks = false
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
        switch (shape, selecting) {
        case (.children, false): List(tree, children: \.children) { row($0) }
        case (.children, true): List(tree, children: \.children, selection: selection) { row($0) }
        case (.outlineGroup, false): List { outline }
        case (.outlineGroup, true): List(selection: selection) { outline }
        case (.inSection, false): List { Section("S") { outline } }
        case (.inSection, true): List(selection: selection) { Section("S") { outline } }
        }
    }

    private var outline: some View {
        OutlineGroup(tree, children: \.children) { row($0) }
    }

    @ViewBuilder private func row(_ node: Node) -> some View {
        if twoLinks {
            HStack {
                NavigationLink("link-\(node.id)", value: node.id)
                NavigationLink("two-\(node.id)", value: "two-\(node.id)")
            }
        } else {
            NavigationLink("link-\(node.id)", value: node.id)
        }
    }
}

/// Each shape, with a selection and without one.
private let arms: [(OutlineLinkRowShape, Bool)] = OutlineLinkRowShape.allCases.flatMap { [($0, false), ($0, true)] }

@MainActor
@Suite("An outline's link rows")
struct OutlineLinkRowTests {
    private func app(_ model: Model, _ shape: OutlineLinkRowShape, _ selecting: Bool) -> TestApp {
        TestApp(width: 50, height: 12) { Page(model: model, shape: shape, selecting: selecting) }
    }

    /// The line of the screen showing `text`.
    private func line(_ app: TestApp, _ text: String) -> String {
        app.screen.styledLines.first { $0.stripped.contains(text) }?.stripped ?? ""
    }

    @Test("A leaf's link is drawn as its label, a branch's as its button", arguments: arms)
    func faces(shape: OutlineLinkRowShape, selecting: Bool) {
        let app = app(Model(), shape, selecting)
        let leaf = line(app, "link-solo")
        #expect(leaf.contains("link-solo") && !leaf.contains("▐"), "\(app.screen)")
        #expect(line(app, "link-branch").contains("▐ link-branch ▌"), "\(app.screen)")
    }

    @Test("Return, Space or a click on a leaf follows its link", arguments: arms)
    func leafIsFollowed(shape: OutlineLinkRowShape, selecting: Bool) throws {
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
    func branchReturnDiscloses(shape: OutlineLinkRowShape, selecting: Bool) {
        let model = Model()
        let app = app(model, shape, selecting)
        app.press(.enter)
        #expect(app.screen.contains("link-inner"), "\(app.screen)")
        #expect(model.path.isEmpty, "\(app.screen)")
        app.press(.enter)
        #expect(!app.screen.contains("link-inner"), "\(app.screen)")
        #expect(model.path.isEmpty, "\(app.screen)")
    }

    @Test("A leaf under an opened branch is followed from its row", arguments: arms)
    func innerLeafIsFollowed(shape: OutlineLinkRowShape, selecting: Bool) {
        let model = Model()
        let app = app(model, shape, selecting)
        app.press(.enter)
        let inner = line(app, "link-inner")
        #expect(inner.contains("link-inner") && !inner.contains("▐"), "\(app.screen)")
        app.press(.down)
        app.press(.enter)
        #expect(model.path == ["inner"], "\(app.screen)")
    }

    @Test("A branch's link is its own Tab stop and click", arguments: arms)
    func branchLinkIsAButton(shape: OutlineLinkRowShape, selecting: Bool) throws {
        let clicked = Model()
        let app = app(clicked, shape, selecting)
        try app.click("link-branch")
        #expect(clicked.path == ["branch"], "\(app.screen)")
        // Space on the branch's row selects it, or nothing, and follows no link.
        let spaced = Model()
        let spacedApp = self.app(spaced, shape, selecting)
        spacedApp.press(.space)
        #expect(spaced.path.isEmpty, "\(spacedApp.screen)")
        // The one Tab stop in the list's rows, after the list itself.
        let tabbed = Model()
        let tabbedApp = self.app(tabbed, shape, selecting)
        tabbedApp.press(.tab)
        tabbedApp.press(.enter)
        #expect(tabbed.path == ["branch"], "\(tabbedApp.screen)")
    }

    @Test("A list sized to fit holds each row as it is drawn", arguments: arms)
    func fitted(shape: OutlineLinkRowShape, selecting: Bool) {
        let app = TestApp(width: 50, height: 12) {
            Page(model: Model(), shape: shape, selecting: selecting, fitted: true)
        }
        // Whole, each in the face it is drawn with: neither cut short (`link…`).
        let leaf = line(app, "link-solo")
        #expect(leaf.contains("link-solo") && !leaf.contains("▐") && !leaf.contains("…"), "\(app.screen)")
        let branch = line(app, "link-branch")
        #expect(branch.contains("▐ link-branch ▌") && !branch.contains("…"), "\(app.screen)")
    }

    @Test("A leaf of two links keeps its buttons, held whole by a list sized to fit", arguments: arms)
    func twoLinks(shape: OutlineLinkRowShape, selecting: Bool) throws {
        let app = TestApp(width: 60, height: 12) {
            Page(model: Model(), shape: shape, selecting: selecting, fitted: true, twoLinks: true)
        }
        let leaf = line(app, "link-solo")
        #expect(leaf.contains("▐ link-solo ▌") && leaf.contains("▐ two-solo ▌"), "\(app.screen)")
        let model = Model()
        let clickable = TestApp(width: 60, height: 12) {
            Page(model: model, shape: shape, selecting: selecting, twoLinks: true)
        }
        try clickable.click("two-solo")
        #expect(model.path == ["two-solo"], "\(clickable.screen)")
    }

    // MARK: - What else an outline's row reports, as any list row does

    /// An outline in a list, with a button after it, whose leaf "solo" is
    /// `leaf`'s row.
    private struct ReportingPage<Leaf: View>: View {
        let model: Model
        let selecting: Bool
        @ViewBuilder let leaf: () -> Leaf
        let tree = [Node(id: "branch", children: [Node(id: "inner")]), Node(id: "solo")]

        var body: some View {
            VStack {
                if selecting {
                    List(tree, children: \.children, selection: Binding(
                        get: { model.selection }, set: { model.selection = $0 })
                    ) { row($0) }
                } else {
                    List(tree, children: \.children) { row($0) }
                }
                Button("After") { model.path.append("after") }
            }
        }

        @ViewBuilder private func row(_ node: Node) -> some View {
            if node.id == "solo" { leaf() } else { Text(node.id) }
        }
    }

    @Test("A leaf's context menu opens from the list's Shift+F10, and is no Tab stop")
    func contextMenu() {
        let model = Model()
        let app = TestApp(width: 40, height: 12) {
            ReportingPage(model: model, selecting: false) { Text("solo").contextMenu { Button("menu-act") {} } }
        }
        app.press(.down)
        app.press(.f10, modifiers: .shift)
        #expect(app.screen.contains("menu-act"), "\(app.screen)")
        app.press(.escape)
        app.press(.tab)
        app.press(.enter)
        #expect(model.path == ["after"], "Tab stopped inside the list: \(app.screen)")
    }

    @Test("A leaf's refusal of selection holds")
    func refusesSelection() throws {
        let model = Model()
        let app = TestApp(width: 40, height: 12) {
            ReportingPage(model: model, selecting: true) { Text("solo").selectionDisabled() }
        }
        // A click on the row selects it, but for the refusal.
        try app.click("solo")
        #expect(model.selection == nil, "\(app.screen)")
    }
}
