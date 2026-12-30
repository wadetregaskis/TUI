//  🖥️ TUI — A Terminal UI framework for Swift
//  RowIDLookupTests.swift
//
//  Verifies RowIDLookup's head/tail/nearby/integer/binary probes and linear
//  fallback across ordered, descending, unordered, multi-view, and AnyHashable
//  row collections.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIView

@Suite("RowIDLookup")
struct RowIDLookupTests {
    @Test("Empty collection returns nil")
    func emptyCollection() {
        #expect(RowIDLookup.findIndex(of: 0, count: 0, idAt: { _ in 0 }) == nil)
    }

    @Test("Head and tail probes find first and last rows in O(1) reads")
    func headAndTailProbes() {
        var reads = 0
        let count = 100_000
        let idAt: (Int) -> String? = { index in
            reads += 1
            return "row-\(index)"
        }

        let head = RowIDLookup.findIndex(of: "row-0", count: count, idAt: idAt)
        #expect(head == 0)
        #expect(reads == 1)

        reads = 0
        let tail = RowIDLookup.findIndex(of: "row-99999", count: count, idAt: idAt)
        #expect(tail == 99_999)
        #expect(reads <= 4)
    }

    @Test("Nearby ring probe finds shifted row without reading row 0")
    func nearbyRingProbeAvoidsRowZero() {
        var touchedRowZero = false
        var reads = 0
        let count = 10_000
        let idAt: (Int) -> Int? = { index in
            if index == 0 { touchedRowZero = true }
            reads += 1
            return index * 10
        }

        let found = RowIDLookup.findIndex(of: 5_030, count: count, near: 500, idAt: idAt)
        #expect(found == 503)
        #expect(!touchedRowZero)
        #expect(reads <= 10)
    }

    @Test("Integer direct and offset probes work for concrete Int and AnyHashable")
    func integerProbes() {
        var reads = 0
        let count = 100_000
        let direct = RowIDLookup.findIndex(of: 75_000, count: count) { index in
            reads += 1
            return index
        }
        #expect(direct == 75_000)
        #expect(reads <= 5)

        reads = 0
        let offset = RowIDLookup.findIndex(of: AnyHashable(100_500), count: count) { index in
            reads += 1
            return AnyHashable(100_000 + index)
        }
        #expect(offset == 500)
        #expect(reads <= 6)
    }

    @Test("Monotonic Comparable binary search handles ascending and descending non-integer ids")
    func monotonicBinarySearch() {
        func paddedID(_ value: Int) -> String {
            let digits = String(value)
            return "id-" + String(repeating: "0", count: max(0, 5 - digits.count)) + digits
        }
        let count = 10_000
        var reads = 0
        let ascending = RowIDLookup.findIndex(of: "id-04321", count: count) { index in
            reads += 1
            return paddedID(index)
        }
        #expect(ascending == 4_321)
        #expect(reads < 40)

        reads = 0
        let descending = RowIDLookup.findIndex(of: AnyHashable("id-04321"), count: count) { index in
            reads += 1
            return AnyHashable(paddedID(count - 1 - index))
        }
        #expect(descending == count - 1 - 4_321)
        #expect(reads < 40)
    }

    @Test("Unordered ids fall back to linear scan accurately")
    func unorderedFallback() {
        let items = (0..<200).map { ($0 * 73) % 200 }
        for target in [0, 1, 99, 150, 199] {
            let expected = items.firstIndex(of: target)
            let actual = RowIDLookup.findIndex(of: target, count: items.count) { items[$0] }
            #expect(actual == expected)
        }
        #expect(RowIDLookup.findIndex(of: 999, count: items.count) { items[$0] } == nil)
    }

    @Test("Consecutive duplicate ids return the earliest ordinal in the run")
    func consecutiveDuplicatesReturnEarliest() {
        // Multi-view ForEach rows (B15): 3 views per element.
        let count = 300
        let idAt: (Int) -> Int? = { $0 / 3 }
        #expect(RowIDLookup.findIndex(of: 0, count: count, idAt: idAt) == 0)
        #expect(RowIDLookup.findIndex(of: 50, count: count, idAt: idAt) == 150)
        #expect(RowIDLookup.findIndex(of: 99, count: count, idAt: idAt) == 297)
        #expect(RowIDLookup.findIndex(of: 50, count: count, near: 152, idAt: idAt) == 150)
    }
}
