//  🖥️ TUI — A Terminal UI framework for Swift
//  AnyHashableValueHashTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIView

/// A value holding an `AnyHashable`, as a tab view's sidebar holds its tabs'
/// values.
private struct Tagged {
    let tag: AnyHashable
    let tail: UInt8
}

/// An `AnyHashable` is hashed by its base, opened from the `Any` its `base`
/// is, not by casting its box: the box is an existential of a protocol the
/// value hash cannot name, so each one was boxed in an `Any` and cast, 38% of
/// Stress `app-shapes/sidebar-tabs`'s main thread (PROFILE-ROUND-3).
@MainActor
@Suite("An AnyHashable is hashed by its base")
struct AnyHashableValueHashTests {
    private let plans = ValueHashPlans()

    private func hash(_ tag: AnyHashable) -> Int? {
        withUnsafePointer(to: Tagged(tag: tag, tail: 7)) { unsafe plans.valueHash(at: $0) }
    }

    @Test("Its plan reads it as a type that hashes itself, not as an existential cast open")
    func typedStep() {
        #expect(plans.plan(for: Tagged.self).stepDescriptions == ["0: AnyHashable"])
    }

    @Test("Equal bases hash alike, wherever they were made")
    func equalBasesHashAlike() {
        let long = String(repeating: "tab ", count: 8)
        let madeApart = ["tab", "tab", "tab", "tab", "tab", "tab", "tab", "tab", ""].joined(separator: " ")
        #expect(long == madeApart)
        #expect(hash(AnyHashable(long)) != nil)
        #expect(hash(AnyHashable(long)) == hash(AnyHashable(madeApart)))
        let five = 5
        #expect(hash(AnyHashable(five)) == hash(AnyHashable(2 + 3)))
    }

    @Test("Different bases, or one value of different types, hash apart")
    func differentBasesHashApart() {
        #expect(hash(AnyHashable(5)) != hash(AnyHashable(6)))
        #expect(hash(AnyHashable("a")) != hash(AnyHashable("b")))
        // `==` as `AnyHashable`s, but a view may draw an `Int` and a `UInt`
        // differently, so a miss, never a wrong answer.
        #expect(hash(AnyHashable(5)) != hash(AnyHashable(UInt(5))))
    }
}
