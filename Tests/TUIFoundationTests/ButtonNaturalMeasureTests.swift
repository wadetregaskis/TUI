//  🖥️ TUI — A Terminal UI framework for Swift
//  ButtonNaturalMeasureTests.swift
//
//  A button whose label is a `@ViewBuilder` view was measured by drawing the
//  row its label sits in, and said nothing of the budget that drawing read, so
//  a stack drew that row to measure the button for its own size, again to
//  measure it under the height it dealt it, and once more to draw it: three
//  rows a frame, every frame the page is redrawn (H-99b,
//  `session/focus-buttons-200-live`). Now a `Text` label's row whose measure
//  is rigid and natural is measured, not drawn, and the stack's second
//  measure is served.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUIView

/// A line of four `Text`-labelled buttons, an app's own view.
private struct TextLine: View {
    let line: Int

    var body: some View {
        HStack(spacing: 1) {
            ForEach(0..<4, id: \.self) { index in Button {} label: { Text(verbatim: "B\(line * 4 + index)") } }
        }
    }
}

@MainActor
@Suite("A button measures its natural size")
struct ButtonNaturalMeasureTests {
    @Test("A button says its size is its own, titled or with a label view")
    func buttonsAreNatural() {
        #expect(memoisedMeasure(Button("Save") {}).isNaturalSize)
        #expect(memoisedMeasure(Button {} label: { Text(verbatim: "Save") }).isNaturalSize)
    }

    /// Any other label is drawn, as it always was, and one that fills its
    /// height is the budget's answer, measured again at each budget.
    @Test("A button whose label fills its height is the budget's answer")
    func fillingLabelIsNotNatural() {
        #expect(!memoisedMeasure(Button {} label: { Text(verbatim: "Save").frame(maxHeight: .infinity) }).isNaturalSize)
    }

    /// Measured under one budget and asked again under another, as a stack
    /// measures a button and then lays it out in the row it dealt it.
    @Test("A button measured under a tall budget is served under a short one")
    func servedUnderAnotherBudget() throws {
        for button in [AnyView(Button("Save") {}), AnyView(Button {} label: { Text(verbatim: "Save") })] {
            var tall = probeMemoisedContext(width: 40)
            tall.availableHeight = 10
            let cache = try #require(tall.renderCache)
            let first = measureChild(button, proposal: .unspecified, context: tall)
            var short = tall
            short.availableHeight = 1
            let before = cache.measureMemoTotals
            let second = measureChild(button, proposal: .unspecified, context: short)
            #expect(second == first)
            #expect(cache.measureMemoTotals.hits == before.hits + 1)
            #expect(cache.measureMemoTotals.misses == before.misses)
        }
    }

    /// The count the change removes: the composite bodies a frame of a page
    /// of `Text`-labelled buttons runs. The row a label sits in is an
    /// `HStack`, a composite, so its body runs each time the row is drawn or
    /// measured, and a row drawn to measure it ran more of them than one
    /// measured: 27 in a column of four, 57 in two lines of four, before;
    /// 19 and 49 then. A line's body runs again to draw it, and makes its
    /// buttons again with new actions, which no longer cost them their
    /// measure (H-99c, `ButtonActionMeasureKeyTests`): 41 now.
    @Test("A Text-labelled button's row is measured, not drawn, to size it")
    func textRowMeasuredNotDrawn() throws {
        let flat = VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "heading")
            HStack(spacing: 1) {
                ForEach(0..<4, id: \.self) { index in Button {} label: { Text(verbatim: "B\(index)") } }
            }
        }
        let lined = VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "heading")
            ForEach(0..<2, id: \.self) { line in TextLine(line: line) }
        }
        let flatBodies = try bodies(drawing: flat)
        let linedBodies = try bodies(drawing: lined)
        #expect(flatBodies == 19)
        #expect(linedBodies == 41)
    }

    /// How many composite bodies one frame of `page` runs, the memo on.
    private func bodies(drawing page: some View) throws -> Int {
        var context = probeMemoisedContext(width: 60)
        context.availableHeight = 10
        let cache = try #require(context.renderCache)
        // No body is kept by timing: under a loaded parallel suite a quick body can take past
        // `slowBody`, its type is then kept, and the count drops (49 read 44 in batch 88b's pregate).
        cache.bodyKeep.keepsEveryBody = false
        cache.bodyKeep.slowBody = .seconds(3_600)
        cache.beginRenderPass()
        _ = renderToScreen(page, context: context)
        return cache.rowWork.bodies
    }
}
