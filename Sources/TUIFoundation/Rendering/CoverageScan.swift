//  🖥️ TUI — A Terminal UI framework for Swift
//  CoverageScan.swift
//
//  The walk that finds what polygons cover of a grid of pixels, a row at a
//  time and as runs of equally covered pixels: what a canvas paints by as it
//  goes, and `ShapeCoverage` keeps.
//
//  Created by Wade Tregaskis
//  License: MIT

#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// Neighbouring pixels of one row that as many sample points of are covered.
struct CoverageRun: Equatable {
    /// The pixels, across the row.
    let pixels: Range<Int>
    /// The covered samples of each: never 0, and at most the pixel's samples.
    let count: Int
}

/// The scanline walk of a set of polygons over a grid of pixels.
///
/// For each row of sample points, the polygons' edges that cross it are found
/// and sorted, and the runs between them that the fill rule says are inside
/// are counted into the pixels they span. The edges are put in order of the
/// row each begins at once, and a row looks only at those begun and not yet
/// ended, so its cost is the edges that cross it, not every edge: a stroked
/// line of a thousand points is some eight thousand edges, nearly all of them
/// a row or two tall.
///
/// Nothing here costs a pixel's worth of time for a pixel. A row is its
/// ``CoverageRun``s, and a shape's inside is one run however wide it is
/// (``CoverageRow``); what is done with the runs is the caller's.
///
/// A row of pixels crossed by the same upright edges as the row above, and no
/// others, is that row again, so it is handed on again rather than sampled: a
/// rectangle, or a path of them, costs its first row of pixels to find.
enum CoverageScan {
    /// Walks `polygons`' coverage of a `width` × `height` grid of unit pixels,
    /// from the top, asking `body` to take each row that has any.
    ///
    /// - Parameters:
    ///   - polygons: The polygons, in pixel coordinates — each implicitly
    ///     closed.
    ///   - evenOdd: Whether a point is inside by the even-odd rule rather than
    ///     the non-zero winding rule.
    ///   - width: The grid's width.
    ///   - height: The grid's height.
    ///   - samples: The sample points along each side of a pixel.
    ///   - body: Takes a row's index and its runs, from the left.
    static func rows(
        of polygons: [[CGPoint]], evenOdd: Bool, width: Int, height: Int, samples: Int,
        _ body: (_ row: Int, _ runs: [CoverageRun]) -> Void
    ) {
        guard width > 0, height > 0 else { return }
        if polygons.count == 1, let rectangle = UprightRectangle(polygons[0]) {
            rectangle.rows(width: width, height: height, samples: samples, body)
            return
        }
        var active = ActiveEdges(of: polygons, sampleRows: SampleRows(count: height * samples, inPixel: samples))
        guard !active.isOver else { return }
        var line = CoverageRow(width: width, samples: samples)
        var crossings: [Crossing] = []
        crossings.reserveCapacity(16)
        // Whether every row of samples of the last pixel row crossed the same
        // edges: then a pixel row that crosses them too, and only them, and
        // where they did, counts what it did.
        var repeatable = false
        for row in 0..<height {
            let sampleRows = (row * samples)..<((row + 1) * samples)
            if repeatable, active.holds(to: sampleRows.upperBound - 1) {
                if !line.runs.isEmpty { body(row, line.runs) }
                continue
            }
            repeatable = true
            for sampleRow in sampleRows {
                if active.move(to: sampleRow), sampleRow != sampleRows.lowerBound { repeatable = false }
                // Below the last edge: this row has all it will have.
                guard !active.isOver else { break }
                active.crossings(into: &crossings)
                sort(&crossings)
                line.cover(between: crossings, evenOdd: evenOdd)
            }
            line.finish()
            if !line.runs.isEmpty { body(row, line.runs) }
            if active.isOver { return }
        }
    }

    /// Puts `crossings` in order across the row. Nearly every row of a shape
    /// has a few, and mostly in order already, which a sort made for many is
    /// slow to say.
    private static func sort(_ crossings: inout [Crossing]) {
        guard crossings.count > 1 else { return }
        guard crossings.count <= 16 else {
            crossings.sort { $0.x < $1.x }
            return
        }
        crossings.withUnsafeMutableBufferPointer { crossings in
            for index in 1..<crossings.count {
                let crossing = unsafe crossings[index]
                var place = index
                while place > 0, unsafe crossing.x < crossings[place - 1].x {
                    unsafe crossings[place] = unsafe crossings[place - 1]
                    place -= 1
                }
                unsafe crossings[place] = crossing
            }
        }
    }
}

/// Where an edge crosses a row of samples, and which way it runs.
private struct Crossing {
    let x: Double
    let direction: Int
}

// Profiled (Stress app-shapes/picture-sprites as a picture, release): of 155
// samples under `drawPixels`, most were making a rectangle a path, putting its
// two edges in order and crossing them, for sprites of a few hundred pixels.
/// A polygon that is a rectangle, its sides upright and level: as most are,
/// every sprite's among them.
private struct UprightRectangle {
    private let xs: ClosedRange<Double>
    private let ys: ClosedRange<Double>

    /// `polygon` as one, or `nil` where it isn't one.
    init?(_ polygon: [CGPoint]) {
        guard polygon.count == 4 || polygon.count == 5 && polygon[4] == polygon[0] else { return nil }
        let (first, second, third, fourth) = (polygon[0], polygon[1], polygon[2], polygon[3])
        let goesDownFirst = first.x == second.x && second.y == third.y && third.x == fourth.x && fourth.y == first.y
        let goesAcrossFirst = first.y == second.y && second.x == third.x && third.y == fourth.y && fourth.x == first.x
        guard goesDownFirst || goesAcrossFirst, first.x.isFinite, first.y.isFinite, third.x.isFinite, third.y.isFinite else { return nil }
        xs = Double(min(first.x, third.x))...Double(max(first.x, third.x))
        ys = Double(min(first.y, third.y))...Double(max(first.y, third.y))
    }

    /// ``CoverageScan/rows(of:evenOdd:width:height:samples:_:)`` of this alone:
    /// its samples are those of some rows that are in some columns, whichever
    /// the fill rule.
    func rows(width: Int, height: Int, samples: Int, _ body: (_ row: Int, _ runs: [CoverageRun]) -> Void) {
        let sampleRows = SampleRows(count: height * samples, inPixel: samples)
        let sampleColumns = SampleColumns(count: width * samples, inPixel: samples)
        let top = sampleRows.first(atOrBelow: ys.lowerBound)
        let bottom = sampleRows.first(atOrBelow: ys.upperBound)
        let left = sampleColumns.first(atOrAfter: xs.lowerBound)
        let right = sampleColumns.first(atOrAfter: xs.upperBound)
        guard top < bottom, left < right else { return }
        // By how many rows of samples a row of pixels has, the last one met.
        var runs: [CoverageRun] = []
        var counted = 0
        for row in (top / samples)...((bottom - 1) / samples) {
            let inside = (top..<bottom).clamped(to: (row * samples)..<((row + 1) * samples)).count
            if inside != counted {
                runs = Self.runs(of: left..<right, samples: samples, times: inside)
                counted = inside
            }
            body(row, runs)
        }
    }

    /// The runs of a row of pixels, each of whose `rows` rows of samples has
    /// `columns` covered.
    private static func runs(of columns: Range<Int>, samples: Int, times rows: Int) -> [CoverageRun] {
        let pixels = (columns.lowerBound / samples)..<((columns.upperBound - 1) / samples + 1)
        guard pixels.count > 1 else { return [CoverageRun(pixels: pixels, count: columns.count * rows)] }
        // The pixels at the ends may be covered in part; those between never are.
        let first = (pixels.lowerBound + 1) * samples - columns.lowerBound
        let last = columns.upperBound - (pixels.upperBound - 1) * samples
        guard pixels.count > 2 || first != last else { return [CoverageRun(pixels: pixels, count: first * rows)] }
        let whole = (pixels.lowerBound + (first < samples ? 1 : 0))..<(pixels.upperBound - (last < samples ? 1 : 0))
        var runs: [CoverageRun] = []
        runs.reserveCapacity(3)
        if first < samples { runs.append(CoverageRun(pixels: pixels.lowerBound..<whole.lowerBound, count: first * rows)) }
        if !whole.isEmpty { runs.append(CoverageRun(pixels: whole, count: samples * rows)) }
        if last < samples { runs.append(CoverageRun(pixels: whole.upperBound..<pixels.upperBound, count: last * rows)) }
        return runs
    }
}

/// The rows of sample points of a grid, from the top.
private struct SampleRows {
    /// How many there are.
    let count: Int
    /// How many a pixel has.
    private let inPixel: Int
    private let step: Double

    init(count: Int, inPixel: Int) {
        self.count = count
        self.inPixel = inPixel
        step = 1.0 / Double(inPixel)
    }

    /// Where row `row` lies, in pixels from the top.
    func y(of row: Int) -> Double { (Double(row) + 0.5) * step }

    /// The first row at or below `y`, held to `0…count`.
    func first(atOrBelow y: Double) -> Int {
        let guess = (y * Double(inPixel) - 0.5).rounded(.up)
        var row = guess > 0 ? guess < Double(count) ? Int(guess) : count : 0
        // The product may have rounded past a row that `y(of:)` puts there.
        while row > 0, self.y(of: row - 1) >= y { row -= 1 }
        while row < count, self.y(of: row) < y { row += 1 }
        return row
    }
}

/// The sample points along a row of them, from the left.
private struct SampleColumns {
    /// How many there are.
    let count: Int
    /// How many a pixel has.
    let inPixel: Int

    /// The first sample at or after `x`, held to `0…count` while it is still a
    /// `Double`: a far-off point's crossing — a line to
    /// `.greatestFiniteMagnitude`, a shape scaled by `1e19` — lies past any
    /// `Int`, and converting it first trapped.
    func first(atOrAfter x: Double) -> Int {
        let index = (x * Double(inPixel) - 0.5).rounded(.up)
        guard index > 0 else { return 0 }
        return index < Double(count) ? Int(index) : count
    }
}

/// One edge of a polygon, top to bottom, with which way it ran.
private struct PolygonEdge {
    let top: Double
    let x0: Double
    let slope: Double
    let direction: Int
    /// The rows of samples it crosses.
    let rows: Range<Int>

    func x(at y: Double) -> Double { x0 + (y - top) * slope }
}

/// The edges that cross the row of samples the walk is at.
///
/// Rows run down, so an edge begun stays begun and one ended stays ended. The
/// edges are in the order they began, not across the row, so their crossings
/// want sorting; two at one x may fall either way, which changes no count, as
/// the run between them is empty and the winding past them their sum.
private struct ActiveEdges {
    private var edges: [PolygonEdge] = []
    /// Every edge that crosses a row, in the order of the rows they begin at,
    /// and the first of them not begun.
    private let all: [PolygonEdge]
    private var next = 0
    private let sampleRows: SampleRows
    /// The row the walk is at.
    private var row = 0
    // What the active edges hold until one ends or another begins: the nearest
    // row one is over by, and how many lean.
    private var nearestEnd = Int.max
    private var leaning = 0

    init(of polygons: [[CGPoint]], sampleRows: SampleRows) {
        self.sampleRows = sampleRows
        all = Self.byFirstRow(Self.edges(of: polygons, sampleRows: sampleRows), rows: sampleRows.count)
    }

    /// Whether no edge is active, nor will be.
    var isOver: Bool { edges.isEmpty && next == all.count }

    /// Whether every row of samples down to `row` crosses the edges this one
    /// does and where it does. An upright edge crosses every row at its top's
    /// x, so that is while none leans and none begins or ends.
    func holds(to row: Int) -> Bool {
        leaning == 0 && nearestEnd > row && (next == all.count || all[next].rows.lowerBound > row)
    }

    /// Goes down to the row of samples `row`, and says whether an edge began or
    /// ended on the way.
    mutating func move(to row: Int) -> Bool {
        self.row = row
        let begun = next
        while next < all.count, all[next].rows.lowerBound <= row {
            nearestEnd = min(nearestEnd, all[next].rows.upperBound)
            if all[next].slope != 0 { leaning += 1 }
            edges.append(all[next])
            next += 1
        }
        guard nearestEnd <= row else { return next != begun }
        nearestEnd = .max
        leaning = 0
        edges.removeAll { edge in
            guard row < edge.rows.upperBound else { return true }
            nearestEnd = min(nearestEnd, edge.rows.upperBound)
            if edge.slope != 0 { leaning += 1 }
            return false
        }
        return true
    }

    /// Replaces `crossings` with where the edges cross this row.
    func crossings(into crossings: inout [Crossing]) {
        let y = sampleRows.y(of: row)
        crossings.removeAll(keepingCapacity: true)
        for edge in edges { crossings.append(Crossing(x: edge.x(at: y), direction: edge.direction)) }
    }

    /// Every edge of `polygons`, each closed back to its start, that crosses a
    /// row of samples: a level one crosses none, and nor does a short one that
    /// lies between two.
    private static func edges(of polygons: [[CGPoint]], sampleRows: SampleRows) -> [PolygonEdge] {
        var edges: [PolygonEdge] = []
        edges.reserveCapacity(polygons.reduce(0) { $0 + $1.count })
        for polygon in polygons where polygon.count > 2 {
            var previous = polygon[polygon.count - 1]
            var previousRow = sampleRows.first(atOrBelow: Double(previous.y))
            for point in polygon {
                let row = sampleRows.first(atOrBelow: Double(point.y))
                defer { (previous, previousRow) = (point, row) }
                guard row != previousRow else { continue }
                guard previous.y.isFinite, point.y.isFinite, previous.x.isFinite, point.x.isFinite else { continue }
                let downward = point.y > previous.y
                let (top, bottom) = downward ? (previous, point) : (point, previous)
                // A slope too steep to hold is the steepest that is held: where
                // it is infinite, the crossing at the edge's own top would be
                // zero times infinity — not a number, which no clamp orders.
                let slope = Double(bottom.x - top.x) / Double(bottom.y - top.y)
                let held = slope.isFinite ? slope : slope > 0 ? Double.greatestFiniteMagnitude : -Double.greatestFiniteMagnitude
                edges.append(
                    PolygonEdge(
                        top: Double(top.y), x0: Double(top.x), slope: held, direction: downward ? 1 : -1,
                        rows: min(row, previousRow)..<max(row, previousRow)))
            }
        }
        return edges
    }

    // Profiled (fun's Flower Defence, release): sorting the edges by their tops
    // was a quarter of the scan, which is mostly curves' many short edges.
    /// `edges` in the order of the rows they begin at, each of `rows`: counted
    /// into their rows rather than compared.
    private static func byFirstRow(_ edges: [PolygonEdge], rows: Int) -> [PolygonEdge] {
        guard edges.count > 1 else { return edges }
        // How many edges begin above each row, which is its first one's place.
        var places = [Int](repeating: 0, count: rows + 1)
        for edge in edges { places[edge.rows.lowerBound + 1] += 1 }
        for row in 1...rows { places[row] += places[row - 1] }
        var ordered = edges
        for edge in edges {
            ordered[places[edge.rows.lowerBound]] = edge
            places[edge.rows.lowerBound] += 1
        }
        return ordered
    }
}

/// One row of pixels as its samples are counted: where the count of a pixel
/// differs from its left neighbour's, and by how much.
///
/// Covering a run of samples writes two such steps at each end of it, whatever
/// is between, and the row's counts are the running sum. The steps written are
/// marked a bit each, so finding them again costs a word for 64 pixels.
private struct CoverageRow {
    private let width: Int
    private let columns: SampleColumns
    /// By pixel, how many more of its samples are covered than of the pixel to
    /// its left: 0 but where ``marks`` says. One past the row's last, which a
    /// run up to its end writes.
    private var steps: [Int32]
    /// A bit for each of ``steps`` that may not be 0.
    private var marks: [UInt64]
    /// The runs ``finish()`` found, which stay until it is next asked.
    private(set) var runs: [CoverageRun] = []

    init(width: Int, samples: Int) {
        self.width = width
        columns = SampleColumns(count: width * samples, inPixel: samples)
        steps = [Int32](repeating: 0, count: width + 1)
        marks = [UInt64](repeating: 0, count: width / 64 + 1)
    }

    /// Counts, in one row of samples, those between `crossings`, in order, that
    /// the fill rule says are inside: each at `(i + ½) / samples` across its
    /// pixel, and inside from a crossing up to, but not at, the next.
    mutating func cover(between crossings: [Crossing], evenOdd: Bool) {
        guard let leftmost = crossings.first, crossings.count > 1 else { return }
        let columns = columns
        steps.withUnsafeMutableBufferPointer { steps in
            marks.withUnsafeMutableBufferPointer { marks in
                /// Covers (or, by -1, uncovers) every sample from `sample` to
                /// the row's end: part of its own pixel, and the whole of each
                /// pixel past it. A sample is held to the row
                /// (``SampleColumns``), so a step is at most one past its width.
                func addStep(at sample: Int, by sign: Int32) {
                    let pixel = sample / columns.inPixel
                    let before = Int32(sample - pixel * columns.inPixel)
                    unsafe steps[pixel] += sign * (Int32(columns.inPixel) - before)
                    unsafe marks[pixel / 64] |= 1 << UInt64(pixel % 64)
                    guard before > 0 else { return }
                    unsafe steps[pixel + 1] += sign * before
                    unsafe marks[(pixel + 1) / 64] |= 1 << UInt64((pixel + 1) % 64)
                }
                var winding = leftmost.direction
                var first = columns.first(atOrAfter: leftmost.x)
                for crossing in crossings.dropFirst() {
                    let last = columns.first(atOrAfter: crossing.x)
                    let inside = evenOdd ? !winding.isMultiple(of: 2) : winding != 0
                    if inside, first < last {
                        // From sample `first` on, every sample; from `last` on, none.
                        addStep(at: first, by: 1)
                        addStep(at: last, by: -1)
                    }
                    winding += crossing.direction
                    first = last
                }
            }
        }
    }

    /// Makes ``runs`` of what was covered since the last call, and forgets it.
    mutating func finish() {
        runs.removeAll(keepingCapacity: true)
        var count = 0
        var start = 0
        for word in marks.indices where marks[word] != 0 {
            var left = marks[word]
            marks[word] = 0
            while left != 0 {
                let pixel = word * 64 + left.trailingZeroBitCount
                left &= left - 1
                let step = Int(steps[pixel])
                // Two shapes that touch: covered as much either side.
                guard step != 0 else { continue }
                steps[pixel] = 0
                if count > 0, start < width { runs.append(CoverageRun(pixels: start..<min(pixel, width), count: count)) }
                count += step
                start = pixel
            }
        }
    }
}
