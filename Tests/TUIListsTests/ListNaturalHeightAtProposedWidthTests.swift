//  🖥️ TUI — A Terminal UI framework for Swift
//  ListNaturalHeightAtProposedWidthTests.swift
//
//  A list sized to its rows, measured at a width proposed in a wider context,
//  as a row measures a child: its rows' lines are counted at the width
//  proposed, which is the width it is drawn at.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUILists
@testable import TUITestSupport

@MainActor
@Suite("A list's natural height is counted at the width proposed")
struct ListNaturalHeightAtProposedWidthTests {
    /// Bodies of 80 cells: one line in 100 columns, two in 69.
    private static let notes = (0..<6).map { String(repeating: "note\($0) ", count: 13) + "end" }

    private static var list: some View {
        List(notes, id: \.self) { Text($0) }
    }

    /// A context a scroll view's content is measured in: no height to stop it.
    private func scrollContent(width: Int) -> RenderContext {
        makeRenderContext(width: width, height: NaturalExtent.startingBudget(forVisible: 0))
    }

    @Test("Proposed 69 cells in a 100-cell context, it is as tall as in a 69-cell one")
    func proposedWidthIsTheRowsWidth() {
        let proposal = ProposedViewSize(width: 69, height: nil)
        let narrow = measureChild(Self.list, proposal: proposal, context: scrollContent(width: 69)).height
        let wide = measureChild(Self.list, proposal: .unspecified, context: scrollContent(width: 100)).height
        #expect(narrow > wide, "the rows wrap at 69 and not at 100")
        #expect(measureChild(Self.list, proposal: proposal, context: scrollContent(width: 100)).height == narrow)
    }
}
