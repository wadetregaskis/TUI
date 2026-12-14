//  🖥️ TUI — A Terminal UI framework for Swift
//  GroupWrapperTests.swift
//
//  A modifier written on a `Group`, a `ForEach` or a `Section` reaches each
//  member, and the container round it still has each member as a child of its
//  own: a stack spaces them, a `List` makes a row of each. SwiftUI does that
//  for nearly every modifier (`Tools/SwiftUIProbes/Modified groups
//  (GROUP-WRAPPERS)/`); here some seventy-five modifiers — `.overlay`,
//  `.contextMenu`, `.onHover`, `.focusable`, `.listRowBackground`,
//  `.swipeActions` and the like — drew the group as one view, its members
//  stacked in a column (GROUP-WRAPPERS, 2026-12-06).
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUILists
@testable import TUITestSupport

@MainActor
@Suite("A modifier on a group reaches each member, which stays a child of its own")
struct GroupWrapperTests {

    /// The modifiers of `TUILists` for a list's rows.
    nonisolated static let listRowCases: [GroupWrapperCase] = [
        GroupWrapperCase("listRowBackground") { $0.listRowBackground(Color.red) },
        GroupWrapperCase("listRowInsets") { $0.listRowInsets(EdgeInsets()) },
        GroupWrapperCase("listRowSeparator") { $0.listRowSeparator(.hidden) },
        GroupWrapperCase("listRowSeparatorTint") { $0.listRowSeparatorTint(.red) },
        GroupWrapperCase("selectionDisabled") { $0.selectionDisabled(false) },
        GroupWrapperCase("deleteDisabled") { $0.deleteDisabled(true) },
        GroupWrapperCase("swipeActions") { $0.swipeActions { Button("Delete") {} } },
        GroupWrapperCase("contextMenu(forSelectionType:)") {
            $0.contextMenu(forSelectionType: String.self) { _ in Button("Copy") {} }
        },
    ]

    nonisolated static let allCases = GroupWrapperCase.all + listRowCases

    private func firstLine(_ view: some View, width: Int = 30) -> String {
        renderToBuffer(view, context: makeRenderContext(width: width, height: 6)).lines.first?.stripped ?? ""
    }

    // MARK: - Stacks

    /// Two members side by side, the stack's spacing between them: drawn
    /// whole, the group was one child, its members in a column.
    @Test("An HStack lays a modified group's members side by side, spaced", arguments: allCases)
    func hStackSpacesMembers(_ wrapper: GroupWrapperCase) {
        func opened<V: View>(_ view: V) -> String { firstLine(HStack(spacing: 2) { view }) }
        let drawn = opened(wrapper.apply(Group { Text(verbatim: "A"); Text(verbatim: "B") }))
        #expect(drawn.hasPrefix("A  B"), "\(wrapper): \(drawn)")
    }

    @Test("An HStack lays a modified ForEach's rows side by side, spaced", arguments: allCases)
    func hStackSpacesLoopRows(_ wrapper: GroupWrapperCase) {
        func opened<V: View>(_ view: V) -> String { firstLine(HStack(spacing: 2) { view }) }
        let drawn = opened(wrapper.apply(ForEach(["A", "B", "C"], id: \.self) { Text(verbatim: $0) }))
        #expect(drawn.hasPrefix("A  B  C"), "\(wrapper): \(drawn)")
    }

    /// A blank line between the members: the stack's spacing, which a
    /// group drawn whole as one child had no place for.
    @Test("A VStack spaces a modified group's members", arguments: allCases)
    func vStackSpacesMembers(_ wrapper: GroupWrapperCase) {
        func opened<V: View>(_ view: V) -> [String] {
            renderToBuffer(VStack(spacing: 1) { view }, context: makeRenderContext(width: 20, height: 6))
                .lines.map(\.stripped).map { $0.trimmingCharacters(in: .whitespaces) }
        }
        let drawn = opened(wrapper.apply(Group { Text(verbatim: "A"); Text(verbatim: "B") }))
        #expect(Array(drawn.prefix(3)) == ["A", "", "B"] as [String], "\(wrapper): \(drawn)")
    }

    // MARK: - A List

    /// The second member is a row of its own: the selection that names it is
    /// drawn on it. Drawn whole, the two were one untagged row.
    @Test("A list makes a row of each member, keeping its tag", arguments: allCases)
    func listRowPerMember(_ wrapper: GroupWrapperCase) throws {
        func opened<V: View>(_ view: V) -> FrameBuffer {
            renderToBuffer(
                List(selection: .constant(Optional("b"))) { view }.frame(width: 30, height: 6),
                context: makeRenderContext(width: 30, height: 6))
        }
        let buffer = opened(wrapper.apply(Group { Text(verbatim: "alpha").tag("a"); Text(verbatim: "beta").tag("b") }))
        let row = try #require(buffer.lines.first { $0.stripped.contains("beta") })
        #expect(row.stripped.contains("●"), "\(wrapper): the selected row carries its mark: \(row.stripped)")
        let other = try #require(buffer.lines.first { $0.stripped.contains("alpha") })
        #expect(!other.stripped.contains("●"), "\(wrapper): \(other.stripped)")
    }

    @Test("A list makes a row of each of a modified ForEach's rows", arguments: allCases)
    func listRowPerLoopRow(_ wrapper: GroupWrapperCase) throws {
        func opened<V: View>(_ view: V) -> FrameBuffer {
            renderToBuffer(
                List(selection: .constant(Optional("beta"))) { view }.frame(width: 30, height: 6),
                context: makeRenderContext(width: 30, height: 6))
        }
        let buffer = opened(wrapper.apply(ForEach(["alpha", "beta"], id: \.self) { Text(verbatim: $0) }))
        let row = try #require(buffer.lines.first { $0.stripped.contains("beta") })
        #expect(row.stripped.contains("●"), "\(wrapper): the selected row carries its mark: \(row.stripped)")
    }

    // MARK: - A Section

    /// A section under the modifier is still a section — to a list, its
    /// header a row of its own — as SECTION-WRAPPERS made it for every
    /// wrapper that hands members on.
    @Test("A modified section is still a section", arguments: allCases)
    func sectionStaysSection(_ wrapper: GroupWrapperCase) {
        func opened<V: View>(_ view: V) -> [String] {
            #expect(isSectionType(V.self), "\(wrapper): \(V.self)")
            return renderToBuffer(List { view }.frame(width: 30, height: 6), context: makeRenderContext(width: 30, height: 6))
                .lines.map(\.stripped)
        }
        let drawn = opened(wrapper.apply(Section("Inbox") { Text(verbatim: "Unread") }))
        #expect(drawn.contains { $0.contains("Inbox") && !$0.contains("Unread") }, "\(wrapper): \(drawn)")
    }

    // MARK: - What a member's copy does

    /// SwiftUI reduces a preference written on a group from each member's
    /// value: two members, a sum of two (`groups.out`).
    @Test("A preference written on a group is each member's, reduced")
    func preferencePerMember() {
        var seen: [Int] = []
        let view = VStack {
            Group { Text(verbatim: "A"); Text(verbatim: "B") }.preference(key: GroupWrapperSum.self, value: 1)
        }
        .onPreferenceChange(GroupWrapperSum.self) { seen.append($0) }
        let context = makeRenderContext(width: 20, height: 4)
        _ = renderToBuffer(view, context: context)
        #expect(seen.last == 2, "\(seen)")
    }
}
