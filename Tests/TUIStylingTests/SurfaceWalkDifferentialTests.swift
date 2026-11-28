//  🖥️ TUI — A Terminal UI framework for Swift
//  SurfaceWalkDifferentialTests.swift
//
//  `Palette.surfaceWalk` quantises what does not change from step to step once
//  a walk rather than once a step. The walk as it was written before that, kept
//  here, must answer exactly what the walk answers now: for random bases, both
//  directions, separations, guards and depths.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIStyling

@Suite("The surface walk answers what it answered before its invariants were hoisted")
struct SurfaceWalkDifferentialTests {
    /// The walk as `Theme.swift` wrote it before the hoist: the text, the base and
    /// the depth read again at every step.
    static func referenceWalk(
        from base: Color, lighter: Bool, separation: Double, readableFor text: Color?, orBestEffort: Bool
    ) -> Color? {
        var factor = 1.0
        var best: Color?
        while factor > 0, factor < SystemPalette.surfaceFactorLimit {
            factor += lighter ? SystemPalette.surfaceStep : -SystemPalette.surfaceStep
            let candidate = SystemPalette.scaled(base, by: factor)
            if let text,
                text.downsampledToPalette256().contrastRatio(
                    against: candidate.downsampledToPalette256()) < ViewConstants.labelContrastFloor
            {
                break
            }
            best = candidate
            if SystemPalette.isVisiblySeparate(candidate, from: base, separation: separation) {
                return candidate
            }
            if candidate.isSaturated(atWhite: lighter) { break }
        }
        return orBestEffort ? best : nil
    }

    /// A small deterministic generator, so a failure names a case that recurs.
    struct SplitMix: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var mixed = state
            mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
            mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
            return mixed ^ (mixed >> 31)
        }
    }

    /// A random base: a third anywhere, a third near black and a third near
    /// white, where the walk is longest.
    static func base(_ index: Int, _ random: inout SplitMix) -> Color {
        let channel = { (range: ClosedRange<UInt8>, random: inout SplitMix) in UInt8.random(in: range, using: &random) }
        switch index % 3 {
        case 0: return .rgb(channel(0...255, &random), channel(0...255, &random), channel(0...255, &random))
        case 1: return .rgb(channel(0...12, &random), channel(0...12, &random), channel(0...12, &random))
        default: return .rgb(channel(240...255, &random), channel(230...255, &random), channel(220...255, &random))
        }
    }

    @Test(
        "Random bases, directions, separations and guards walk to the same surface",
        arguments: [ColorDepth.truecolor, .palette256, .basic16])
    func sameAnswers(depth: ColorDepth) {
        var random = SplitMix(state: 0x93)
        ColorDepth.withCurrent(depth) {
            var walked = 0
            for index in 0..<600 {
                let base = Self.base(index, &random)
                let separations = [SystemPalette.planeSeparation, SystemPalette.wellSeparation, .random(in: 1...30, using: &random)]
                let text: Color? = index.isMultiple(of: 4) ? nil : Self.base(index / 4, &random)
                for lighter in [false, true] {
                    for bestEffort in [false, true] {
                        let separation = separations[index % 3]
                        let now = SystemPalette.surfaceWalk(
                            from: base, lighter: lighter, separation: separation, readableFor: text,
                            orBestEffort: bestEffort)
                        let before = Self.referenceWalk(
                            from: base, lighter: lighter, separation: separation, readableFor: text,
                            orBestEffort: bestEffort)
                        #expect(now == before, "\(base) lighter \(lighter) by \(separation) @\(depth)")
                        if now != nil { walked += 1 }
                    }
                }
            }
            // Most walks found a surface, so the comparisons were not all of `nil`.
            #expect(walked > 1_000)
        }
    }
}
