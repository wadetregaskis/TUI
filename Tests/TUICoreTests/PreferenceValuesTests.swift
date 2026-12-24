//  🖥️ TUI — A Terminal UI framework for Swift
//  PreferenceValuesTests.swift
//
//  Created by LAYERED.work
//  License: MIT

import Testing

@testable import TUICore

/// String preference key for testing.
private struct ValStringKey: PreferenceKey {
    static let defaultValue: String = "default"
}

/// Counter preference key for testing.
private struct ValCounterKey: PreferenceKey {
    static let defaultValue: Int = 0
}

/// Collects numbers, and counts how often what was collected had to be copied to add one.
private struct ValCollectingKey: PreferenceKey {
    struct Collected {
        final class Storage {
            var numbers: [Int]
            var copies: Int
            init(_ numbers: [Int], copies: Int = 0) { (self.numbers, self.copies) = (numbers, copies) }
        }
        var storage: Storage
    }

    static var defaultValue: Collected { Collected(storage: .init([])) }

    static func reduce(value: inout Collected, nextValue: () -> Collected) {
        if !isKnownUniquelyReferenced(&value.storage) {
            value.storage = .init(value.storage.numbers, copies: value.storage.copies + 1)
        }
        value.storage.numbers += nextValue().storage.numbers
    }
}

@MainActor
@Suite("PreferenceValues Tests")
struct PreferenceValuesTests {

    @Test("Empty values return default")
    func emptyDefault() {
        let values = PreferenceValues()
        #expect(values[ValStringKey.self] == "default")
        #expect(values[ValCounterKey.self] == 0)
    }

    @Test("Set and get value")
    func setAndGet() {
        var values = PreferenceValues()
        values[ValStringKey.self] = "custom"
        #expect(values[ValStringKey.self] == "custom")
    }

    @Test("Different keys are independent")
    func independentKeys() {
        var values = PreferenceValues()
        values[ValStringKey.self] = "hello"
        values[ValCounterKey.self] = 42
        #expect(values[ValStringKey.self] == "hello")
        #expect(values[ValCounterKey.self] == 42)
    }

    @Test("Merge overwrites existing values")
    func mergeOverwrites() {
        var base = PreferenceValues()
        base[ValStringKey.self] = "original"

        var other = PreferenceValues()
        other[ValStringKey.self] = "overwritten"

        base.merge(other)
        #expect(base[ValStringKey.self] == "overwritten")
    }

    @Test("Merging many children adds to what was collected, and doesn't copy it for each")
    func mergeCollectsInPlace() {
        var collected = PreferenceValues()
        for number in 0..<10 {
            var child = PreferenceValues()
            child[ValCollectingKey.self] = .init(storage: .init([number]))
            collected.merge(child)
        }
        #expect(collected[ValCollectingKey.self].storage.numbers == Array(0..<10))
        // The first child's is taken as it is, while the child still holds it.
        #expect(collected[ValCollectingKey.self].storage.copies <= 1)
    }

    @Test("Merge preserves non-overlapping values")
    func mergePreservesOthers() {
        var base = PreferenceValues()
        base[ValStringKey.self] = "kept"

        var other = PreferenceValues()
        other[ValCounterKey.self] = 99

        base.merge(other)
        #expect(base[ValStringKey.self] == "kept")
        #expect(base[ValCounterKey.self] == 99)
    }

    @Test("Merge with empty values is no-op")
    func mergeEmpty() {
        var base = PreferenceValues()
        base[ValStringKey.self] = "unchanged"

        base.merge(PreferenceValues())
        #expect(base[ValStringKey.self] == "unchanged")
    }
}
