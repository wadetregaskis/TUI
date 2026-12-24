//  🖥️ TUI — A Terminal UI framework for Swift
//  CanvasPictureHolesTests.swift
//
//  A canvas's picture hands its clear cells back to what is behind it by
//  writing its rows with a blank hole for each run of them. The buffer must be
//  the one laying every hole over the rows gave: that laying is kept here as
//  the oracle.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation

@MainActor
@Suite("Canvas picture holes: what laying every hole gave")
struct CanvasPictureHolesTests {
    @Test("Random clear cells over a picture's rows punch the holes laying each gave", arguments: 0..<4)
    func holesMatchLayingEach(batch: Int) {
        var random = ScanRandom(seed: 0x401E_5000 + UInt64(batch))
        for _ in 0..<30 {
            let (columns, rows) = (1 + Int(random.next() % 30), 1 + Int(random.next() % 8))
            // One picture's row, named by its colour alone or by its placement
            // too; or two pictures side by side, which isn't a row a canvas has.
            var lines = KittyGraphics.placeholderRows(
                id: 0x0A_0B0C, columns: columns, rows: rows, placement: random.next().isMultiple(of: 2) ? nil : 2)
            if columns > 1, random.next().isMultiple(of: 4) {
                let left = 1 + Int(random.next() % UInt64(columns - 1))
                lines = zip(
                    KittyGraphics.placeholderRows(id: 7, columns: left, rows: rows),
                    KittyGraphics.placeholderRows(id: 9, columns: columns - left, rows: rows)
                ).map { $0 + $1 }
            }
            // Rows all clear, none clear, and between.
            let density = [0, 1, 2, 4, 8][Int(random.next() % 5)]
            let clear = (0..<(columns * rows)).map { index in
                let row = index / columns
                return row.isMultiple(of: 3) ? true : density > 0 && !random.next().isMultiple(of: UInt64(density + 1))
            }
            let punched = FrameBuffer(picture: lines, punchingClear: clear, columns: columns)
            let laid = Self.layingEachHole(lines, clear: clear, columns: columns)
            // Cell by cell: the rows are written without the no-op resets a
            // composite frames a laid row in.
            #expect(Self.cells(punched) == Self.cells(laid), "\(columns) × \(rows)")
            #expect(punched.opacityRegions == laid.opacityRegions, "\(columns) × \(rows)")
            #expect(punched.width == laid.width)
        }
    }

    /// Each line's cells: the character and style each shows.
    private static func cells(_ buffer: FrameBuffer) -> [[String]] {
        buffer.lines.map { line in
            ScreenSelection.styledCells(of: line).map { "\($0.character.map(String.init) ?? "·")\($0.style)" }
        }
    }

    /// The picture as it was punched before its rows were written with their
    /// holes: every run of clear cells laid as a row overlay.
    private static func layingEachHole(_ lines: [String], clear: [Bool], columns: Int) -> FrameBuffer {
        var holes: [FrameBuffer.RowOverlay] = []
        for row in lines.indices {
            var column = 0
            while column < columns {
                guard clear[row * columns + column] else {
                    column += 1
                    continue
                }
                var end = column + 1
                while end < columns, clear[row * columns + end] { end += 1 }
                let hole = ShapeCells(width: end - column, height: 1).buffer()
                holes.append(
                    FrameBuffer.RowOverlay(
                        row: row, column: column, line: hole.lines[0], width: end - column,
                        opacityRegions: hole.opacityRegions))
                column = end
            }
        }
        var buffer = FrameBuffer(
            lines: lines, width: columns, uniformWidth: true, lineWidths: Array(repeating: columns, count: lines.count))
        buffer.composite(rowOverlays: holes)
        return buffer
    }
}
