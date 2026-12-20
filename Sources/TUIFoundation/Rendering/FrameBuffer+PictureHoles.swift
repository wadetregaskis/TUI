//  🖥️ TUI — A Terminal UI framework for Swift
//  FrameBuffer+PictureHoles.swift
//
//  A canvas's picture with its clear cells handed back to what is behind it.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

extension FrameBuffer {
    // Profiled (remora's flame graph as a picture): one composite a hole read
    // and rewrote the hole's row, for each gap between two bars. And (Stress's
    // pixel-sparse, a mostly clear canvas, debug): laying a hole the width of
    // the canvas over each clear row took 1,112 of 4,284 samples.
    /// A picture's cells, `lines` of `columns` each, with those `clear` marks,
    /// row by row, made blank and handed back to what is behind: a picture's
    /// cell hides any glyph beneath it, however clear its pixels.
    ///
    /// Laid as one composite a hole would lay each, a row's line read once for
    /// all its holes (``composite(rowOverlays:)``): a row of a flame graph has a
    /// hole between every two bars, and one composite each read the whole row
    /// again for every one of them. A row clear from end to end is the hole
    /// itself, with nothing of the picture's line to keep, so it is not laid at
    /// all: on a mostly clear canvas that is most of its rows.
    init(picture lines: [String], punchingClear clear: [Bool], columns: Int) {
        var lines = lines
        var holes: [RowOverlay] = []
        // Every hole's claims, in the order laying each would add them.
        var claims: [OpacityRegion] = []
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
                claims += hole.opacityRegions.map { $0.shifted(byX: column, y: row) }
                if column == 0, end == columns {
                    lines[row] = hole.lines[0]
                } else {
                    holes.append(
                        RowOverlay(
                            row: row, column: column, line: hole.lines[0], width: end - column,
                            opacityRegions: hole.opacityRegions))
                }
                column = end
            }
        }
        self.init(lines: lines, width: columns, uniformWidth: true, lineWidths: Array(repeating: columns, count: lines.count))
        composite(rowOverlays: holes)
        opacityRegions = claims
    }
}
