//  🖥️ TUI — A Terminal UI framework for Swift
//  TestHelpers.swift
//
//  Shared deterministic PRNG for randomised TUICoreTests sweeps.
//
//  Created by LAYERED.work
//  License: MIT

/// Deterministic 64-bit linear congruential generator (Knuth/MMIX constants)
/// used by randomised oracle suites in `TUICoreTests`.
struct SeededPRNG {
    var state: UInt64

    init(seed: UInt64) {
        self.state = seed
    }

    mutating func nextRaw() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return state
    }

    mutating func next(_ bound: Int) -> Int {
        Int((nextRaw() >> 33) % UInt64(bound))
    }
}
