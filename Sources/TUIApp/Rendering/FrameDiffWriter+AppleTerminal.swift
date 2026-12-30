//  🖥️ TUI — A Terminal UI framework for Swift
//  FrameDiffWriter+AppleTerminal.swift
//
//  Apple Terminal.app–specific diff workarounds (measured on 455.1,
//  macOS 15.8.5; see Documentation/Terminals/Terminal compatibility survey.md).
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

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
    /// `row`. Rows whose emoji sits in an unchanged suffix handled by
    /// ``ANSIRowCells/prefixDiff(replacing:with:width:mergingGapsUpTo:continuing:)``
    /// do not touch their emoji and are skipped.
    func collectAppleTerminalOverhangRows(
        changedRows: inout [Int],
        previousLines: [String],
        newLines: [String],
        terminalWidth: Int
    ) -> Set<Int> {
        guard isAppleTerminal, !previousLines.isEmpty else { return [] }
        var repaintRows: Set<Int> = []
        for row in changedRows where row > 0 && row < previousLines.count {
            guard Self.containsAppleColorEmoji(previousLines[row]) else { continue }
            if writesSpans, row < newLines.count,
                ANSIRowCells.sharesUnchangedTailAfter1CellPrefix(
                    previousLines[row], newLines[row], width: terminalWidth)
            {
                continue
            }
            repaintRows.insert(row - 1)
        }
        if previousLines.count > newLines.count, !newLines.isEmpty,
            Self.containsAppleColorEmoji(previousLines[newLines.count])
        {
            repaintRows.insert(newLines.count - 1)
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

    // Measured 2026-12-30 on Apple Terminal 455.1: 5/12 captures flashed with `ESC[2K`, 0/12 without.
    /// Removes the opening `ESC[2K` from a built full-width row when nothing
    /// visible precedes it and at least one visible byte follows it.
    ///
    /// Used on Apple Terminal when overwriting an existing row in place:
    /// Apple Terminal lacks synchronized output (mode 2026), so `ESC[2K`
    /// erases the entire row to the page background before the replacement
    /// cells stream across, flashing the remainder of the row black whenever
    /// a display refresh ticks mid-row. Empty lines
    /// (`bg + ESC[2K + reset`) have no visible cells after `ESC[2K` and keep
    /// their erase intact.
    static func withoutOpeningErase(_ line: String) -> String {
        unsafe line.withUTF8Buffer { unsafe stripOpeningEraseBytes($0, original: line) }
    }

    private static func stripOpeningEraseBytes(_ bytes: UnsafeBufferPointer<UInt8>, original line: String) -> String {
        let count = bytes.count
        var index = 0
        while index < count {
            guard (unsafe bytes[index]) == 0x1B, index + 1 < count, (unsafe bytes[index + 1]) == 0x5B else {
                return line
            }
            var cursor = index + 2
            while cursor < count, !(0x40...0x7E).contains(unsafe bytes[cursor]) { cursor += 1 }
            guard cursor < count else { return line }
            let finalByte = unsafe bytes[cursor]
            let end = cursor + 1
            if finalByte == 0x6D {  // 'm' (SGR)
                index = end
                continue
            }
            guard finalByte == 0x4B, cursor == index + 3, (unsafe bytes[index + 2]) == 0x32,
                unsafe hasVisibleByte(in: bytes, from: end), let base = bytes.baseAddress
            else { return line }
            let prefixCount = index
            let suffixCount = count - end
            return String(unsafeUninitializedCapacity: prefixCount + suffixCount) { buffer in
                guard let dest = buffer.baseAddress else { return 0 }
                unsafe dest.initialize(from: base, count: prefixCount)
                unsafe (dest + prefixCount).initialize(from: base + end, count: suffixCount)
                return prefixCount + suffixCount
            }
        }
        return line
    }

    private static func hasVisibleByte(in bytes: UnsafeBufferPointer<UInt8>, from start: Int) -> Bool {
        var index = start
        while index < bytes.count {
            let byte = unsafe bytes[index]
            if byte == 0x1B, index + 1 < bytes.count, (unsafe bytes[index + 1]) == 0x5B {
                index += 2
                while index < bytes.count, !(0x40...0x7E).contains(unsafe bytes[index]) { index += 1 }
                if index < bytes.count { index += 1 }
            } else if byte >= 0x20 {
                return true
            } else {
                index += 1
            }
        }
        return false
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
