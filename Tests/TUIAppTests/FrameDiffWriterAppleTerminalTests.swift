//  🖥️ TUI — A Terminal UI framework for Swift
//  FrameDiffWriterAppleTerminalTests.swift
//
//  Regression tests for Apple Terminal.app–specific FrameDiffWriter workarounds.
//
//  Created by LAYERED.work
//  License: MIT

import Testing
@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation

@Suite("FrameDiffWriter Apple Terminal workarounds")
@MainActor
struct FrameDiffWriterAppleTerminalTests {
    @Test("Apple Terminal repaints row - 1 whole when a row with Apple Color Emoji changes")
    func appleTerminalRepaintsRowAboveErasedEmoji() {
        let width = 20
        let (bgCode, reset) = ("\u{1B}[48;5;16m", "\u{1B}[0m")
        let writer = FrameDiffWriter(program: .appleTerminal)

        let frame1 = writer.buildOutputLines(
            buffer: FrameBuffer(lines: ["top", "    ⬜⬜", "bottom"]),
            terminalWidth: width, terminalHeight: 3, bgCode: bgCode, reset: reset)
        let term = MockTerminal()
        writer.writeContentDiff(
            newLines: frame1, terminal: term, startRow: 1,
            terminalWidth: width, bgCode: bgCode, reset: reset)
        term.reset()

        // Erase the emoji on row 1; row 0 ("top") is unchanged, yet Apple Terminal
        // must repaint row 0 whole before row 1 to clear the 1-pixel upward overhang.
        let frame2 = writer.buildOutputLines(
            buffer: FrameBuffer(lines: ["top", "", "bottom"]),
            terminalWidth: width, terminalHeight: 3, bgCode: bgCode, reset: reset)
        writer.writeContentDiff(
            newLines: frame2, terminal: term, startRow: 1,
            terminalWidth: width, bgCode: bgCode, reset: reset)

        #expect(writer.rowsWrittenInLastDiff == [0, 1])
        let row0Pos = term.allOutput.range(of: "\u{1B}[1;1H")?.lowerBound
        let row1Pos = term.allOutput.range(of: "\u{1B}[2;1H")?.lowerBound
        #expect(row0Pos != nil)
        #expect(row1Pos != nil)
        if let row0Pos, let row1Pos {
            #expect(row0Pos < row1Pos)
        }
    }

    @Test("Apple Terminal forces whole-line repaint of row - 1 even when row - 1 has an unrelated span edit")
    func appleTerminalForcesWholeRepaintAboveEmojiDespiteSpanEdit() {
        let width = 24
        let (bgCode, reset) = ("\u{1B}[48;5;16m", "\u{1B}[0m")
        let writer = FrameDiffWriter(program: .appleTerminal)

        let frame1 = writer.buildOutputLines(
            buffer: FrameBuffer(lines: ["          score: 0", "  🟧🟧              "]),
            terminalWidth: width, terminalHeight: 2, bgCode: bgCode, reset: reset)
        let term = MockTerminal()
        writer.writeContentDiff(
            newLines: frame1, terminal: term, startRow: 1,
            terminalWidth: width, bgCode: bgCode, reset: reset)
        term.reset()

        // Row 0 only changes its score at column 18, while row 1 clears 🟧🟧 at column 3.
        // A span edit at column 18 would leave the overhang at column 3 stranded; row 0 must write from column 1.
        let frame2 = writer.buildOutputLines(
            buffer: FrameBuffer(lines: ["          score: 1", "                    "]),
            terminalWidth: width, terminalHeight: 2, bgCode: bgCode, reset: reset)
        writer.writeContentDiff(
            newLines: frame2, terminal: term, startRow: 1,
            terminalWidth: width, bgCode: bgCode, reset: reset)

        #expect(writer.rowsWrittenInLastDiff == [0, 1])
        #expect(term.allOutput.contains("\u{1B}[1;1H"))
        #expect(term.allOutput.contains("score: 1"))
    }

    @Test("Apple Terminal does not repaint row - 1 for non-emoji rows, row 0, or non-Apple hosts")
    func overhangRepaintIsScopedToAppleTerminalAndEmoji() {
        let width = 20
        let (bgCode, reset) = ("\u{1B}[48;5;16m", "\u{1B}[0m")

        // Non-emoji (half-block) change on Apple Terminal: row 0 stays untouched.
        let apple = FrameDiffWriter(program: .appleTerminal)
        let hb1 = apple.buildOutputLines(
            buffer: FrameBuffer(lines: ["top", "▀▀▀▀"]),
            terminalWidth: width, terminalHeight: 2, bgCode: bgCode, reset: reset)
        let term1 = MockTerminal()
        apple.writeContentDiff(
            newLines: hb1, terminal: term1, startRow: 1,
            terminalWidth: width, bgCode: bgCode, reset: reset)
        let hb2 = apple.buildOutputLines(
            buffer: FrameBuffer(lines: ["top", "    "]),
            terminalWidth: width, terminalHeight: 2, bgCode: bgCode, reset: reset)
        apple.writeContentDiff(
            newLines: hb2, terminal: term1, startRow: 1,
            terminalWidth: width, bgCode: bgCode, reset: reset)
        #expect(apple.rowsWrittenInLastDiff == [1])

        // Emoji on row 0 on Apple Terminal: no row -1, only row 0 written.
        let appleTop = FrameDiffWriter(program: .appleTerminal)
        let top1 = appleTop.buildOutputLines(
            buffer: FrameBuffer(lines: ["⬜⬜", "below"]),
            terminalWidth: width, terminalHeight: 2, bgCode: bgCode, reset: reset)
        let termTop = MockTerminal()
        appleTop.writeContentDiff(
            newLines: top1, terminal: termTop, startRow: 1,
            terminalWidth: width, bgCode: bgCode, reset: reset)
        let top2 = appleTop.buildOutputLines(
            buffer: FrameBuffer(lines: ["    ", "below"]),
            terminalWidth: width, terminalHeight: 2, bgCode: bgCode, reset: reset)
        appleTop.writeContentDiff(
            newLines: top2, terminal: termTop, startRow: 1,
            terminalWidth: width, bgCode: bgCode, reset: reset)
        #expect(appleTop.rowsWrittenInLastDiff == [0])

        // Non-Apple host (Ghostty): erasing ⬜ on row 1 does not repaint row 0.
        let ghostty = FrameDiffWriter(program: .ghostty)
        let g1 = ghostty.buildOutputLines(
            buffer: FrameBuffer(lines: ["top", "⬜⬜"]),
            terminalWidth: width, terminalHeight: 2, bgCode: bgCode, reset: reset)
        let termG = MockTerminal()
        ghostty.writeContentDiff(
            newLines: g1, terminal: termG, startRow: 1,
            terminalWidth: width, bgCode: bgCode, reset: reset)
        let g2 = ghostty.buildOutputLines(
            buffer: FrameBuffer(lines: ["top", "    "]),
            terminalWidth: width, terminalHeight: 2, bgCode: bgCode, reset: reset)
        ghostty.writeContentDiff(
            newLines: g2, terminal: termG, startRow: 1,
            terminalWidth: width, bgCode: bgCode, reset: reset)
        #expect(ghostty.rowsWrittenInLastDiff == [1])
    }
}
