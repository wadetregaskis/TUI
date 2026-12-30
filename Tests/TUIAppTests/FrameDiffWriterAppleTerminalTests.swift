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

    @Test("withoutOpeningErase strips ESC[2K from full rows and preserves it on empty rows")
    func withoutOpeningErasePreservesEmptyRows() {
        let bg = "\u{1B}[48;5;16m"
        let reset = "\u{1B}[0m"
        #expect(FrameDiffWriter.withoutOpeningErase(bg + "\u{1B}[2K" + reset) == bg + "\u{1B}[2K" + reset)
        #expect(FrameDiffWriter.withoutOpeningErase(bg + "\u{1B}[2Khello" + reset) == bg + "hello" + reset)
        #expect(FrameDiffWriter.withoutOpeningErase("\u{1B}[2K   " + reset) == "   " + reset)
        #expect(
            FrameDiffWriter.withoutOpeningErase(bg + "\u{1B}[2K\u{1B}[38;5;46m▀" + reset)
                == bg + "\u{1B}[38;5;46m▀" + reset)
    }

    @Test("Apple Terminal omits ESC[2K on in-place whole-line overwrites while keeping it on first frame and other hosts")
    func appleTerminalOmitsEraseOnInPlaceWholeLineOverwrites() {
        let width = 20
        let (bgCode, reset) = ("\u{1B}[48;5;16m", "\u{1B}[0m")

        let apple = FrameDiffWriter(program: .appleTerminal)
        let f1 = apple.buildOutputLines(
            buffer: FrameBuffer(lines: ["⬜⬜  🌸"]),
            terminalWidth: width, terminalHeight: 1, bgCode: bgCode, reset: reset)
        let term = MockTerminal()
        apple.writeContentDiff(
            newLines: f1, terminal: term, startRow: 1,
            terminalWidth: width, bgCode: bgCode, reset: reset)
        // First frame (no previous row) keeps ESC[2K.
        #expect(term.allOutput.contains("\u{1B}[2K"))
        term.reset()

        // Second frame overwrites the emoji row whole in place: must NOT emit ESC[2K.
        let f2 = apple.buildOutputLines(
            buffer: FrameBuffer(lines: ["🟧🟧  🐸"]),
            terminalWidth: width, terminalHeight: 1, bgCode: bgCode, reset: reset)
        apple.writeContentDiff(
            newLines: f2, terminal: term, startRow: 1,
            terminalWidth: width, bgCode: bgCode, reset: reset)
        #expect(!term.allOutput.contains("\u{1B}[2K"))
        #expect(term.allOutput.contains("🟧🟧"))
        #expect(term.allOutput.contains("🐸"))

        // Non-Apple host (Ghostty) keeps ESC[2K on whole-line overwrites.
        let ghostty = FrameDiffWriter(program: .ghostty)
        let g1 = ghostty.buildOutputLines(
            buffer: FrameBuffer(lines: ["⬜⬜  🌸"]),
            terminalWidth: width, terminalHeight: 1, bgCode: bgCode, reset: reset)
        let termG = MockTerminal()
        ghostty.writeContentDiff(
            newLines: g1, terminal: termG, startRow: 1,
            terminalWidth: width, bgCode: bgCode, reset: reset)
        termG.reset()
        let g2 = ghostty.buildOutputLines(
            buffer: FrameBuffer(lines: ["🟧🟧  🐸"]),
            terminalWidth: width, terminalHeight: 1, bgCode: bgCode, reset: reset)
        ghostty.writeContentDiff(
            newLines: g2, terminal: termG, startRow: 1,
            terminalWidth: width, bgCode: bgCode, reset: reset)
        #expect(termG.allOutput.contains("\u{1B}[2K"))
    }

    @Test("Half-block canvas beside an unchanged emoji sidebar span-diffs only the canvas on Apple Terminal")
    func halfBlockCanvasBesideEmojiSidebarSpanDiffsWithoutEraseOrOverhangRepaint() {
        let width = 32
        let (bgCode, reset) = ("\u{1B}[48;5;16m", "\u{1B}[0m")
        let apple = FrameDiffWriter(program: .appleTerminal)

        let f1 = apple.buildOutputLines(
            buffer: FrameBuffer(lines: [
                "header row",
                "\u{1B}[38;5;46m▀▀▀▀▀▀▀▀▀▀▀▀\u{1B}[0m │ 🌻 ❤️  20",
            ]),
            terminalWidth: width, terminalHeight: 2, bgCode: bgCode, reset: reset)
        let term = MockTerminal()
        apple.writeContentDiff(
            newLines: f1, terminal: term, startRow: 1,
            terminalWidth: width, bgCode: bgCode, reset: reset)
        term.reset()

        // Only 2 half-block cells in the canvas change; the sidebar emoji (🌻 ❤️) is unchanged.
        let f2 = apple.buildOutputLines(
            buffer: FrameBuffer(lines: [
                "header row",
                "\u{1B}[38;5;46m▀▀▀▀\u{1B}[38;5;226m▀▀\u{1B}[38;5;46m▀▀▀▀▀▀\u{1B}[0m │ 🌻 ❤️  20",
            ]),
            terminalWidth: width, terminalHeight: 2, bgCode: bgCode, reset: reset)
        apple.writeContentDiff(
            newLines: f2, terminal: term, startRow: 1,
            terminalWidth: width, bgCode: bgCode, reset: reset)

        // Only row 1 changed; row 0 is NOT overhang-repainted because the emoji tail was untouched.
        #expect(apple.rowsWrittenInLastDiff == [1])
        // No ESC[2K, no ESC[K right-edge repaint, and no sidebar emoji re-emitted.
        #expect(!term.allOutput.contains("\u{1B}[2K"))
        #expect(!term.allOutput.contains("\u{1B}[K"))
        #expect(!term.allOutput.contains("🌻"))
        // Cursor jumps directly to column 5 (1-indexed) on row 2 for the 2-cell projectile span.
        #expect(term.allOutput.contains("\u{1B}[2;5H"))
    }
}
