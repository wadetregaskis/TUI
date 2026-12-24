//  🖥️ TUI — A Terminal UI framework for Swift
//  BreathingLabelFramesTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUIStyling
@testable import TUIView

/// What a focused label that is a view is drawn for: each different colour of its
/// breath, once, whose drawings the run loop then replays in the breath's order.
@MainActor
@Suite("A breathing label is drawn once for each colour")
struct BreathingLabelFramesTests {

    /// The inks a label was drawn in, in order.
    private final class Inks {
        var drawn: [Color] = []
    }

    /// Eight steps up and eight down.
    private static let cycle = SelectionEmphasisCycle(
        frames: (0..<16).map { step in
            SelectionEmphasis(
                isFocused: true, animation: .pulse, phase: (cos(2 * .pi * Double(step) / 16) + 1) / 2, blinkOn: true)
        }, step: 3)

    private func buffer(_ inks: Inks) -> FrameBuffer {
        let cycle = Self.cycle
        return BreathingLabel.draw(
            ends: (dim: .rgb(40, 60, 80), bright: .rgb(200, 220, 240)), cycle: cycle, indicating: true, isMeasuring: false
        ) { ink in
            inks.drawn.append(ink)
            return FrameBuffer(lines: ["one \(ink)", "two"])
        }
    }

    @Test("No colour is drawn twice, and every frame is its own colour's")
    func eachColourOnce() throws {
        let inks = Inks()
        let label = buffer(inks)
        #expect(inks.drawn.count > 2)
        #expect(Set(inks.drawn).count == inks.drawn.count)
        let run = try #require(label.animatedCells.first)
        let colours = Self.cycle.colors(dim: .rgb(40, 60, 80), bright: .rgb(200, 220, 240))
        #expect(run.frames == colours.map { "one \($0)" })
    }
}
