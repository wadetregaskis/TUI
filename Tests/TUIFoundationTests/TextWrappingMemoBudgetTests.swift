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
}
