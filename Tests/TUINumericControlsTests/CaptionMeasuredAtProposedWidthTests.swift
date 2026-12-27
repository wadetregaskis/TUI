//  🖥️ TUI — A Terminal UI framework for Swift
//  CaptionMeasuredAtProposedWidthTests.swift
//
//  A progress bar's or a linear gauge's caption of two lines, measured at a
//  width proposed in a wider context, as a row measures a child it squeezes:
//  the caption wraps at the width proposed, as it is drawn there.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUINumericControls
@testable import TUITestSupport

@MainActor
@Suite("A caption is measured at the width proposed, not the context's")
struct CaptionMeasuredAtProposedWidthTests {
    private static let caption = "Downloading the latest catalogue"

    private func heights(_ view: some View) -> (measured: Int, drawn: Int) {
        let measured = measureChild(
            view, proposal: ProposedViewSize(width: 29, height: nil),
            context: makeRenderContext(width: 40, height: 10)
        ).height
        return (measured, renderToBuffer(view, context: makeRenderContext(width: 29, height: 10)).height)
    }

    @Test("A progress bar with a caption of two lines is three lines either way")
    func progressBar() {
        let heights = heights(ProgressView(value: 0.3) { Text(Self.caption).lineLimit(2) })
        #expect(heights.drawn == 3)
        #expect(heights.measured == heights.drawn)
    }

    @Test("So is a linear gauge")
    func linearGauge() {
        let heights = heights(
            Gauge(value: 0.3) { Text(Self.caption).lineLimit(2) }.gaugeStyle(.linearCapacity))
        #expect(heights.drawn == 3)
        #expect(heights.measured == heights.drawn)
    }

    @Test("In a row beside a button the bar's own line is drawn")
    func barBesideAButton() {
        let row = HStack {
            ProgressView(value: 0.3) { Text(Self.caption).lineLimit(2) }
            Button("Cancel") {}
        }
        let buffer = renderToBuffer(row, context: makeRenderContext(width: 40, height: 10))
        #expect(buffer.height == 3, "\(buffer.lines.map(\.stripped))")
    }
}
