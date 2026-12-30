//  🖥️ TUI — A Terminal UI framework for Swift
//  FrameDiffWriter+AppleTerminal.swift
//
//  Apple Terminal.app–specific diff workarounds (measured on 455.1,
//  macOS 15.8.5; see Documentation/Terminals/Terminal compatibility survey.md).
//
//  Created by LAYERED.work
//  License: MIT

import TUICore

extension FrameDiffWriter {
    /// Whether `line` contains any glyph that Apple Terminal renders from Apple
    /// Color Emoji (``Character/drawsInItsOwnColours``). Used to identify rows
    /// whose erasure can leave a 1-pixel vertical overhang stranded in the
    /// bottom pixel row of `row - 1` on Apple Terminal.
    static func containsAppleColorEmoji(_ line: String) -> Bool {
        guard line.utf8.contains(where: { $0 >= 0x80 }) else { return false }
        return line.contains(where: \.drawsInItsOwnColours)
    }

    /// Computes the set of `row - 1` indices that must be repainted whole on
    /// Apple Terminal to clear any 1-pixel upward Apple Color Emoji overhang
    /// left by a changed or erased `row`, merging any missing indices into
    /// `changedRows` in ascending order so each `row - 1` is painted before
    /// `row`.
    func collectAppleTerminalOverhangRows(
        changedRows: inout [Int],
        previousLines: [String],
        newLineCount: Int
    ) -> Set<Int> {
        guard isAppleTerminal, !previousLines.isEmpty else { return [] }
        var repaintRows: Set<Int> = []
        for row in changedRows where row > 0 && row < previousLines.count {
            if Self.containsAppleColorEmoji(previousLines[row]) {
                repaintRows.insert(row - 1)
            }
        }
        if previousLines.count > newLineCount, !previousLines.isEmpty, newLineCount > 0,
            Self.containsAppleColorEmoji(previousLines[newLineCount])
        {
            repaintRows.insert(newLineCount - 1)
        }
        if !repaintRows.isEmpty {
            let added = repaintRows.subtracting(changedRows)
            if !added.isEmpty {
                changedRows.append(contentsOf: added)
                changedRows.sort()
            }
        }
        return repaintRows
    }

    /// Workaround for a Terminal.app rendering quirk: when a skin-tone-
    /// modified emoji (e.g. 🤙🏽 = U+1F919 U+1F3FD) appears on a line that
    /// fills to the terminal's right edge, Terminal.app leaves the last 2
    /// cells of that row at the default terminal background. They cannot be
    /// repainted by normal in-line output (the emoji apparently consumes 2
    /// phantom cells of line budget that `strippedLength` doesn't track,
    /// causing the line to wrap and the cursor to end up on the next row).
    ///
    /// The fix is to reposition the cursor by absolute (row, column) and
    /// emit `ESC[K` with the background colour active. Only applied to rows
    /// that were actually written this frame — it's only 2 cells of overdraw
    /// per changed row.
    func repaintRightEdge(
        changedRows: [Int],
        in lines: [String],
        terminal: any TerminalProtocol,
        startRow: Int,
        terminalWidth: Int,
        bgCode: String,
        reset: String
    ) {
        // The right-edge phantom-cell repaint is a Terminal.app-only workaround;
        // on every other terminal the main pass already paints the edge.
        guard isAppleTerminal, terminalWidth > 1 else { return }
        // Terminal.app leaves the rightmost 2 cells of a row at the default
        // terminal background whenever the row contains an emoji whose glyph
        // width and cursor advance disagree — VS-16 pictographic emoji
        // (under-advance), or a Fitzpatrick skin-tone cluster whose modifier
        // survived ``withTerminalAppCursorCompensation`` (i.e. it was the
        // last visible character on the line).  ``containsTerminalAppCursorAdvanceQuirk``
        // identifies those rows; everything else has its right edge painted
        // correctly by the main pass.  A blanket repaint would be destructive
        // at narrower widths where a wide character (CJK, 🥳, etc.) straddles
        // the boundary — erasing the last 2 cells would destroy its right half.
        //
        // Two passes so borders and right-aligned text from the view system
        // are not permanently destroyed:
        //   1. ESC[K to erase the cells (with the bg colour active so they
        //      land on the app's background if step 2 fails).
        //   2. Re-write the actual content that belongs there using the
        //      accumulated SGR context so colours and styles are correct.
        let repaintCol = terminalWidth - 1  // 1-indexed; covers last 2 cells
        let splitAt    = terminalWidth - 2  // visible-cell offset of repaintCol

        for row in changedRows where row < lines.count {
            guard lines[row].containsTerminalAppCursorAdvanceQuirk else { continue }

            // Pass 1: erase with bg to unlock any phantom cells. The chain is
            // closed first — `bgCode` sets a background and clears nothing,
            // and the pass that just ended leaves its last cell's attributes
            // in force (spans never close), so a reverse or an underline
            // carried in would be what the erase painted the two cells with.
            moveCursor(on: terminal, toRow: startRow + row, column: repaintCol)
            if terminalStyle?.isDefault != true { terminal.write(reset) }
            terminal.write(bgCode + "\u{1B}[K" + reset)

            // Pass 2: re-write the correct content now that the cells are unlocked.
            // Use ansiSGRContextAndCleanSuffix (not ansiSGRContextAndSuffix) so that
            // any CUF sequences injected by withTerminalAppCursorCompensation are
            // stripped from the suffix — writing a CUF at repaintCol would push the
            // cursor past the terminal edge, wrapping subsequent characters to the
            // next row and causing content to appear in the wrong place.
            if let suffix = lines[row].ansiSGRContextAndCleanSuffix(from: splitAt) {
                moveCursor(on: terminal, toRow: startRow + row, column: repaintCol)
                terminal.write(suffix)
            }
            // Sequences this writer did not model: the row's own SGR context,
            // replayed. What the terminal is wearing afterwards is no longer
            // something ``terminalStyle`` can claim to know.
            terminalStyle = nil
        }
    }
}
