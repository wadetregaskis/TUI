//  🖥️ TUI — A Terminal UI framework for Swift
//  NaturalSizeThroughModifiersTests.swift
//
//  A stack measures each child once for its own size and again, under the
//  height it then deals it, as it draws; the per-pass measure memo serves the
//  second only from an answer that says no budget shaped it
//  (`ViewSize.isNaturalSize`). A padding or a background said nothing, so a
//  padded or backgrounded text was measured afresh at every budget (H-99b).
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUIView

/// `view` measured with the measure memo on (`probeMemoisedContext`), in a
/// budget of `height` rows: the render loop's shape.
@MainActor
func memoisedMeasure(_ view: some View, height: Int = 10) -> ViewSize {
    var context = probeMemoisedContext(width: 40)
    context.availableHeight = height
    return measureChild(view, proposal: .unspecified, context: context)
}

@MainActor
@Suite("A natural size passes through a padding and a background")
struct NaturalSizeThroughModifiersTests {
    @Test("A padded or backgrounded text says its size is its own")
    func modifiersKeepTheTextsAnswer() {
        #expect(memoisedMeasure(Text(verbatim: "hi")).isNaturalSize)
        #expect(memoisedMeasure(Text(verbatim: "hi").padding(.horizontal, 2)).isNaturalSize)
        #expect(memoisedMeasure(Text(verbatim: "hi").background(Color.red)).isNaturalSize)
        #expect(memoisedMeasure(Text(verbatim: "hi").padding(1).background(Color.red)).isNaturalSize)
    }

    /// Padding gives its content the last row there is, so an inset that did
    /// not come off whole — or that could not at a budget the memo would serve
    /// the answer at — is the budget's answer, not the view's.
    @Test("A padding the budget squeezed, round nothing, or negative is the budget's answer")
    func paddingTheBudgetShapedIsNotNatural() {
        let squeezed = memoisedMeasure(Text(verbatim: "hi").padding(1), height: 1)
        #expect(squeezed.height == 1)
        #expect(!squeezed.isNaturalSize)
        #expect(!memoisedMeasure(EmptyView().padding(.vertical, 1)).isNaturalSize)
        #expect(!memoisedMeasure(Text(verbatim: "hi").padding(.top, -1)).isNaturalSize)
    }

    /// What the flag is for: measured under one budget and asked again under
    /// another, as a stack measures a child and then lays it out in the rows
    /// it dealt it, the second is served.
    @Test("A padded text measured under a tall budget is served under a short one")
    func servedUnderAnotherBudget() throws {
        let padded = Text(verbatim: "hi").padding(1).background(Color.red)
        var tall = probeMemoisedContext(width: 40)
        tall.availableHeight = 10
        let cache = try #require(tall.renderCache)
        let first = measureChild(padded, proposal: .unspecified, context: tall)
        var short = tall
        short.availableHeight = 3
        let before = cache.measureMemoTotals
        let second = measureChild(padded, proposal: .unspecified, context: short)
        #expect(second == first)
        #expect(cache.measureMemoTotals.hits == before.hits + 1)
        #expect(cache.measureMemoTotals.misses == before.misses)
    }
}
