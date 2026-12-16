//  🖥️ TUI — A Terminal UI framework for Swift
//  HStackMeasuresInItsHeightTests.swift
//
//  A row asked its size for a height measured its children in the context's
//  whole height, and drew them in the height it was given. A child whose
//  width follows its height, a `ViewThatFits`, then answered one width and
//  drew another: a column dealing the row one row had it measure the wide,
//  two-row candidate and draw the narrow one. SwiftUI's row proposes its
//  children its own height; TUI's now measures them in it.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUIView

/// Two rows of 27 cells, or one of one.
@MainActor private var tallOrShort: some View {
    ViewThatFits(in: [.horizontal, .vertical]) {
        VStack(alignment: .leading, spacing: 0) {
            Text("High scores, all of them")
            Text("None yet")
        }
        .frame(width: 27, alignment: .leading)
        Text("x")
    }
}

@MainActor
@Suite("HStack measures its children in the height it is offered")
struct HStackMeasuresInItsHeightTests {

    /// The size `row` measures offered one row of a 40-by-10 context, and the
    /// size it draws in one row.
    private func measuredAndDrawn(_ row: some View) -> (measured: ViewSize, drawn: FrameBuffer) {
        let measured = measureChild(
            row, proposal: ProposedViewSize(width: nil, height: 1), context: makeBareRenderContext(width: 40, height: 10))
        let drawn = renderToBuffer(row, context: makeBareRenderContext(width: 40, height: 1))
        return (measured, drawn)
    }

    @Test("A row offered one row measures the candidate it draws")
    func rowMeasuresTheCandidateItDraws() {
        let (measured, drawn) = measuredAndDrawn(HStack { Text("a"); tallOrShort })
        #expect(drawn.width == 3, "drawn \(drawn.width)")
        #expect(measured.width == drawn.width && measured.height == 1, "measured \(measured)")
    }

    @Test("A lazy row offered one row measures the candidate it draws")
    func lazyRowMeasuresTheCandidateItDraws() {
        let (measured, drawn) = measuredAndDrawn(LazyHStack { Text("a"); tallOrShort })
        #expect(drawn.width == 3, "drawn \(drawn.width)")
        #expect(measured.width == drawn.width && measured.height == 1, "measured \(measured)")
    }
}
