//  🖥️ TUI — A Terminal UI framework for Swift
//  TextWrappingMemoBudgetTests.swift
//
//  Verifies that TextWrapping's process-wide memos stay bounded in bytes even
//  when a long Text streams hundreds of distinct multi-kilobyte revisions.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation

@MainActor
@Suite("TextWrapping memo byte budget", .serialized)
struct TextWrappingMemoBudgetTests {
    @Test("Streaming 500 distinct 20 KB texts stays within the per-table byte cap")
    func streamingLongTextStaysBounded() {
        TextWrapping.clearWrapCache()
        defer { TextWrapping.clearWrapCache() }

        let base = String(repeating: "word ", count: 4_000)  // 20,000 UTF-8 bytes
        for step in 0..<500 {
            let text = base + "step-\(step)"
            let wrapped = TextWrapping.wrapMeasured(text, width: 80)
            #expect(wrapped.lines.count > 200)
            _ = TextWrapping.fitMeasured(text, width: 80, maxLines: 100)
            #expect(TextWrapping.memoByteCount <= TextWrapping.tableByteLimit * 3)
        }
        // The most recent revision stays hot within the frame.
        let latest = base + "step-499"
        let before = TextWrapping.memoByteCount
        _ = TextWrapping.wrapMeasured(latest, width: 80)
        #expect(TextWrapping.memoByteCount == before)
    }

    @Test("Varying maxLines on fitting text reuses wrap memos without growing fitCache")
    func fittingTextAcrossHeightsDoesNotGrowFitCache() {
        TextWrapping.clearWrapCache()
        defer { TextWrapping.clearWrapCache() }

        let singleLine = "Short label that fits on one line"
        let multiLine = "First line wraps cleanly onto a second line at width twenty"

        // Prime wrap memos (as Text's measure pass does).
        let singleWrap = TextWrapping.wrapMeasured(singleLine, width: 60)
        let multiWrap = TextWrapping.wrapMeasured(multiLine, width: 20)
        #expect(singleWrap.lines.count == 1)
        #expect(multiWrap.lines.count > 1)
        let afterWrapBytes = TextWrapping.memoByteCount

        // Fitting at many different offered heights must reuse the wrap memos
        // and leave `memoByteCount` unchanged.
        for offeredHeight in multiWrap.lines.count...(multiWrap.lines.count + 40) {
            let singleFit = TextWrapping.fitMeasured(singleLine, width: 60, maxLines: offeredHeight)
            let multiFit = TextWrapping.fitMeasured(multiLine, width: 20, maxLines: offeredHeight)
            #expect(singleFit.lines == singleWrap.lines)
            #expect(singleFit.widths == singleWrap.widths)
            #expect(!singleFit.isCut)
            #expect(multiFit.lines == multiWrap.lines)
            #expect(multiFit.widths == multiWrap.widths)
            #expect(!multiFit.isCut)
        }
        #expect(TextWrapping.memoByteCount == afterWrapBytes)
    }

    @Test("fitMeasured fast path matches cold evaluation on truncation edge cases")
    func fitMeasuredEdgeCasesMatchCold() {
        let cases: [(text: String, width: Int, maxLines: Int, mode: TruncationMode, wordBoundary: Bool)] = [
            ("    indented", 3, 5, .tail, false),
            ("    indented", 3, 5, .head, false),
            ("    indented", 3, 5, .middle, false),
            ("😀", 1, 5, .tail, false),
            ("hello world", 0, 5, .tail, false),
            ("hello world", -2, 5, .tail, false),
            ("hello world", 20, 0, .tail, false),
            ("one two three four", 7, 2, .tail, true),
            ("one two three four", 7, 2, .head, false),
            ("one two three four", 7, 2, .middle, false),
            ("one two three four", 7, 3, .tail, false),
        ]
        for testCase in cases {
            TextWrapping.clearWrapCache()
            let cold = TextWrapping.fitMeasured(
                testCase.text, width: testCase.width, maxLines: testCase.maxLines,
                mode: testCase.mode, atWordBoundary: testCase.wordBoundary)

            // Now prime wrapMeasured first, then call fitMeasured (fast path eligible).
            TextWrapping.clearWrapCache()
            _ = TextWrapping.wrapMeasured(testCase.text, width: testCase.width)
            let warm = TextWrapping.fitMeasured(
                testCase.text, width: testCase.width, maxLines: testCase.maxLines,
                mode: testCase.mode, atWordBoundary: testCase.wordBoundary)

            #expect(warm.lines == cold.lines)
            #expect(warm.widths == cold.widths)
            #expect(warm.isCut == cold.isCut)
            #expect(!warm.brokeAWord)
            #expect(!warm.isStoppedEarly)
        }
        TextWrapping.clearWrapCache()
    }
}
