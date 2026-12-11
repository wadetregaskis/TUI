//  🖥️ TUI — A Terminal UI framework for Swift
//  ColorPulseRampBoundsTests.swift
//
//  Verifies Color.breathStep and Color.pulseRamp handle non-positive counts,
//  Int.max and huge sample counts safely.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIStyling

@MainActor
@Suite("Color breathStep and pulseRamp bounds")
struct ColorPulseRampBoundsTests {
    @Test("Color.breathStep and pulseRamp handle non-positive counts, Int.max, and huge samples")
    func pulseRampAndBreathStepBounds() {
        #expect(Color.breathStep(atPhase: 1.0, of: 0) == 0)
        #expect(Color.breathStep(atPhase: 0.5, of: -3) == 0)
        #expect(Color.breathStep(atPhase: 0.0, of: .max) == 0)
        #expect(Color.breathStep(atPhase: 1.0, of: .max) == .max - 1)
        #expect(Color.breathStep(atPhase: .nan, of: 16) >= 0)

        let ramp = Color.pulseRamp(
            from: .rgb(10, 40, 10), to: .rgb(40, 220, 40), depth: .basic16, samples: 1_000_000,
            terminalColorsGeneration: TerminalColors.generation)
        #expect(!ramp.isEmpty && ramp.count <= 4_097)
    }
}
