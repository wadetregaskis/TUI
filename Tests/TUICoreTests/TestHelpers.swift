//  🖥️ TUI — A Terminal UI framework for Swift
//  TestHelpers.swift
//
//  Shared deterministic PRNG for randomised TUICoreTests sweeps.
//
//  Created by LAYERED.work
//  License: MIT

/// Deterministic 64-bit linear congruential generator (Knuth/MMIX constants)
/// used by randomised oracle suites in `TUICoreTests`.
///
/// Also a `RandomNumberGenerator`, for `Int.random(in:using:)` and
/// `randomElement(using:)`: a randomised test draws from this, with its seed
/// in the failure's message, never from the system's generator, whose inputs
/// are gone when the test is run again. (TUICoreTests cannot see
/// TUITestSupport's `SplitMix64`.)
struct SeededPRNG: RandomNumberGenerator {
    var state: UInt64

    init(seed: UInt64) {
        self.state = seed
    }

    mutating func nextRaw() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return state
    }

    /// The high halves of two steps: an LCG's low bits repeat too soon to
    /// hand out.
    mutating func next() -> UInt64 {
        let high = nextRaw() >> 32
        return high << 32 | nextRaw() >> 32
    }

    mutating func next(_ bound: Int) -> Int {
        Int((nextRaw() >> 33) % UInt64(bound))
    }
}
