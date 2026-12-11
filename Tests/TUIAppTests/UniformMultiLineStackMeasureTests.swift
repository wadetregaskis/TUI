//  🖥️ TUI — A Terminal UI framework for Swift
//  UniformMultiLineStackMeasureTests.swift
//
//  Regression tests for `LazyVStack` uniform-row height and width measurement
//  when multi-line rows overflow a budget on non-divisible boundaries or exceed
//  the viewport height.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport

@MainActor
@Suite("Uniform multi-line LazyVStack measurement")
struct UniformMultiLineStackMeasureTests {
    @Test("Uniform 3-line LazyVStack past 4,096 lines measures full height on Frame 1+ rather than stopping at 4,095")
    func multiLineStackScrollsPast4096Lines() {
        let view = ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(0..<2_000, id: \.self) { index in
                    Text(verbatim: "Row \(index) a\nRow \(index) b\nRow \(index) c")
                }
            }
        }
        let harness = InputChainHarness(width: 30, height: 12)
        // Two frames seed `hypothesisExtent = 3` so subsequent frames use `uniformSeekSizeThatFits`.
        _ = harness.frame(view)
        _ = harness.frame(view)
        harness.press(KeyEvent(key: .end))
        let end = harness.frame(view).lines.map(\.stripped).joined(separator: "\n")
        #expect(end.contains("Row 1999 c"), "expected stack to reach Row 1999 past line 4096:\n\(end)")
    }

    @Test("Uniform LazyVStack whose rows exceed viewport height keeps width and overflow height on Frame 1+")
    func tallUniformRowPreservesWidthAndHeightOnFrame1() {
        let view = HStack(alignment: .top, spacing: 1) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(0..<10, id: \.self) { index in
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(0..<15, id: \.self) { row in
                                Text(verbatim: "Section \(index) Line \(row)")
                            }
                        }
                    }
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            Text(verbatim: "marker")
        }
        let harness = InputChainHarness(width: 40, height: 12)
        let expectedTopPrefixes = ["Section 0 Line 0", "Section 0 Line 12", "Section 1 Line 8"]
        for expected in expectedTopPrefixes {
            let lines = harness.frame(view).lines.map(\.stripped)
            let first = lines.first ?? ""
            #expect(first.hasPrefix(expected), "expected '\(expected)' at top:\n\(lines.joined(separator: "\n"))")
            #expect(first.contains("▲ marker"), "expected sibling marker right after scrollbar:\n\(lines.joined(separator: "\n"))")
            harness.press(KeyEvent(key: .pageDown))
        }
    }
}
