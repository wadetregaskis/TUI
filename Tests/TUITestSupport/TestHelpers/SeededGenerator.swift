//  🖥️ TUI — A Terminal UI framework for Swift
//  SeededGenerator.swift
//
//  The one seeded random generator for the tests that draw their inputs at
//  random: a test that holds a fast path to its slow path over random inputs
//  must draw the same inputs on every run, or what it finds once is gone on
//  the re-run.
//
//  Created by Wade Tregaskis
//  License: MIT

// Built for tests only: a plain `swift build -c release` compiles this file empty (see TUITestSupport in Package.swift).
#if TUI_TEST_SUPPORT && canImport(Testing)

/// SplitMix64: the same numbers from the same seed, on every run and
/// platform.
///
/// A `RandomNumberGenerator`, so it drives `Int.random(in:using:)`,
/// `randomElement(using:)` and `shuffled(using:)`. Put the seed in a failure's
/// message, and take several seeds as a test's arguments rather than one long
/// run, so a failure names the run to make again.
///
/// A target that cannot see this module (TUICoreTests, TUIViewTests,
/// TUIStylingTests) still has a generator of its own.
struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }

    /// A number in `0..<bound`, or 0 where `bound` is less than 1. By
    /// remainder: its bias is of no account for a test's inputs.
    mutating func below(_ bound: Int) -> Int { Int(next() % UInt64(max(1, bound))) }
}

#endif
