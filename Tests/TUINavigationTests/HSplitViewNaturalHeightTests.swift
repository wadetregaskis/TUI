//  🖥️ TUI — A Terminal UI framework for Swift
//  HSplitViewNaturalHeightTests.swift
//
//  Offered no height — a vertical scroll view's content, `.fixedSize` — an
//  `HSplitView` is as tall as its tallest pane at the width the pane is drawn
//  at. It counted each pane's lines as if the pane were alone across the
//  split, so a pane whose text wraps at its share was cut.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUINavigation
@testable import TUITestSupport

@MainActor
@Suite("An HSplitView offered no height is as tall as its panes are at their widths")
struct HSplitViewNaturalHeightTests {
    private static let words = 46

    private static var split: some View {
        HSplitView {
            Text("a")
            Text(String(repeating: "word ", count: words))
        }
    }

    private func wordsDrawn(_ buffer: FrameBuffer) -> Int {
        buffer.lines.reduce(0) { $0 + $1.stripped.components(separatedBy: "word").count - 1 }
    }

    @Test("In a scroll view every line of a pane that wraps is there")
    func scrollViewHoldsEveryLine() {
        let buffer = renderToBuffer(ScrollView { Self.split }, context: makeRenderContext(width: 80, height: 24))
        #expect(wordsDrawn(buffer) == Self.words, "\(buffer.lines.map(\.stripped))")
    }

    @Test("Under .fixedSize it is as tall as it is drawn", arguments: [30, 50, 80])
    func fixedSizeIsAsTallAsDrawn(width: Int) {
        let buffer = renderToBuffer(
            Self.split.fixedSize(horizontal: false, vertical: true),
            context: makeRenderContext(width: width, height: 60))
        #expect(wordsDrawn(buffer) == Self.words, "\(buffer.lines.map(\.stripped))")
        // No line of the split is left blank below the pane's last.
        #expect(buffer.lines.last?.stripped.contains("word") == true, "\(buffer.lines.map(\.stripped))")
    }
}
