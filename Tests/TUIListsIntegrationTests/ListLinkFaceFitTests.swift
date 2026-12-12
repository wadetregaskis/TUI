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

import Observation
import Testing

import TUILists
import TUINavigation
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

    /// In a list with a selection, a link in a row that refuses selection is
    /// a button, the row not being the list's to choose; the walk of a list
    /// sized to fit its rows measured it as its label, and cut the button.
    ///
    /// With no stack around it the link has nothing to follow and notes
    /// nothing to the walk itself, so only the refusal's own note keeps a
    /// measure memo from serving the row's size without it.
    @Test(
        "A selection-disabled link row in a list sized to fit",
        arguments: [(false, true), (true, true), (false, false), (true, false)])
    func selectionDisabledHug(fromData: Bool, stacked: Bool) {
        let names = Names()
        let app = TestApp(width: 40, height: 10) { DisabledRows(fromData: fromData, stacked: stacked, names: names) }
        #expect(line(app, "open-").contains("▐ open-link ▌"), "\(app.screen)")
        // And after the rows change, the row kept from before still says so.
        names.all.append("other")
        #expect(line(app, "open-").contains("▐ open-link ▌"), "\(app.screen)")
    }

    /// A row the list cannot select (a static row with no tag its selection
    /// can hold) draws its link as a button; the walk of a list sized to fit
    /// took every row for one it can select.
    @Test("An untagged link row of a list with a selection, sized to fit")
    func untaggedHug() {
        struct Page: View {
            @State private var selection: String?
            var body: some View {
                NavigationStack {
                    HStack(spacing: 0) {
                        List(selection: $selection) {
                            NavigationLink("free-link", value: 1)
                            Text("plain").tag("plain")
                        }
                        .fixedSize(horizontal: true, vertical: false)
                        Text("|next")
                    }
                }
            }
        }
        let app = TestApp(width: 40, height: 10) { Page() }
        let drawn = line(app, "free-")
        // Whole, whichever face it is drawn with.
        #expect(
            drawn.contains("▐ free-link ▌") || (!drawn.contains("▐") && drawn.contains("free-link")),
            "\(app.screen)")
    }
}

@Observable
private final class Names: @unchecked Sendable {
    var all = ["open-link", "plain"]
}

/// A list sized to fit its rows, with a selection, whose "open-link" row is
/// a link refusing selection, in a navigation stack or in none.
private struct DisabledRows: View {
    let fromData: Bool
    let stacked: Bool
    let names: Names
    @State private var selection: String?

    var body: some View {
        if stacked {
            NavigationStack { columns }
        } else {
            columns
        }
    }

    private var columns: some View {
        HStack(spacing: 0) {
            list.fixedSize(horizontal: true, vertical: false)
            Text("|next")
        }
    }

    @ViewBuilder private var list: some View {
        if fromData {
            List(names.all, id: \.self, selection: $selection) { row($0) }
        } else {
            List(selection: $selection) {
                row("open-link")
                row("plain").tag("plain")
            }
        }
    }

    @ViewBuilder private func row(_ name: String) -> some View {
        if name == "open-link" {
            NavigationLink(name, value: name).selectionDisabled()
        } else {
            Text(name)
        }
    }
}
