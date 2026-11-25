//  🖥️ TUI — A Terminal UI framework for Swift
//  ShapeCoverageScanTests.swift
//
//  `ShapeCoverage` visits, on each row of samples, only the edges that cross
//  it (hunt H-86, LEAF-8). Its counts must be the ones the old scan over every
//  edge on every row gave, bit for bit: that scan is kept here as the oracle.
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
private enum OldScan {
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
private struct ScanRandom: RandomNumberGenerator {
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
