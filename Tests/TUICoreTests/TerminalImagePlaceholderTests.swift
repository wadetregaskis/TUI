//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalImagePlaceholderTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore

/// U+10EEEE sits inside the Plane-16 Private Use Area, which this framework
/// treats as SF Symbols — painted two cells, advanced one, compensated with
/// `ECH` + glyph + `CUF`. The placeholder is not a glyph and must escape all
/// of that.
///
/// The failure this pins is deliberately unlike a crash: an image drawn one
/// cell further right on every column looks like a picture in a slightly wrong
/// place, which is why every arm is asserted separately rather than through
/// one end-to-end render.
@Suite("The image placeholder is one ordinary cell")
struct TerminalImagePlaceholderWidthTests {

    /// The codepoint, spelled once so a typo in the tests cannot agree with a
    /// typo in the source.
    static let placeholder: Character = "\u{10EEEE}"

    /// An SF Symbol, for the arm that must NOT change.
    static let symbol: Character = "\u{100001}"

    @Test("One cell, where an SF Symbol claims two")
    func widthIsOne() {
        #expect(Self.placeholder.terminalWidth == 1)
        #expect(Self.symbol.terminalWidth == 2, "the general Plane-16 rule still stands")
    }

    /// Row and column ride in combining diacritics, so a real placeholder cell
    /// is never a lone scalar — and a cluster is measured by its own path.
    @Test("Still one cell carrying its row and column")
    func clusterWithDiacriticsIsOne() {
        let cell = "\u{10EEEE}\u{0305}\u{030D}"
        #expect(cell.strippedLength == 1)
        // A whole row of them measures its cell count, which is what every
        // layout, pad and clip decision in the framework will ask.
        let row = String(repeating: cell, count: 12)
        #expect(row.strippedLength == 12)
    }

    @Test("Every host advances it by one, so nothing is owed")
    func noHostOwesCompensation() {
        let placeholder = Self.placeholder
        #expect(placeholder.terminalAppCursorAdvance == 1)
        #expect(placeholder.iTerm2CursorAdvance == 1)
        #expect(placeholder.ghosttyCursorAdvance == 1)
        #expect(placeholder.warpCursorAdvance == 1)
        #expect(placeholder.tmuxCursorAdvance == 1)
        // Each equals the claim, which is the property that matters: a
        // compensation is emitted for the DIFFERENCE, so agreeing means the
        // walks leave these cells alone.
        for advance in [
            placeholder.terminalAppCursorAdvance, placeholder.iTerm2CursorAdvance,
            placeholder.ghosttyCursorAdvance, placeholder.warpCursorAdvance,
            placeholder.tmuxCursorAdvance,
        ] {
            #expect(advance == placeholder.terminalWidth)
        }
    }

    @Test("A picture's cells pass every host's walk as they are, beside a symbol the walk compensates")
    func pictureCellsPassEveryWalk() {
        let cells = KittyGraphics.placeholderRows(id: 7, columns: 3, rows: 1)[0]
        let symbol = String(Self.symbol)
        // Each walk taken apart: its compensation of the symbol is all it changes.
        let walks: [(String) -> String] = [
            { $0.withITerm2CursorCompensation() }, { $0.withGhosttyCursorCompensation() },
            { $0.withWarpCursorCompensation() }, { $0.withGnomeTerminalCursorCompensation() },
            { $0.withXtermJSCursorCompensation() }, { $0.withWindowsTerminalCursorCompensation() },
            { $0.withWindowsConsoleCursorCompensation() }, { $0.withTmuxCursorCompensation(widensVariationSelectors: true) },
        ]
        for walk in walks {
            #expect(walk(cells + "ab" + symbol + cells) == cells + "ab" + walk(symbol) + cells)
            // A cell followed by a mark not its own is the walk's to measure as one cluster, as before.
            #expect(walk("\u{10EEEE}\u{0305}\u{030D}\u{0301}x") == "\u{10EEEE}\u{0305}\u{030D}\u{0301}x")
        }
    }

    @Test("The SF Symbol under-advance is untouched")
    func symbolStillUnderAdvances() {
        let symbol = Self.symbol
        #expect(symbol.terminalAppCursorAdvance == 1)
        #expect(symbol.iTerm2CursorAdvance == 1)
        #expect(symbol.ghosttyCursorAdvance == 1)
        #expect(symbol.warpCursorAdvance == 1)
        #expect(symbol.tmuxCursorAdvance == 1)
        #expect(symbol.terminalWidth == 2, "…against a claim of two, which is the defect")
    }

    /// The switch-driven model an unmeasured terminal is explored with has to
    /// agree with the five measured ones, or a custom quirk set would
    /// compensate a cell the real hosts do not.
    @Test("The quirk switch exempts it too")
    func quirkSwitchExemptsIt() {
        let quirks = TerminalQuirks(planeSixteenPUA: true)
        #expect(quirks.cursorAdvance(of: Self.placeholder) == 1)
        #expect(quirks.cursorAdvance(of: Self.symbol) == 1)
        #expect(TerminalQuirks().cursorAdvance(of: Self.placeholder) == 1)
    }

    /// The end-to-end arm: what the writer actually emits. A compensated
    /// Plane-16 glyph comes out as `ECH` + glyph + `CUF`; a placeholder row
    /// must come out unchanged.
    @Test("The compensation walks pass a placeholder row through")
    func walksLeaveTheRowAlone() {
        let row = String(repeating: "\u{10EEEE}\u{0305}\u{030D}", count: 4)
        #expect(row.withTerminalAppCursorCompensation() == row)
        #expect(row.withITerm2CursorCompensation() == row)
        #expect(row.withGhosttyCursorCompensation() == row)
        #expect(row.withWarpCursorCompensation() == row)
        #expect(row.withTmuxCursorCompensation() == row)
        // The same walk over an SF Symbol still rewrites it, so the test above
        // is measuring the exemption rather than a walk that does nothing.
        #expect(String(Self.symbol).withTerminalAppCursorCompensation() != String(Self.symbol))
    }

    /// Hazard 2 of `Documentation/Images and terminal graphics/Terminal graphics protocols.md`, now that every
    /// cell names itself: a picture cell (the placeholder and its three marks)
    /// is diffed as one cell, and a span writes it whole, wherever it lands.
    /// Anything shorter, the run-length form above all, still declines: such a
    /// cell means "the one after the last", which a span written after a
    /// cursor jump cannot honour.
    @Test("An image row's cells are diffed whole, and only the full cell")
    func imageRowCellsAreDiffedWhole() {
        #expect(ANSIRowCells(decomposing: KittyGraphics.placeholderRows(id: 7, columns: 4, rows: 1)[0], width: 4) != nil)
        // Two marks (no high byte), one, or none: the run-length forms.
        #expect(ANSIRowCells(decomposing: String(repeating: "\u{10EEEE}\u{0305}\u{030D}", count: 4), width: 4) == nil)
        #expect(ANSIRowCells(decomposing: String(repeating: "\u{10EEEE}\u{0305}", count: 4), width: 4) == nil)
        #expect(ANSIRowCells(decomposing: String(repeating: "\u{10EEEE}", count: 4), width: 4) == nil)
        // Another combining mark after the placeholder is no picture cell either.
        #expect(ANSIRowCells(decomposing: String(repeating: "\u{10EEEE}\u{0305}\u{030D}\u{0301}", count: 4), width: 4) == nil)
    }

    /// A board in tiles: four images side by side on a row, 4 cells each. One
    /// tile is sent again under a new id; only its cells are written, and each
    /// with the marks that say which cell of its image it is.
    @Test("A changed tile rewrites its own cells and no others")
    func changedTileWritesItsCells() {
        func row(_ ids: [KittyGraphics.ImageID]) -> String {
            ids.map { KittyGraphics.placeholderRows(id: $0, columns: 4, rows: 2)[1] }.joined()
        }
        let before = row([11, 12, 13, 14])
        let after = row([11, 12, 23, 14])
        guard case .spans(let spans) = after.ansiCellDiff(replacing: before, width: 16, mergingGapsUpTo: 2) else {
            Issue.record("a picture row should be diffed into spans")
            return
        }
        #expect(spans.map(\.column) == [8])
        // Its four cells whole: the new id, and each cell's placeholder and three marks, as the tile spells them.
        let tile = KittyGraphics.placeholderRows(id: 23, columns: 4, rows: 2)[1]
        #expect(spans[0].content.contains("38;2;0;0;23m"))
        #expect(Array(spans[0].content.unicodeScalars.filter { $0.value > 0x7F })
            == Array(tile.unicodeScalars.filter { $0.value > 0x7F }))

        // The same images a row up: every cell names another place in its image, so every cell is written. Two
        // blank cells after them: a picture's cell in the column before the last has its row written whole.
        let upper = [11, 12, 13, 14].map { KittyGraphics.placeholderRows(id: $0, columns: 4, rows: 2)[0] }.joined()
        guard case .spans(let all) = (upper + "  ").ansiCellDiff(replacing: before + "  ", width: 18, mergingGapsUpTo: 2) else {
            Issue.record("a row of the same images, a row up in each, should be written as spans")
            return
        }
        #expect(all.map(\.column) == [0])
        #expect(all[0].content.unicodeScalars.filter { $0 == .terminalImagePlaceholder }.count == 16)
    }

    // Ghostty 1.3.1 and 1.4.0, read: `print` in src/terminal/Terminal.zig. See the survey, "A picture's cell beside
    // the last column".
    /// A chart that ends a cell short of the terminal's right edge, a blank cell after it. Written in a span, its
    /// last cell leaves the cursor on the last column, and with autowrap off Ghostty gives that cell's marks to
    /// whatever the last column holds. So a span never writes a picture's cell in the column before the last: the
    /// row is written whole, after its erase.
    @Test("A picture's cell in the column before the last is written with its whole row")
    func cellBesideTheLastColumnDeclines() {
        func row(_ id: KittyGraphics.ImageID, padding: Int) -> String {
            KittyGraphics.placeholderRows(id: id, columns: 6, rows: 1)[0] + String(repeating: " ", count: padding)
        }
        func isWholeLine(_ diff: ANSICellDiff) -> Bool {
            if case .wholeLine = diff { true } else { false }
        }
        #expect(isWholeLine(row(22, padding: 1).ansiCellDiff(replacing: row(21, padding: 1), width: 7, mergingGapsUpTo: 2)))
        // Flush with the edge, the same cell is followed by the last column's own.
        #expect(isWholeLine(row(22, padding: 0).ansiCellDiff(replacing: row(21, padding: 0), width: 6, mergingGapsUpTo: 2)))

        // A cell further in is written alone, as before.
        guard case .spans(let spans) = row(22, padding: 2).ansiCellDiff(replacing: row(21, padding: 2), width: 8, mergingGapsUpTo: 2)
        else {
            Issue.record("a picture two cells from the edge should be diffed into spans")
            return
        }
        #expect(spans.map(\.column) == [0] && spans[0].cellCount == 6)

        // And so is the rest of the row, where that cell is not among what is written.
        let unchanged = ("x" + row(21, padding: 1)).ansiCellDiff(replacing: "y" + row(21, padding: 1), width: 8, mergingGapsUpTo: 2)
        guard case .spans(let text) = unchanged else {
            Issue.record("a row whose picture did not change should be diffed into spans")
            return
        }
        #expect(text.map(\.column) == [0] && text[0].cellCount == 1)
    }

    @Test("Declining the row leaves the styling in force as it was")
    func decliningKeepsTheStylingInForce() throws {
        func cells(_ id: KittyGraphics.ImageID) throws -> ANSIRowCells {
            try #require(ANSIRowCells(decomposing: KittyGraphics.placeholderRows(id: id, columns: 6, rows: 1)[0] + " ", width: 7))
        }
        var emitted: SGRState? = SGRState()
        let diff = try cells(22).diff(replacing: cells(21), mergingGapsUpTo: 2, continuing: &emitted)
        guard case .wholeLine = diff else {
            Issue.record("the row should be declined")
            return
        }
        // Nothing was written, so nothing changed: the writer closes whatever is in force before a whole row.
        #expect(emitted == SGRState())
    }
}
