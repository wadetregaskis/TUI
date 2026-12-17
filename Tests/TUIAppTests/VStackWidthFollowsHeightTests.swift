//  🖥️ TUI — A Terminal UI framework for Swift
//  VStackWidthFollowsHeightTests.swift
//
//  Created by LAYERED.work
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUIView

@MainActor
private final class MeasureCounter {
    var count = 0
}

private struct CountedTallLeaf: View, Renderable, Layoutable {
    let counter: MeasureCounter
    var body: Never { fatalError("renders via Renderable") }

    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        counter.count += 1
        return ViewSize.fixed(20, 4)
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        FrameBuffer(lines: Array(repeating: String(repeating: "x", count: 20), count: 4))
    }
}

private struct PaddedAdaptivePanel: View {
    var body: some View {
        ViewThatFits(in: [.horizontal, .vertical]) {
            Color.blue.frame(width: 25, height: 2)
            Text("ok")
        }
        .padding(.horizontal, 1)
    }
}

@MainActor
private func nestedAdaptiveColumns(depth: Int, counter: MeasureCounter) -> AnyView {
    guard depth > 0 else {
        return AnyView(
            ViewThatFits(in: [.horizontal, .vertical]) {
                CountedTallLeaf(counter: counter)
                Text("x")
            })
    }
    return AnyView(
        VStack(alignment: .leading, spacing: 0) {
            Text("h")
            nestedAdaptiveColumns(depth: depth - 1, counter: counter)
        })
}

@MainActor
@Suite("VStack measures and renders height-dependent widths consistently")
struct VStackWidthFollowsHeightTests {

    @Test("Column measures squeezed HStack and wrapped ViewThatFits at their drawn width")
    func columnMeasuresSqueezedHStackAndWrappedViewThatFitsAtDrawnWidth() {
        let context = makeBareRenderContext(width: 40, height: 2)
        let rowColumn = VStack(alignment: .leading, spacing: 0) {
            Text("header")
            HStack(spacing: 1) {
                Text("a")
                ViewThatFits(in: [.horizontal, .vertical]) {
                    Color.blue.frame(width: 27, height: 2)
                    Text("x")
                }
            }
        }
        let measuredRow = measureChild(rowColumn, proposal: ProposedViewSize(width: nil, height: 2), context: context)
        let drawnRow = renderToBuffer(rowColumn, context: context)
        #expect(drawnRow.width == 6)
        #expect(measuredRow.width == drawnRow.width, "measured \(measuredRow), drawn \(drawnRow.width)")

        let wrappedColumn = VStack(alignment: .leading, spacing: 0) {
            Text("header")
            PaddedAdaptivePanel()
        }
        let measuredWrapped = measureChild(
            wrappedColumn, proposal: ProposedViewSize(width: nil, height: 2), context: context)
        let drawnWrapped = renderToBuffer(wrappedColumn, context: context)
        #expect(drawnWrapped.width == 6)
        #expect(measuredWrapped.width == drawnWrapped.width, "measured \(measuredWrapped), drawn \(drawnWrapped.width)")
    }

    @Test("Column switching from flexible-width to fixed-width candidate draws its measured width")
    func columnSwitchingFromFlexibleToFixedCandidateDrawsMeasuredWidth() {
        let context = makeBareRenderContext(width: 80, height: 2)
        let column = VStack(alignment: .leading, spacing: 0) {
            Text("header")
            ViewThatFits(in: [.horizontal, .vertical]) {
                Color.blue.frame(maxWidth: .infinity, minHeight: 2)
                Text("short")
            }
        }
        let measured = measureChild(column, proposal: ProposedViewSize(width: nil, height: 2), context: context)
        let drawn = renderToBuffer(column, context: context)
        #expect(measured.width == 6)
        #expect(!measured.isWidthFlexible, "squeezed fallback is fixed-width: \(measured)")
        #expect(drawn.width == 6, "render should not stretch to full width 80: \(drawn.width)")
    }

    @Test("Nested columns over ViewThatFits stay within bounded measure walks")
    func nestedColumnsOverViewThatFitsDoNotExplodeExponentially() {
        let counter = MeasureCounter()
        let context = makeRenderContext(width: 30, height: 12)
        _ = measureChild(
            nestedAdaptiveColumns(depth: 20, counter: counter),
            proposal: ProposedViewSize(width: nil, height: nil),
            context: context)
        #expect(counter.count <= 200, "\(counter.count) measures of the leaf")
    }
}
