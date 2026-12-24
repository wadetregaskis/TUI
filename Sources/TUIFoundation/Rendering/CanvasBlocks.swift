//  🖥️ TUI — A Terminal UI framework for Swift
//  CanvasBlocks.swift
//
//  A bitmap laid square on a canvas's pixels, each of its own a block of them.
//
//  Created by Wade Tregaskis
//  License: MIT

#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// A bitmap as a canvas's pixels see it where nothing turns it: which of its
/// columns each column of them shows, and which of its rows each row.
///
/// A sprite of 16 × 16 drawn 64 × 68 has 4,352 pixels, and only 132 answers.
struct CanvasBlocks {
    /// The bitmap, row by row from the top.
    private var colours: [CanvasRGBA]
    private let width: Int
    /// The first pixel of the canvas there is an answer for.
    private let origin: (x: Int, y: Int)
    /// The bitmap's column under each column of pixels from `origin`.
    private let columns: [Int]
    /// How far on from each column of pixels, itself included, the next of the
    /// bitmap's columns begins, or the last ends.
    private let spans: [Int]
    /// Where in `colours` the row under each row of pixels begins.
    private let rows: [Int]

    /// `colours`, `width` to a row, over the pixels `x` × `y`, or `nil` where
    /// `device` turns or shears it, and so a pixel's column depends on its row.
    ///
    /// - Parameters:
    ///   - place: The bitmap's column and row under a pixel of the canvas.
    ///   - device: What takes the bitmap's rectangle to pixels.
    init?(
        _ colours: [CanvasRGBA], width: Int, x: Range<Int>, y: Range<Int>, device: CGAffineTransform,
        place: (_ x: Int, _ y: Int) -> (column: Int, row: Int)
    ) {
        guard device.b == 0, device.c == 0, !x.isEmpty, !y.isEmpty else { return nil }
        self.colours = colours
        self.width = width
        origin = (x.lowerBound, y.lowerBound)
        columns = x.map { place($0, y.lowerBound).column }
        rows = y.map { place(x.lowerBound, $0).row * width }
        var spans = [Int](repeating: 1, count: columns.count)
        for index in columns.indices.dropLast().reversed() where columns[index] == columns[index + 1] {
            spans[index] = spans[index + 1] + 1
        }
        self.spans = spans
    }

    /// The colour at (`x`, `y`), or the nearest pixel's there is an answer for.
    func colour(_ x: Int, _ y: Int) -> CanvasRGBA {
        let down = max(0, min(rows.count - 1, y - origin.y))
        let across = max(0, min(columns.count - 1, x - origin.x))
        return colours[rows[down] + columns[across]]
    }

    /// These blocks with each colour of the bitmap through `transform`, or `nil`
    /// where it has more pixels than it covers, most of them never seen.
    func mapped(_ transform: (CanvasRGBA) -> CanvasRGBA) -> Self? {
        guard colours.count <= columns.count * rows.count else { return nil }
        var mapped = self
        mapped.colours = colours.map(transform)
        return mapped
    }

    /// Hands `body` the pixels `xs` of row `y`, those of one colour together,
    /// left to right. Each has an answer.
    @inline(__always)
    func runs(of xs: Range<Int>, y: Int, _ body: (_ pixels: Range<Int>, _ colour: CanvasRGBA) -> Void) {
        let row = rows[y - origin.y]
        var index = xs.lowerBound - origin.x
        let end = xs.upperBound - origin.x
        while index < end {
            let first = index
            let colour = colours[row + columns[index]]
            repeat { index += spans[index] } while index < end && colours[row + columns[index]] == colour
            body((origin.x + first)..<(origin.x + min(index, end)), colour)
        }
    }
}
