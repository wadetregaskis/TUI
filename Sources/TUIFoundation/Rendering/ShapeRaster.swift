//  🖥️ TUI — A Terminal UI framework for Swift
//  ShapeRaster.swift
//
//  What a shape covers, pixel by pixel: polygons in, coverage out. Pure
//  arithmetic, so a shape's coverage is the same on every terminal.
//
//  Created by Wade Tregaskis
//  License: MIT

#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

// MARK: - Coverage

// See Documentation/Colour and styling/Opacity as composition.md. H-86, LEAF-8.
/// How much of each pixel of a grid a set of polygons covers — the half of
/// drawing a shape that knows nothing about cells or colours.
///
/// A pixel is sampled at a regular `samples × samples` lattice of points, and
/// its coverage is the share of those points inside the polygons by the fill
/// rule. That share is what the cell renderer turns into alpha
/// (`ShapeCells`), and the compositor resolves alpha against what is behind:
/// antialiasing, done by the machinery `.opacity(_:)` already uses.
///
/// The sampling is a scanline walk (``CoverageScan``), whose rows are kept
/// here, a count a pixel, for a reader that asks for pixels in its own order.
struct ShapeCoverage: Equatable {
    /// The grid's width, in pixels.
    let width: Int
    /// The grid's height, in pixels.
    let height: Int
    /// Each pixel's covered sample count, row by row from the top.
    let counts: [UInt16]
    /// The sample points along each side of a pixel.
    let samples: Int

    /// The share of `pixel` covered, `0…1`.
    func coverage(x: Int, y: Int) -> Double {
        guard x >= 0, y >= 0, x < width, y < height else { return 0 }
        return Double(counts[y * width + x]) / Double(samples * samples)
    }

    /// The polygons' coverage of a `width` × `height` grid of unit pixels.
    ///
    /// - Parameters:
    ///   - polygons: The polygons, in pixel coordinates — each implicitly
    ///     closed.
    ///   - evenOdd: Whether a point is inside by the even-odd rule rather than
    ///     the non-zero winding rule.
    ///   - width: The grid's width.
    ///   - height: The grid's height.
    ///   - samples: The sample points along each side of a pixel.
    init(polygons: [[CGPoint]], evenOdd: Bool, width: Int, height: Int, samples: Int = 4) {
        self.width = max(0, width)
        self.height = max(0, height)
        self.samples = max(1, samples)
        let (across, down, samples) = (self.width, self.height, self.samples)
        var counts = [UInt16](repeating: 0, count: across * down)
        counts.withUnsafeMutableBufferPointer { counts in
            CoverageScan.rows(of: polygons, evenOdd: evenOdd, width: across, height: down, samples: samples) { row, runs in
                for run in runs {
                    let pixels = (row * across + run.pixels.lowerBound)..<(row * across + run.pixels.upperBound)
                    unsafe counts[pixels].update(repeating: UInt16(run.count))
                }
            }
        }
        self.counts = counts
    }
}

// MARK: - A shape's coverage of whole cells

extension ShapeCoverage {
    /// How much of each whole cell of `frame` `shape` covers — what a clip
    /// keeps by, and where a shape behind a view draws only part of a cell.
    init(cellsOf shape: any Shape, evenOdd: Bool, frame: ShapeFrame) {
        let aspect = CGFloat(frame.aspect)
        let polygons = shape.path(in: frame.rect).contours(tolerance: 0.05).map {
            $0.points.map { CGPoint(x: $0.x, y: $0.y / aspect) }
        }
        self.init(polygons: polygons, evenOdd: evenOdd, width: frame.columns, height: frame.rows)
    }

    /// The runs of columns of pixel row `row` whose coverage `matches`.
    func runs(row: Int, where matches: (Double) -> Bool) -> [Range<Int>] {
        var runs: [Range<Int>] = []
        var start: Int?
        for column in 0...width {
            let inside = column < width && matches(coverage(x: column, y: row))
            if inside, start == nil { start = column }
            if !inside, let begun = start {
                runs.append(begun..<column)
                start = nil
            }
        }
        return runs
    }
}
