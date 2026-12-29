//  🖥️ TUI — A Terminal UI framework for Swift
//  RowRefusalMemoryTests.swift
//
//  What a list keeps of its rows' refusals does not go by a dictionary's order.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUILists

@Suite("What a list's rows refused, kept")
struct RowRefusalMemoryTests {
    @Test("Of rows given one id, the first that refuses is kept, in every list")
    func firstOfOneID() {
        // A dictionary's order is its own, so one list alone could be right by luck.
        for _ in 0..<50 {
            var memory = RowRefusalMemory()
            memory.settle(
                count: 8, reports: [1: .selection, 3: .selection, 6: .selection], keyAt: { $0 == 6 ? .place(6) : .id("same") },
                hasRendered: { _ in true })
            #expect(memory.selectionDisabled == [1, 6])
        }
    }
}
