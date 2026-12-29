//  🖥️ TUI — A Terminal UI framework for Swift
//  PaddingExplicitGuideTests.swift
//
//  Created by LAYERED.work
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport

@MainActor
@Suite("PaddingModifier explicit alignment guides under tight budgets and negative insets")
struct PaddingExplicitGuideTests {

    @Test("Tight budget translates explicit guide by drawn top inset rather than full inset")
    func tightBudgetTranslatesGuideByDrawnTopInset() {
        let row = HStack(alignment: .firstTextBaseline, spacing: 1) {
            Text("L")
            Text("AB")
                .alignmentGuide(.firstTextBaseline) { _ in 0 }
                .padding(2)
        }
        let buffer = renderToBuffer(row, context: makeBareRenderContext(width: 20, height: 2))
        #expect(buffer.lines.count == 2, "\(buffer.lines)")
        #expect(buffer.lines[1].stripped.contains("L") && buffer.lines[1].stripped.contains("AB"), "\(buffer.lines)")
    }

    @Test("Negative padding evaluates relative guides against intrinsic content dimensions")
    func negativePaddingUsesIntrinsicContentDimensionsForRelativeGuide() {
        let context = makeBareRenderContext(width: 20, height: 4)
        let padded = Text("AB")
            .alignmentGuide(.leading) { dimensions in dimensions[.trailing] }
            .padding(.horizontal, -2)
        let guide = AlignmentGuideQuery.horizontal(.leading).explicitValue(
            of: padded, in: ViewDimensions(width: 0, height: 1), context: context)
        #expect(guide == 0.0, "expected trailing edge of 2-cell text at -2 overhang to lie at 0, got \(String(describing: guide))")

        let stack = VStack(alignment: .leading, spacing: 0) {
            padded
            Text("Ref")
        }
        let buffer = renderToBuffer(stack, context: context)
        #expect(buffer.lines[1].stripped == "Ref", "Ref should not be indented by fictional content width: \(buffer.lines)")
    }
}
