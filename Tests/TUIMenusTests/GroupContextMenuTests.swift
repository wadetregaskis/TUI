//  🖥️ TUI — A Terminal UI framework for Swift
//  GroupContextMenuTests.swift
//
//  `.contextMenu { … }` written on a `Group` or a `ForEach` is put round each
//  member, which stays a child of its own: a stack spaces them, as SwiftUI's
//  does (`Tools/SwiftUIProbes/Modified groups (GROUP-WRAPPERS)/`). It drew the
//  group as one view, its members in a column (GROUP-WRAPPERS, 2026-12-06).
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUIMenus
@testable import TUITestSupport

@MainActor
@Suite("A context menu on a group is put round each member")
struct GroupContextMenuTests {
    private func lines(_ view: some View) -> [String] {
        renderToBuffer(view, context: makeRenderContext(width: 30, height: 6)).lines.map(\.stripped)
    }

    @Test("An HStack lays the members of a group with a context menu side by side, spaced")
    func hStack() {
        let drawn = lines(HStack(spacing: 2) { Group { Text(verbatim: "A"); Text(verbatim: "B") }.contextMenu { Button("Copy") {} } })
        #expect(drawn.first?.hasPrefix("A  B") == true, "\(drawn)")
    }

    @Test("An HStack lays the rows of a ForEach with a context menu side by side, spaced")
    func loop() {
        let drawn = lines(
            HStack(spacing: 2) {
                ForEach(["A", "B", "C"], id: \.self) { Text(verbatim: $0) }.contextMenu { Button("Copy") {} }
            })
        #expect(drawn.first?.hasPrefix("A  B  C") == true, "\(drawn)")
    }

    @Test("A VStack spaces the members of a group with a context menu")
    func vStack() {
        let drawn = lines(VStack(spacing: 1) { Group { Text(verbatim: "A"); Text(verbatim: "B") }.contextMenu { Button("Copy") {} } })
            .map { $0.trimmingCharacters(in: .whitespaces) }
        #expect(Array(drawn.prefix(3)) == ["A", "", "B"] as [String], "\(drawn)")
    }

    @Test("A section with a context menu is still a section")
    func section() {
        func opened<V: View>(_: V) -> Bool { isSectionType(V.self) }
        #expect(opened(Section("S") { Text(verbatim: "row") }.contextMenu { Button("Copy") {} }))
    }
}
