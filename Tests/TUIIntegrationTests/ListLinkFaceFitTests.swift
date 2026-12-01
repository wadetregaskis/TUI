//  🖥️ TUI — A Terminal UI framework for Swift
//  ListLinkFaceFitTests.swift
//
//  A `NavigationLink` a list draws as a button is measured as one, and one it
//  draws as its label is measured as that: where the two disagree, the row (or
//  the list sized to fit it) is laid out for one face and draws the other, and
//  the button is cut (HUNT-FITWIDTH, 2026-12-01).
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUI
import TUITesting

private struct Node: Identifiable, Hashable {
    let id: String
    var children: [Self]?
}

@MainActor
@Suite("A list's links are measured with the face they are drawn with")
struct ListLinkFaceFitTests {
    /// The line of the screen showing `text`.
    private func line(_ app: TestApp, _ text: String) -> String {
        app.screen.styledLines.first { $0.stripped.contains(text) }?.stripped ?? ""
    }

    @Test("A link in a section's header", arguments: [false, true])
    func header(selecting: Bool) {
        struct Page: View {
            let selecting: Bool
            @State private var selection: Int?
            var body: some View {
                NavigationStack {
                    if selecting {
                        List(selection: $selection) { section }
                    } else {
                        List { section }
                    }
                }
            }
            private var section: some View {
                Section {
                    Text("row").tag(1)
                } header: {
                    HStack(spacing: 0) {
                        Text("Head ")
                        NavigationLink("more-link", value: 2)
                        Text("|end")
                    }
                }
            }
        }
        let app = TestApp(width: 40, height: 10) { Page(selecting: selecting) }
        let drawn = line(app, "Head")
        #expect(drawn.contains("more-link"), "\(app.screen)")
        #expect(drawn.contains("|end"), "\(app.screen)")
    }

    @Test("A link in an outline's row", arguments: [false, true])
    func outline(selecting: Bool) {
        struct Page: View {
            let selecting: Bool
            @State private var selection: String?
            let tree = [Node(id: "root", children: [Node(id: "leaf")])]
            var body: some View {
                NavigationStack {
                    if selecting {
                        List(tree, children: \.children, selection: $selection) { row($0) }
                    } else {
                        List(tree, children: \.children) { row($0) }
                    }
                }
            }
            private func row(_ node: Node) -> some View {
                HStack {
                    NavigationLink("link-\(node.id)", value: node.id)
                    Text("|end")
                }
            }
        }
        let app = TestApp(width: 40, height: 10) { Page(selecting: selecting) }
        #expect(line(app, "link-root").contains("|end"), "\(app.screen)")
    }
}
