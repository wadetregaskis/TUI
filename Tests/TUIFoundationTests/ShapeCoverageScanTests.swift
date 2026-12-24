//  🖥️ TUI — A Terminal UI framework for Swift
//  ShapeCoverageScanTests.swift
//
//  `ShapeCoverage` visits, on each row of samples, only the edges that cross
//  it (hunt H-86, LEAF-8), and copies a row of pixels that crosses the same
//  upright edges as the one above. Its counts must be the ones the old scan
//  over every edge on every row gave, bit for bit: that scan is kept here as
//  the oracle, and `CanvasPaintOracleTests` paints by it.
//
//  Created by Wade Tregaskis
//  License: MIT

#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import Testing

@testable import TUIFoundation

@Suite("ShapeCoverage: only the edges that cross a row")
struct ShapeCoverageScanTests {
    @Test("Random polygons, strokes and grids give the old scan's counts exactly", arguments: 0..<4)
    func countsMatchTheOldScan(batch: Int) {
        var random = ScanRandom(seed: 0x86_0008 + UInt64(batch))
        for _ in 0..<150 {
            let width = 1 + Int(random.next() % 40)
            let height = 1 + Int(random.next() % 30)
            let samples = [1, 2, 4][Int(random.next() % 3)]
            let evenOdd = random.next().isMultiple(of: 2)
            let polygons = Self.polygons(random: &random, width: width, height: height)
            let new = ShapeCoverage(polygons: polygons, evenOdd: evenOdd, width: width, height: height, samples: samples)
            let old = OldScan.counts(polygons: polygons, evenOdd: evenOdd, width: width, height: height, samples: samples)
            #expect(new.counts == old, "\(polygons.count) polygons on \(width) × \(height) at \(samples)")
        }
    }

    @Test("Edges on the samples' own rows and columns, and shared vertices, count as before")
    func gridAlignedEdges() {
        // A diamond and squares whose edges lie on sample lines, at quarter steps.
        let diamond = [CGPoint(x: 2, y: 0), CGPoint(x: 4, y: 2), CGPoint(x: 2, y: 4), CGPoint(x: 0, y: 2)]
        let squares = (0..<4).map { index -> [CGPoint] in
            let origin = CGFloat(index) * 0.625
            return [
                CGPoint(x: origin, y: origin), CGPoint(x: origin + 1.125, y: origin),
                CGPoint(x: origin + 1.125, y: origin + 1.125), CGPoint(x: origin, y: origin + 1.125),
            ]
        }
        for evenOdd in [false, true] {
            let polygons = [diamond] + squares
            let new = ShapeCoverage(polygons: polygons, evenOdd: evenOdd, width: 5, height: 5)
            #expect(new.counts == OldScan.counts(polygons: polygons, evenOdd: evenOdd, width: 5, height: 5, samples: 4))
        }
    }

    @Test("An upright rectangle's runs are those the walk finds, a row at a time", arguments: [1, 2, 4])
    func rectangles(samples: Int) {
        var random = ScanRandom(seed: 0x4EC7 + UInt64(samples))
        // On a sample, on a pixel's edge, or anywhere, inside the grid and out.
        func place(_ size: Int) -> CGFloat {
            let place = CGFloat(random.next() % UInt64((size + 6) * 64)) / 64 - 3
            return switch random.next() % 3 {
            case 0: (place * 8).rounded() / 8
            case 1: place.rounded()
            default: place + 0.001
            }
        }
        for _ in 0..<3_000 {
            let (width, height) = (1 + Int(random.next() % 9), 1 + Int(random.next() % 7))
            let (x0, x1, y0, y1) = (place(width), place(width), place(height), place(height))
            var rectangle = [CGPoint(x: x0, y: y0), CGPoint(x: x1, y: y0), CGPoint(x: x1, y: y1), CGPoint(x: x0, y: y1)]
            if random.next().isMultiple(of: 2) { rectangle = [rectangle[1], rectangle[2], rectangle[3], rectangle[0]] }
            if random.next().isMultiple(of: 3) { rectangle.append(rectangle[0]) }
            func rows(_ polygons: [[CGPoint]]) -> [Int: [CoverageRun]] {
                var rows: [Int: [CoverageRun]] = [:]
                CoverageScan.rows(of: polygons, evenOdd: false, width: width, height: height, samples: samples) { rows[$0] = $1 }
                return rows
            }
            // A second polygon, of nothing, is what the short way isn't for.
            #expect(rows([rectangle]) == rows([rectangle, []]), "\(rectangle) on \(width) × \(height)")
        }
    }

    @Test("Paths of rectangles, rounded rectangles and ellipses, moved, scaled and turned, count as before", arguments: 0..<4)
    func pathsMatchTheOldScan(batch: Int) {
        var random = ScanRandom(seed: 0x7A57_0004 + UInt64(batch))
        for _ in 0..<60 {
            let width = 1 + Int(random.next() % 70)
            let height = 1 + Int(random.next() % 90)
            let samples = [1, 2, 4][Int(random.next() % 3)]
            let evenOdd = random.next().isMultiple(of: 2)
            let polygons = Self.shapePolygons(random: &random, width: width, height: height)
            let new = ShapeCoverage(polygons: polygons, evenOdd: evenOdd, width: width, height: height, samples: samples)
            let old = OldScan.counts(polygons: polygons, evenOdd: evenOdd, width: width, height: height, samples: samples)
            #expect(new.counts == old, "\(polygons.count) polygons on \(width) × \(height) at \(samples)")
        }
    }

    @Test("Rows that repeat stop repeating where an edge begins, ends or leans")
    func repeatedRowsStop() {
        // Upright rectangles that begin and end part way down a pixel, one
        // above another, beside a triangle that leans for some rows of them.
        let polygons: [[CGPoint]] = [
            [CGPoint(x: 1.3, y: 0.6), CGPoint(x: 9.7, y: 0.6), CGPoint(x: 9.7, y: 7.2), CGPoint(x: 1.3, y: 7.2)],
            [CGPoint(x: 3, y: 7.2), CGPoint(x: 6.5, y: 7.2), CGPoint(x: 6.5, y: 15), CGPoint(x: 3, y: 15)],
            [CGPoint(x: 2, y: 9.4), CGPoint(x: 11.8, y: 12.1), CGPoint(x: 2, y: 13.9)],
            [CGPoint(x: 0, y: 16), CGPoint(x: 12, y: 16), CGPoint(x: 12, y: 16.125), CGPoint(x: 0, y: 16.125)],
        ]
        for evenOdd in [false, true] {
            for samples in [1, 2, 4] {
                let new = ShapeCoverage(polygons: polygons, evenOdd: evenOdd, width: 12, height: 18, samples: samples)
                #expect(new.counts == OldScan.counts(polygons: polygons, evenOdd: evenOdd, width: 12, height: 18, samples: samples))
            }
        }
    }

    /// One to twelve paths' polygons as a canvas fills them: runs of
    /// rectangles (as a game's board is drawn), rounded rectangles and
    /// ellipses, through a transform that moves and scales, or now and then
    /// turns them.
    static func shapePolygons(random: inout ScanRandom, width: Int, height: Int) -> [[CGPoint]] {
        func unit() -> CGFloat { CGFloat(random.next() % 1_000_001) / 1_000_000 }
        func coordinate(_ extent: Int) -> CGFloat {
            // Whole pixels, quarter pixels (on the samples), or anywhere.
            switch random.next() % 3 {
            case 0: CGFloat(Int(random.next() % UInt64(extent + 4)) - 2)
            case 1: CGFloat(Int(random.next() % UInt64(extent * 4 + 8)) - 4) / 4
            default: unit() * CGFloat(extent + 4) - 2
            }
        }
        func rect() -> CGRect {
            let (x, y) = (coordinate(width), coordinate(height))
            return CGRect(x: x, y: y, width: coordinate(width) - x, height: coordinate(height) - y)
        }
        var path = Path()
        for _ in 0..<(1 + Int(random.next() % 12)) {
            switch random.next() % 5 {
            case 0: path.addRoundedRect(in: rect().standardized, cornerSize: CGSize(width: unit() * 4, height: unit() * 4))
            case 1: path.addEllipse(in: rect())
            default:
                // A row of runs, each a rectangle, as a board's tiles are.
                let (top, side) = (coordinate(height), CGFloat(1 + random.next() % 9) * (unit() < 0.5 ? 1 : unit() + 0.5))
                var x = coordinate(width)
                for _ in 0..<(1 + Int(random.next() % 6)) {
                    let run = side * CGFloat(1 + random.next() % 3)
                    path.addRect(CGRect(x: x, y: top, width: run, height: side))
                    x += run + (random.next().isMultiple(of: 2) ? 0 : side)
                }
            }
        }
        var transform = CGAffineTransform(translationX: coordinate(4) / 2, y: coordinate(4) / 2)
        if random.next().isMultiple(of: 2) { transform = transform.scaledBy(x: 0.5 + unit() * 2, y: 0.5 + unit() * 2) }
        if random.next().isMultiple(of: 5) { transform = transform.rotated(by: unit() * .pi) }
        return path.applying(transform).contours(tolerance: 0.05).map(\.points)
    }

    /// One to six polygons: random ones, rectangles, and a stroked polyline's.
    private static func polygons(random: inout ScanRandom, width: Int, height: Int) -> [[CGPoint]] {
        func unit() -> Double { Double(random.next() % 1_000_001) / 1_000_000 }
        func point() -> CGPoint {
            // Now and then on a quarter step, where a sample row or column lies.
            if random.next().isMultiple(of: 4) {
                return CGPoint(
                    x: CGFloat(Int(random.next() % UInt64(width * 4 + 8)) - 4) / 4,
                    y: CGFloat(Int(random.next() % UInt64(height * 4 + 8)) - 4) / 4)
            }
            return CGPoint(x: unit() * Double(width + 4) - 2, y: unit() * Double(height + 4) - 2)
        }
        var polygons: [[CGPoint]] = []
        for _ in 0..<(1 + Int(random.next() % 6)) {
            switch random.next() % 3 {
            case 0:
                polygons.append((0..<(3 + Int(random.next() % 8))).map { _ in point() })
            case 1:
                let (a, b) = (point(), point())
                polygons.append([a, CGPoint(x: b.x, y: a.y), b, CGPoint(x: a.x, y: b.y)])
            default:
                let line = Path.Contour(points: (0..<(2 + Int(random.next() % 40))).map { _ in point() }, isClosed: false)
                polygons += ShapeStroker.polygons(of: [line], style: StrokeStyle(lineWidth: CGFloat(0.1 + unit() * 2)))
            }
        }
        return polygons
    }
}

/// `ShapeCoverage.init` before H-86: every edge tested on every row of samples.
enum OldScan {
    private struct Edge {
        let top: Double
        let bottom: Double
        let x0: Double
        let slope: Double
        let direction: Int

        func x(at y: Double) -> Double { x0 + (y - top) * slope }
    }

    static func counts(polygons: [[CGPoint]], evenOdd: Bool, width: Int, height: Int, samples: Int) -> [UInt16] {
        var counts = [UInt16](repeating: 0, count: width * height)
        var edges: [Edge] = []
        for polygon in polygons where polygon.count > 2 {
            var previous = polygon[polygon.count - 1]
            for point in polygon {
                defer { previous = point }
                let (y0, y1) = (Double(previous.y), Double(point.y))
                guard y0 != y1, y0.isFinite, y1.isFinite, previous.x.isFinite, point.x.isFinite else { continue }
                let downward = y1 > y0
                let (top, bottom) = downward ? (previous, point) : (point, previous)
                let slope = Double(bottom.x - top.x) / Double(bottom.y - top.y)
                let held = slope.isFinite ? slope : slope > 0 ? Double.greatestFiniteMagnitude : -Double.greatestFiniteMagnitude
                edges.append(
                    Edge(top: Double(top.y), bottom: Double(bottom.y), x0: Double(top.x), slope: held, direction: downward ? 1 : -1))
            }
        }
        guard !edges.isEmpty else { return counts }
        func sampleIndex(atOrAfter x: Double) -> Int {
            let limit = width * samples
            let index = (x * Double(samples) - 0.5).rounded(.up)
            guard index > 0 else { return 0 }
            return index < Double(limit) ? Int(index) : limit
        }
        let step = 1.0 / Double(samples)
        for sampleRow in 0..<(height * samples) {
            let y = (Double(sampleRow) + 0.5) * step
            var crossings: [(x: Double, direction: Int)] = []
            for edge in edges where edge.top <= y && y < edge.bottom { crossings.append((edge.x(at: y), edge.direction)) }
            guard crossings.count > 1 else { continue }
            crossings.sort { $0.x < $1.x }
            var winding = 0
            for index in 0..<(crossings.count - 1) {
                winding += crossings[index].direction
                guard evenOdd ? !winding.isMultiple(of: 2) : winding != 0 else { continue }
                let (first, last) = (sampleIndex(atOrAfter: crossings[index].x), sampleIndex(atOrAfter: crossings[index + 1].x))
                var sample = first
                while sample < last {
                    let pixel = sample / samples
                    let pixelEnd = min(last, (pixel + 1) * samples)
                    counts[sampleRow / samples * width + pixel] += UInt16(pixelEnd - sample)
                    sample = pixelEnd
                }
            }
        }
        return counts
    }
}

/// A seeded generator, so a failing case is the same case on a rerun.
struct ScanRandom: RandomNumberGenerator {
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
