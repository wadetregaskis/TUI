//  🖥️ TUI — A Terminal UI framework for Swift
//  ModalVeilPictureRunTests.swift
//
//  Verifies that `veiledAsBackdrop` batches consecutive placeholder cells of
//  one picture into a single derived-copy lookup and SGR prefix per row run
//  while preserving every cell's derived image ID, row, and column.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUIStyling
@testable import TUITestSupport

private struct SolidPictureSignature: ImageStoreSignature {
    let tag: Int
    var storeBucket: Int { tag }
}

@MainActor
@Suite("Modal veil picture row runs", .drawsInTruecolor)
struct ModalVeilPictureRunTests {
    @Test("Veiling a 40x4 picture queries store.derived once per row run and preserves all 160 cells")
    func batchesPictureCellsPerRowRun() throws {
        let store = TerminalImageStore()
        let pixels = [UInt8](repeating: 0xCC, count: 80 * 8 * 4)
        let rows = try #require(
            store.placeholderRows(
                token: "board", signature: SolidPictureSignature(tag: 1),
                columns: 40, rows: 4, tiles: false,
                pixels: { (pixels, .rgba, 80, 8) }))
        let buffer = FrameBuffer(lines: rows, width: 40)
        let palette = SystemPalette(.amber)

        let beforeQuestions = store.copyQuestions
        let veiled = buffer.veiledAsBackdrop(
            by: palette.overlayBackground, surface: palette.background, palette: palette, images: store)
        let asked = store.copyQuestions - beforeQuestions

        // First frame: 4 row-run lookups + 1 initial copy creation = 5 (vs 161 unbatched).
        #expect(asked == 5)
        let secondBefore = store.copyQuestions
        _ = buffer.veiledAsBackdrop(
            by: palette.overlayBackground, surface: palette.background, palette: palette, images: store)
        // Steady state: 4 lookups for 160 cells (one per row run, 40x fewer).
        #expect(store.copyQuestions - secondBefore == 4)

        // Every cell on every row resolves to the same derived copy ID with its
        // original (row, column) intact.
        var derivedID: KittyGraphics.ImageID?
        for (rowIndex, line) in veiled.lines.enumerated() {
            var state = SGRState()
            var seenCells = 0
            line.forEachANSISegment { segment in
                switch segment {
                case .ansi(let sequence, _):
                    state.apply(sequence)
                case .visible(let character):
                    if case .rgb(let r, let g, let b)? = state.foregroundColour,
                        let cell = KittyGraphics.placeholderCell(character, foreground: (r, g, b))
                    {
                        if let expected = derivedID {
                            #expect(cell.id == expected)
                        } else {
                            derivedID = cell.id
                        }
                        #expect(cell.row == rowIndex)
                        #expect(cell.column == seenCells)
                        seenCells += 1
                    }
                }
                return true
            }
            #expect(seenCells == 40)
        }
        #expect(derivedID != nil)
    }

    @Test("Interleaved text and two adjacent pictures on one row preserve both copies and veiled text")
    func interleavedTextAndTwoPictures() throws {
        let store = TerminalImageStore()
        let red = [UInt8](repeating: 0xEE, count: 8 * 2 * 4)
        let blue = [UInt8](repeating: 0x44, count: 8 * 2 * 4)
        let leftRows = try #require(
            store.placeholderRows(
                token: "left", signature: SolidPictureSignature(tag: 10),
                columns: 4, rows: 1, tiles: false,
                pixels: { (red, .rgba, 8, 2) }))
        let rightRows = try #require(
            store.placeholderRows(
                token: "right", signature: SolidPictureSignature(tag: 20),
                columns: 4, rows: 1, tiles: false,
                pixels: { (blue, .rgba, 8, 2) }))
        let combined = leftRows[0] + " hi " + rightRows[0]
        let buffer = FrameBuffer(lines: [combined], width: 12)
        let palette = SystemPalette(.amber)

        let beforeQuestions = store.copyQuestions
        let veiled = buffer.veiledAsBackdrop(
            by: palette.overlayBackground, surface: palette.background, palette: palette, images: store)
        // First frame: 2 run lookups + 2 initial copy creations = 4.
        #expect(store.copyQuestions - beforeQuestions == 4)
        let secondBefore = store.copyQuestions
        _ = buffer.veiledAsBackdrop(
            by: palette.overlayBackground, surface: palette.background, palette: palette, images: store)
        #expect(store.copyQuestions - secondBefore == 2)
        #expect(veiled.lines[0].stripped.contains(" hi "))
    }
}
