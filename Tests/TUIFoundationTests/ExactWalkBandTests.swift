//  🖥️ TUI — A Terminal UI framework for Swift
//  ExactWalkBandTests.swift
//
//  Verifies that an unpulled exact-walk LazyVStack (<= 256 varied-height rows)
//  answers its ScrollView with a contiguous band (sliceOriginY / sliceTotalHeight)
//  rather than a full-height canvas of blank placeholders, and renders identically
//  under ScrollView + padding.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUIView

@MainActor
@Suite("Exact-walk LazyVStack banding")
struct ExactWalkBandTests {
    private struct VariedBlock: View {
        let index: Int
        let lineCount: Int

        var body: some View {
            Text((0..<lineCount).map { "block-\(index)-line-\($0)" }.joined(separator: "\n"))
        }
    }

    @Test("Unpulled exact walk emits a banded buffer instead of a full-height canvas")
    func unpulledExactWalkEmitsBand() {
        let rowCount = 200
        let heights = (0..<rowCount).map { 3 + ($0 * 7) % 18 }  // 3...20 lines each (~2,300 lines total)
        let expectedTotal = heights.reduce(0, +)

        let stack = LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(0..<rowCount, id: \.self) { index in
                VariedBlock(index: index, lineCount: heights[index])
            }
        }

        let reply = ScrollContentReply()
        var context = makeBareRenderContext(width: 60, height: expectedTotal)
        context.scrollContentOriginDepth = 1
        context.environment.scrollContentWindow = ScrollContentWindow(
            offset: 1_000, viewportHeight: 30, reply: reply)

        let buffer = renderToBuffer(stack, context: context)
        #expect(reply.sliceTotalHeight == expectedTotal)
        #expect(!reply.sliceTotalIsEstimate)
        #expect(reply.sliceOriginY != nil)
        #expect(reply.drawnLines == nil)
        // Band covers viewport + overscan + spanning blocks, far smaller than the ~2,300-line total.
        #expect(buffer.height < 200)
        #expect(buffer.height > 0)
        if let origin = reply.sliceOriginY {
            #expect(origin <= 1_000)
            #expect(origin + buffer.height >= 1_030)
        }
    }

    @Test("Padded 200-row varied LazyVStack relays band so PaddingModifier only pads drawn lines")
    func paddedExactWalkRelaysBand() {
        let rowCount = 200
        let heights = (0..<rowCount).map { 3 + ($0 * 5) % 12 }
        let expectedTotal = heights.reduce(0, +)

        let view = LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(0..<rowCount, id: \.self) { index in
                VariedBlock(index: index, lineCount: heights[index])
            }
        }
        .padding(.horizontal, 1)

        let reply = ScrollContentReply()
        var context = makeBareRenderContext(width: 50, height: expectedTotal)
        context.scrollContentOriginDepth = 1
        context.environment.scrollContentWindow = ScrollContentWindow(
            offset: 500, viewportHeight: 20, reply: reply)

        let buffer = renderToBuffer(view, context: context)
        #expect(reply.sliceTotalHeight == expectedTotal)
        #expect(reply.sliceOriginY != nil)
        #expect(buffer.height < 120)
        let plain = buffer.lines.map(\.stripped).joined(separator: "\n")
        #expect(plain.contains(" block-"))
        #expect(!plain.contains("block-0-line-0"))
    }
}
