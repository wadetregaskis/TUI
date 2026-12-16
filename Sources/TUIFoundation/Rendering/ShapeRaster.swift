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
/// The sampling is a scanline walk: for each row of sample points, the
/// polygons' edges that cross it are found, sorted, and the runs between them
/// that the rule says are inside are counted into the pixels they span. The
/// edges are sorted by their tops once, and a row looks only at the edges
/// begun above it and not yet ended, so its cost is the edges that cross it,
/// not every edge: a stroked line of a thousand points is some eight thousand
/// edges, nearly all of them a row or two tall. Plus the
/// samples inside, and nothing per sample outside a run.
///
/// A row of pixels crossed by the same upright edges as the row above, and no
/// others, is that row again, so it is copied rather than sampled: a
/// rectangle, or a path of them, costs its first row of pixels and a copy for
/// each of the rest.
struct ShapeCoverage: Equatable {
    /// The grid's width, in pixels.
    let width: Int
    /// The grid's height, in pixels.
    let height: Int
    /// Each pixel's covered sample count, row by row from the top.
    private(set) var counts: [UInt16]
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
        self.counts = [UInt16](repeating: 0, count: self.width * self.height)
        guard self.width > 0, self.height > 0 else { return }
        let edges = Self.edges(of: polygons).sorted { $0.top < $1.top }
        guard !edges.isEmpty else { return }
        let step = 1.0 / Double(self.samples)
        var crossings: [(x: Double, direction: Int)] = []
        crossings.reserveCapacity(16)
        // The edges that cross the row: `top <= y < bottom`, as every edge was
        // tested before. Rows run down, so an edge begun stays begun and one
        // ended stays ended. The crossings are found in another order than
        // before, and sorted; two at one x may swap, which changes no count, as
        // the run between them is empty and the winding past them their sum.
        var active: [Edge] = []
        var next = 0
        // What the active edges hold until one ends or another begins: the
        // nearest bottom among them, and how many lean. An upright edge crosses
        // every row at its top's x, so while no edge leans and none begins or
        // ends, each row of samples crosses where the one before did.
        var nearestBottom = Double.infinity
        var leaning = 0
        // Whether every row of samples of the last pixel row crossed the same
        // edges, all upright: then a pixel row that crosses them too, and only
        // them, counts what it did.
        var repeatable = false
        for row in 0..<self.height {
            let lastY = (Double((row + 1) * self.samples - 1) + 0.5) * step
            if repeatable, leaning == 0, nearestBottom > lastY, next == edges.count || edges[next].top > lastY {
                if !active.isEmpty { repeatRow(row) }
                continue
            }
            var changed = false
            for sampleRow in (row * self.samples)..<((row + 1) * self.samples) {
                let y = (Double(sampleRow) + 0.5) * step
                let (begun, held) = (next, active.count)
                while next < edges.count, edges[next].top <= y {
                    active.append(edges[next])
                    next += 1
                }
                nearestBottom = .infinity
                leaning = 0
                active.removeAll { edge in
                    guard y < edge.bottom else { return true }
                    nearestBottom = min(nearestBottom, edge.bottom)
                    if edge.slope != 0 { leaning += 1 }
                    return false
                }
                if sampleRow != row * self.samples, next != begun || active.count != held + next - begun { changed = true }
                if active.isEmpty, next == edges.count { return }
                crossings.removeAll(keepingCapacity: true)
                for edge in active { crossings.append((edge.x(at: y), edge.direction)) }
                guard crossings.count > 1 else { continue }
                crossings.sort { $0.x < $1.x }
                var winding = 0
                for index in 0..<(crossings.count - 1) {
                    winding += crossings[index].direction
                    let inside = evenOdd ? !winding.isMultiple(of: 2) : winding != 0
                    if inside {
                        fill(from: crossings[index].x, to: crossings[index + 1].x, row: row)
                    }
                }
            }
            repeatable = !changed
        }
    }

    /// Copies pixel row `row - 1`'s counts into row `row`.
    private mutating func repeatRow(_ row: Int) {
        let width = width
        counts.withUnsafeMutableBufferPointer { buffer in
            guard let start = buffer.baseAddress else { return }
            unsafe (start + row * width).update(from: start + (row - 1) * width, count: width)
        }
    }

    /// Counts the sample points of pixel row `row` whose x lies in
    /// `[start, end)` — at `(i + ½) / samples` across each pixel.
    private mutating func fill(from start: Double, to end: Double, row: Int) {
        // Samples `first..<last` are inside: part of the first pixel and of the
        // last, and every sample of each pixel between.
        let first = sampleIndex(atOrAfter: start)
        let last = sampleIndex(atOrAfter: end)
        guard first < last else { return }
        let base = row * width
        let (firstPixel, lastPixel) = (first / samples, (last - 1) / samples)
        guard firstPixel < lastPixel else {
            counts[base + firstPixel] += UInt16(last - first)
            return
        }
        counts[base + firstPixel] += UInt16((firstPixel + 1) * samples - first)
        let whole = UInt16(samples)
        counts.withUnsafeMutableBufferPointer { buffer in
            for pixel in (base + firstPixel + 1)..<(base + lastPixel) { unsafe buffer[pixel] += whole }
        }
        counts[base + lastPixel] += UInt16(last - lastPixel * samples)
    }

    /// The first sample index of a row at or after `x`, held to the row's
    /// `0…width × samples` while it is still a `Double`: a far-off point's
    /// crossing — a line to `.greatestFiniteMagnitude`, a shape scaled by
    /// `1e19` — lies past any `Int`, and converting it first trapped.
    private func sampleIndex(atOrAfter x: Double) -> Int {
        let limit = width * samples
        let index = (x * Double(samples) - 0.5).rounded(.up)
        guard index > 0 else { return 0 }
        return index < Double(limit) ? Int(index) : limit
    }

    /// One edge of a polygon, top to bottom, with which way it ran.
    private struct Edge {
        let top: Double
        let bottom: Double
        let x0: Double
        let slope: Double
        let direction: Int

        func x(at y: Double) -> Double { x0 + (y - top) * slope }
    }

    /// Every non-horizontal edge of `polygons`, each closed back to its start.
    private static func edges(of polygons: [[CGPoint]]) -> [Edge] {
        var edges: [Edge] = []
        for polygon in polygons where polygon.count > 2 {
            var previous = polygon[polygon.count - 1]
            for point in polygon {
                defer { previous = point }
                let (y0, y1) = (Double(previous.y), Double(point.y))
                guard y0 != y1, y0.isFinite, y1.isFinite, previous.x.isFinite, point.x.isFinite else { continue }
                let downward = y1 > y0
                let (top, bottom) = downward ? (previous, point) : (point, previous)
                // A slope too steep to hold is the steepest that is held: where
                // it is infinite, the crossing at the edge's own top would be
                // zero times infinity — not a number, which no clamp orders.
                let slope = Double(bottom.x - top.x) / Double(bottom.y - top.y)
                let held = slope.isFinite ? slope : slope > 0 ? Double.greatestFiniteMagnitude : -Double.greatestFiniteMagnitude
                edges.append(
                    Edge(
                        top: Double(top.y), bottom: Double(bottom.y), x0: Double(top.x), slope: held,
                        direction: downward ? 1 : -1))
            }
        }
        return edges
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
