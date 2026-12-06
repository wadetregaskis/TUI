//  🖥️ TUI — A Terminal UI framework for Swift
//  NaturalSizeThroughBorderTests.swift
//
//  A `.border()` is a box of its content alone, and its measure takes its two
//  rows off the budget and reads it for nothing else. It said nothing of that
//  (`ViewSize.isNaturalSize`), so a bordered row was measured afresh at every
//  budget a pass asked it at: an eager chat's bubbles, at a scroll view's
//  ladder rung and then at the content's height, every frame (CHAT-SHAPES).
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUIView

@MainActor
@Suite("A natural size passes through a border")
struct NaturalSizeThroughBorderTests {
    @Test("A bordered text, and a bordered column of texts, say their size is their own")
    func borderKeepsTheContentsAnswer() {
        let bordered = memoisedMeasure(Text(verbatim: "hi").border())
        #expect(bordered.height == 3)
        #expect(bordered.isNaturalSize)
        let column = memoisedMeasure(
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: "author").dim()
                Text(verbatim: "a message")
            }
            .padding(.horizontal, 1)
            .border())
        #expect(column.height == 4)
        #expect(column.isNaturalSize)
        #expect(memoisedMeasure(Text(verbatim: "hi").border(width: 2)).isNaturalSize)
    }

    /// A box clamped to its budget is the budget's answer, and so is one
    /// whose content's answer is not its own.
    @Test("A border the budget squeezed, or round content that is not natural, is the budget's answer")
    func borderTheBudgetShapedIsNotNatural() {
        let squeezed = memoisedMeasure(Text(verbatim: "hi").border(), height: 2)
        #expect(squeezed.height == 2)
        #expect(!squeezed.isNaturalSize)
        // A text a height proposal cut short (`Text`'s `offerBinds`): the
        // box's own clamp does not bite, its body's answer was the budget's.
        let cut = memoisedMeasure(
            Text(verbatim: "one two three four five six").frame(width: 6, height: 1).border(), height: 10)
        #expect(!cut.isNaturalSize)
        #expect(!memoisedMeasure(EmptyView().border()).isNaturalSize)
    }

    /// A box with a footer shares its budget between the body and the
    /// footer, so its answer is the budget's.
    @Test("A box with a footer makes no claim")
    func footerKeepsTheClaimOff() {
        let boxed = memoisedMeasure(
            ContainerView(title: "t") {
                Text(verbatim: "body")
            } footer: {
                Text(verbatim: "foot")
            })
        #expect(!boxed.isNaturalSize)
    }

    /// What the flag is for: a bordered row measured under one budget is
    /// served under another, as a scroll view's content is measured on its
    /// ladder and then drawn at its own height.
    @Test("A bordered text measured under a tall budget is served under a short one")
    func servedUnderAnotherBudget() throws {
        let bordered = HStack(spacing: 0) {
            Spacer()
            Text(verbatim: "hi").padding(.horizontal, 1).border()
        }
        var tall = probeMemoisedContext(width: 40)
        tall.availableHeight = 4_096
        let cache = try #require(tall.renderCache)
        let first = measureChild(bordered, proposal: ProposedViewSize(width: 40, height: nil), context: tall)
        var short = tall
        short.availableHeight = 3
        let before = cache.measureMemoTotals
        let second = measureChild(bordered, proposal: .unspecified, context: short)
        #expect(second == first)
        #expect(cache.measureMemoTotals.hits == before.hits + 1)
        #expect(cache.measureMemoTotals.misses == before.misses)
    }
}
