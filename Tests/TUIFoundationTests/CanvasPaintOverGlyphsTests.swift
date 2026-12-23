//  🖥️ TUI — A Terminal UI framework for Swift
//  CanvasPaintOverGlyphsTests.swift
//
//  What a `Canvas` paint costs over the glyphs already written, and that it
//  still covers the ones it did: a paint asks only the glyphs inside its own
//  cells (hunt H-86, LEAF-3), and the glyphs it covers are the ones the old
//  walk over every glyph covered, which the randomised test keeps as its
//  oracle.
//
//  Created by Wade Tregaskis
//  License: MIT

#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUIStyling
@testable import TUITestSupport

@MainActor
@Suite("Canvas: a paint over the glyphs before it")
struct CanvasPaintOverGlyphsTests {
    // MARK: What a paint asks

    @Test("200 glyphs, then 200 rects none of them touches: no glyph is asked about")
    func disjointPaintsAskNothing() {
        let surface = canvasSurface(columns: 40, rows: 20) { context, _ in
            for index in 0..<200 { context.setCell(column: index % 40, row: index / 40, to: "x") }
            for index in 0..<200 {
                // Rows 10 to 19, a cell each, in the context's units (a row is two).
                let rect = CGRect(x: CGFloat(index % 20), y: CGFloat(10 + index / 20) * 2, width: 1, height: 2)
                context.fill(Path(rect), with: .color(.rgb(255, 0, 0)))
            }
        }
        #expect(surface.glyphsAsked == 0, "the walk over every glyph asked 200 × 200 = 40,000")
        #expect(surface.rows.values.reduce(0) { $0 + $1.count } == 200)
    }

    @Test("A paint asks the glyphs in its cells and no others, and covers them")
    func paintAsksItsOwnCells() {
        let surface = canvasSurface(columns: 40, rows: 5) { context, _ in
            for index in 0..<200 { context.setCell(column: index % 40, row: index / 40, to: "x") }
            // Columns 3 to 7 of row 2.
            context.fill(Path(CGRect(x: 3, y: 4, width: 5, height: 2)), with: .color(.rgb(255, 0, 0)))
        }
        #expect(surface.glyphsAsked == 5)
        #expect((3..<8).allSatisfy { surface.rows[2]?[$0] == nil })
        #expect(surface.rows[2]?.count == 35)
    }

    @Test("A line or a pixel too small to hide a cell asks nothing")
    func linesAndPixelsAskNothing() {
        let surface = canvasSurface(columns: 8, rows: 2) { context, _ in
            for column in 0..<8 { context.setCell(column: column, row: 0, to: "x") }
            context.drawLine(from: .zero, to: CGPoint(x: 8, y: 2), with: .color(.rgb(255, 0, 0)))
            context.setPixel(x: 2, y: 1, to: .rgb(255, 0, 0))
        }
        #expect(surface.glyphsAsked == 0)
        #expect(surface.rows[0]?.count == 8)
    }

    // MARK: The same glyphs covered as by the old walk

    @Test("Random paints, strokes, pixels, alpha and glyphs keep the glyphs the old walk kept", arguments: 0..<4)
    func randomScenesMatchTheOldWalk(batch: Int) {
        var random = SplitMix64(seed: 0x86_0000 + UInt64(batch))
        let grains: [CanvasGrain] = [.cells, .halfBlocks, .quadrants, .sextants, .octants]
        for _ in 0..<60 {
            let grain = grains[Int(random.next() % UInt64(grains.count))]
            let scene = RandomScene(random: &random, columns: 12, rows: 6)
            var oracle = OldWalk(grid: grain.cellPixels, columns: 12, rows: 6)
            let surface = canvasSurface(columns: 12, rows: 6, grain: grain) { context, _ in
                for step in scene.steps { step.draw(into: &context, oracle: &oracle) }
            }
            let kept = surface.rows.flatMap { row, line in line.map { Glyph(column: $0.key, row: row, character: $0.value.character) } }
            #expect(Set(kept) == oracle.glyphs, "grain \(grain), \(scene.steps.count) steps")
        }
    }
}

// MARK: - The oracle: the walk over every glyph, as it was before H-86

/// A glyph on the surface, for comparing what is kept.
private struct Glyph: Hashable {
    let column: Int
    let row: Int
    let character: String
}

/// The glyphs a surface keeps by the rules before H-86: each paint asks every
/// glyph written for the share of its cell the paint's polygons cover, each
/// time by a coverage of that cell alone.
private struct OldWalk {
    let grid: (across: Int, down: Int)
    let columns: Int
    let rows: Int
    private(set) var cells: [Int: [Int: (character: String, width: Int)]] = [:]

    init(grid: (across: Int, down: Int), columns: Int, rows: Int) {
        self.grid = grid
        self.columns = columns
        self.rows = rows
    }

    var glyphs: Set<Glyph> {
        Set(cells.flatMap { row, line in line.map { Glyph(column: $0.key, row: row, character: $0.value.character) } })
    }

    /// `Surface.write`'s rules for a glyph inside the frame.
    mutating func write(_ character: String, width: Int, column: Int, row: Int) {
        guard column >= 0, row >= 0, column + width <= columns, row < rows else { return }
        var line = cells[row] ?? [:]
        if let before = line[column - 1], before.width > 1 { line[column - 1] = nil }
        for covered in column..<(column + width) where covered != column { line[covered] = nil }
        line[column] = (character, width)
        cells[row] = line
    }

    /// A paint of `polygons`, in pixels, in a flat colour of `alpha` at
    /// `opacity`, with no clip: every glyph whose cell it hides half of goes.
    mutating func paint(polygons: [[CGPoint]], evenOdd: Bool, alpha: UInt8, opacity: Double) {
        let grid = grid
        cover(alpha: alpha, opacity: opacity) { column, row in
            Self.cellShare(of: polygons, evenOdd: evenOdd, grid: grid, column: column, row: row)
        }
    }

    /// A pixel set at (`x`, `y`): a share of its own cell.
    mutating func pixel(x: Int, y: Int, alpha: UInt8, opacity: Double) {
        let (grid, width, height) = (grid, columns * grid.across, rows * grid.down)
        cover(alpha: alpha, opacity: opacity) { column, row in
            guard x >= 0, y >= 0, x < width, y < height else { return 0 }
            return x / grid.across == column && y / grid.down == row ? 1 / Double(grid.across * grid.down) : 0
        }
    }

    private mutating func cover(alpha: UInt8, opacity: Double, share: (Int, Int) -> Double) {
        for (row, line) in cells {
            var kept = line
            // Each cell of a wide glyph: half of one can't be drawn.
            for (start, glyph) in line {
                for column in start..<(start + glyph.width) {
                    var hidden = share(column, row) * opacity
                    if hidden >= 0.5 {
                        let onRaster = column >= 0 && row >= 0 && column < columns && row < rows
                        hidden *= onRaster ? Double(alpha) / 255 : 0
                    }
                    if hidden >= 0.5 { kept[start] = nil }
                }
            }
            cells[row] = kept
        }
    }

    /// `GraphicsContext.cellShare` before H-86: the polygons moved into the
    /// cell's own unit square and covered there.
    static func cellShare(of polygons: [[CGPoint]], evenOdd: Bool, grid: (across: Int, down: Int), column: Int, row: Int) -> Double {
        let cell = polygons.map { polygon in
            polygon.map {
                CGPoint(x: $0.x / CGFloat(grid.across) - CGFloat(column), y: $0.y / CGFloat(grid.down) - CGFloat(row))
            }
        }
        return ShapeCoverage(polygons: cell, evenOdd: evenOdd, width: 1, height: 1).coverage(x: 0, y: 0)
    }
}

// MARK: - Random scenes

/// A canvas's drawing: glyphs, fills, strokes, lines and pixels, in turn.
private struct RandomScene {
    enum Step {
        case glyph(String, width: Int, column: Int, row: Int)
        case fill(Path, evenOdd: Bool, colour: Color, opacity: Double)
        case stroke(Path, width: CGFloat, colour: Color, opacity: Double)
        case line(CGPoint, CGPoint, colour: Color)
        case pixel(x: Int, y: Int, colour: Color, opacity: Double)

        /// Draws the step, and tells the oracle what it drew.
        @MainActor
        func draw(into context: inout GraphicsContext, oracle: inout OldWalk) {
            let device = context.transform.concatenating(context.surface.deviceMatrix)
            switch self {
            case .glyph(let character, let width, let column, let row):
                context.opacity = 1
                context.setCell(column: column, row: row, to: Character(character))
                oracle.write(character, width: width, column: column, row: row)
            case .fill(let path, let evenOdd, let colour, let opacity):
                context.opacity = opacity
                context.fill(path, with: .color(colour), style: FillStyle(eoFill: evenOdd))
                let polygons = path.applying(device).contours(tolerance: GraphicsContext.flattening).map(\.points)
                oracle.paint(polygons: polygons, evenOdd: evenOdd, alpha: context.surface.pixel(of: colour).alpha, opacity: opacity)
            case .stroke(let path, let width, let colour, let opacity):
                context.opacity = opacity
                context.stroke(path, with: .color(colour), lineWidth: width)
                let scale = max(abs(device.a) + abs(device.c), abs(device.b) + abs(device.d), 0.001)
                let contours = path.contours(tolerance: GraphicsContext.flattening / scale)
                let polygons = ShapeStroker.polygons(of: contours, style: StrokeStyle(lineWidth: width)).map { polygon in
                    polygon.map { $0.applying(device) }
                }
                oracle.paint(polygons: polygons, evenOdd: false, alpha: context.surface.pixel(of: colour).alpha, opacity: opacity)
            case .line(let start, let end, let colour):
                context.opacity = 1
                context.drawLine(from: start, to: end, with: .color(colour))
            case .pixel(let x, let y, let colour, let opacity):
                context.opacity = opacity
                context.setPixel(x: x, y: y, to: colour)
                oracle.pixel(x: x, y: y, alpha: context.surface.pixel(of: colour).alpha, opacity: opacity)
            }
        }
    }

    private(set) var steps: [Step] = []

    init(random: inout SplitMix64, columns: Int, rows: Int) {
        let (width, height) = (Double(columns), Double(rows) * 2)
        func unit() -> Double { Double(random.next() % 1_000_001) / 1_000_000 }
        func point() -> CGPoint { CGPoint(x: unit() * (width + 4) - 2, y: unit() * (height + 4) - 2) }
        func colour() -> Color {
            let base = Color.rgb(UInt8(random.next() % 256), UInt8(random.next() % 256), UInt8(random.next() % 256))
            return random.next().isMultiple(of: 3) ? base.opacity(unit()) : base
        }
        func opacity() -> Double { random.next().isMultiple(of: 3) ? unit() : 1 }
        for _ in 0..<(8 + Int(random.next() % 24)) {
            switch random.next() % 10 {
            case 0, 1, 2:
                let wide = random.next().isMultiple(of: 5)
                steps.append(
                    .glyph(
                        wide ? "あ" : String(UnicodeScalar(UInt8(97 + random.next() % 26))), width: wide ? 2 : 1,
                        column: Int(random.next() % UInt64(columns + 1)) - 1, row: Int(random.next() % UInt64(rows))))
            case 3, 4:
                let corner = point()
                let rect = CGRect(x: corner.x, y: corner.y, width: unit() * 6, height: unit() * 6)
                steps.append(.fill(Path(rect), evenOdd: false, colour: colour(), opacity: opacity()))
            case 5:
                let corner = point()
                let oval = Path(ellipseIn: CGRect(x: corner.x, y: corner.y, width: unit() * 8, height: unit() * 6))
                steps.append(.fill(oval, evenOdd: false, colour: colour(), opacity: opacity()))
            case 6:
                var polygon = Path()
                polygon.move(to: point())
                for _ in 0..<(2 + Int(random.next() % 5)) { polygon.addLine(to: point()) }
                polygon.closeSubpath()
                steps.append(.fill(polygon, evenOdd: random.next().isMultiple(of: 2), colour: colour(), opacity: opacity()))
            case 7:
                var line = Path()
                line.move(to: point())
                for _ in 0..<(1 + Int(random.next() % 30)) {
                    if random.next().isMultiple(of: 4) {
                        line.addQuadCurve(to: point(), control: point())
                    } else {
                        line.addLine(to: point())
                    }
                }
                steps.append(.stroke(line, width: CGFloat(0.2 + unit() * 2), colour: colour(), opacity: opacity()))
            case 8:
                steps.append(.line(point(), point(), colour: colour()))
            default:
                steps.append(
                    .pixel(
                        x: Int(random.next() % UInt64(columns * 2 + 2)) - 1, y: Int(random.next() % UInt64(rows * 4 + 2)) - 1,
                        colour: colour(), opacity: opacity()))
            }
        }
    }
}

/// A seeded generator, so a failing scene is the same scene on a rerun.
private struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
