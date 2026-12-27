//  🖥️ TUI — A Terminal UI framework for Swift
//  IdentityKeyUnequalTests.swift
//
//  An id that is not equal to itself (a NaN, or a value holding one) is keyed
//  the same every time it is asked.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore

@MainActor
@Suite("identityKey of an id unequal to itself")
struct IdentityKeyUnequalTests {
    private struct Sample: Hashable {
        let name: String
        let reading: Double
    }

    /// The table never found such a value among those it held, so each ask
    /// made a new entry and gave the next key: a row's identity changed
    /// between its measure and its draw.
    @Test("A NaN keeps one key, and a value holding one does")
    func nanIsStable() {
        // Each asked twice; bound first, as two identical operands read as a
        // mistake to the linter.
        let doubles = (identityKey(Double.nan), identityKey(Double.nan))
        #expect(doubles.0 == doubles.1)
        let floats = (identityKey(Float.nan), identityKey(Float.nan))
        #expect(floats.0 == floats.1)
        let sample = Sample(name: "a", reading: .nan)
        let samples = (identityKey(sample), identityKey(sample))
        #expect(samples.0 == samples.1)
        #expect(identityKey(AnyHashable(Double.nan)) == identityKey(Double.nan))
    }

    @Test("It is not the key of a number, nor of another type's NaN")
    func nanIsItsOwn() {
        #expect(identityKey(Double.nan) != identityKey(0.0))
        #expect(identityKey(Double.nan) != identityKey(1.5))
        #expect(identityKey(Double.nan) != identityKey(Float.nan))
        let numbers = (identityKey(1.5), identityKey(1.5))
        #expect(numbers.0 == numbers.1, "and a number is keyed as before")
    }
}
