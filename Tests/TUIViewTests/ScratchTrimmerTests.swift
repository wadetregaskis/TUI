//  🖥️ TUI — A Terminal UI framework for Swift
//  ScratchTrimmerTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIView

@Suite("ScratchTrimmer shrinks oversized sets and sparse dictionaries above the floor")
struct ScratchTrimmerTests {
    @Test("Set trimmer shrinks an oversized set and its witness partner after quiet passes")
    func setTrimmerShrinksSetAndPartnerPreservingElements() {
        var trimmer = ScratchTrimmer()
        var active = Set<Int>(minimumCapacity: 65_536) // 512 KB of Int buckets (> 256 KB floor)
        var partner = Set<Int>(minimumCapacity: 65_536)
        partner.insert(42)
        partner.insert(99)

        let initialActiveCap = active.capacity
        let initialPartnerCap = partner.capacity
        #expect(initialActiveCap >= 65_536)
        #expect(initialPartnerCap >= 65_536)

        // Simulate a burst pass noted before early clear, then 240 quiet passes.
        trimmer.note(40_000)
        for _ in 0..<240 {
            active.insert(1)
            trimmer.endOfPass(&active) { t in t.shrinkPreserving(&partner) }
        }

        #expect(active.capacity < initialActiveCap / 4, "expected active set capacity to shrink from \(initialActiveCap), got \(active.capacity)")
        #expect(partner.capacity < initialPartnerCap / 4, "expected partner set capacity to shrink from \(initialPartnerCap), got \(partner.capacity)")
        #expect(partner == [42, 99], "partner witness elements must be preserved")
    }

    @Test("Set trimmer leaves small sets below the 256 KB floor untouched")
    func setTrimmerLeavesSmallSetsUntouched() {
        var trimmer = ScratchTrimmer()
        var active = Set<Int>(minimumCapacity: 512)
        let initialCap = active.capacity

        for _ in 0..<240 {
            active.insert(1)
            trimmer.endOfPass(&active)
        }

        #expect(active.capacity == initialCap)
    }

    @Test("shrinkIfSparse compacts a large sparse dictionary while preserving live entries")
    func shrinkIfSparseCompactsLargeDictionary() {
        var dict = [Int: Int](minimumCapacity: 32_768) // 512 KB (> 256 KB floor)
        for i in 0..<10 { dict[i] = i * 10 }
        let initialCap = dict.capacity
        #expect(initialCap >= 32_768)

        ScratchTrimmer.shrinkIfSparse(&dict)
        #expect(dict.capacity < initialCap / 4)
        #expect(dict.count == 10)
        for i in 0..<10 { #expect(dict[i] == i * 10) }
    }

    @Test("shrinkIfSparse leaves small dictionaries below the 256 KB floor untouched")
    func shrinkIfSparseLeavesSmallDictionaryUntouched() {
        var dict = [Int: Int](minimumCapacity: 256)
        dict[1] = 10
        let initialCap = dict.capacity

        ScratchTrimmer.shrinkIfSparse(&dict)
        #expect(dict.capacity == initialCap)
        #expect(dict[1] == 10)
    }
}
