//  🖥️ TUI — A Terminal UI framework for Swift
//  TransitionPayloadTests.swift
//
//  A view that slides or grows takes what is said of its cells along: the runs a
//  spinner's steps are drawn from, and the regions `.opacity(_:)` fades by.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIEffects
@testable import TUIFoundation
@testable import TUITestSupport

@MainActor
@Suite("What a transition says of the cells it moves")
struct TransitionPayloadTests {
    /// Twenty columns, two rows: a spinner of four cells and a faded word of
    /// six, both at the start of the first.
    private var buffer: FrameBuffer {
        var buffer = FrameBuffer(lines: ["abcdefghijklmnopqrst", "ABCDEFGHIJKLMNOPQRST"])
        buffer.animatedCells = [
            AnimatedCellRun(offsetX: 0, offsetY: 0, width: 4, frames: ["abcd", "ABCD"], clock: .content)
        ]
        buffer.opacityRegions = [OpacityRegion(offsetX: 0, offsetY: 0, width: 6, height: 1, opacity: 0.4)]
        return buffer
    }

    private func applied(_ effect: AnyTransition.Effect, phase: Double) -> FrameBuffer {
        effect.apply(to: buffer, phase: phase, context: makeRenderContext(width: 20, height: 2)).buffer
    }

    @Test("Sliding in from the right, they are where the cells are, and cut where those are")
    func slides() {
        let half = applied(.move(edge: .trailing), phase: 0.5)
        #expect(half.lines[0].stripped.hasPrefix(String(repeating: " ", count: 10) + "abcd"), "precondition")
        #expect(half.animatedCells.map(\.offsetX) == [10])
        #expect(half.opacityRegions.map(\.offsetX) == [10])
        let nearlyIn = applied(.move(edge: .leading), phase: 0.9)
        #expect(nearlyIn.lines[0].stripped.hasPrefix("cdef"), "precondition")
        #expect(nearlyIn.animatedCells.map(\.width) == [2] && nearlyIn.animatedCells.map(\.frames) == [["cd", "CD"]])
        #expect(nearlyIn.opacityRegions.map(\.width) == [4])
        let halfFromLeft = applied(.move(edge: .leading), phase: 0.5)
        #expect(halfFromLeft.animatedCells.isEmpty && halfFromLeft.opacityRegions.isEmpty)
    }

    @Test("Growing, they are only in the cells uncovered so far")
    func grows() {
        let half = applied(.scale(factor: 0, anchor: .leading), phase: 0.1)
        #expect(half.animatedCells.allSatisfy { $0.offsetX + $0.width <= 2 })
        #expect(half.opacityRegions.allSatisfy { $0.offsetX + $0.width <= 2 })
        let centred = applied(.scale(factor: 0, anchor: .center), phase: 0.5)
        #expect(centred.animatedCells.isEmpty)
        #expect(centred.opacityRegions.map { [$0.offsetX, $0.width] }.allSatisfy { $0 == [5, 1] })
    }
}
