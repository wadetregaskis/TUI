//  🖥️ TUI — A Terminal UI framework for Swift
//  CanvasRunPaintTests.swift
//
//  A canvas paints a path a run of equally covered pixels at a time, and
//  blends a flat colour once for each colour it finds beneath, not once a
//  pixel. The bytes must be the ones the old paint gave (`OldPaint`), whatever
//  lies beneath: one colour, bands of it, noise, or nothing.
//
//  Created by Wade Tregaskis
//  License: MIT

#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import Testing

@testable import TUIFoundation

@MainActor
@Suite("Canvas painting by runs: the old paint's bytes exactly")
struct CanvasRunPaintTests {
    /// Every blend mode's raw value: `normal` to `plusLighter`.
    nonisolated private static let modes: [Int32] = Array(0...27)

    @Test("Flat colours in every blend mode, over every kind of ground, land as before", arguments: modes)
    func everyBlendMode(rawValue: Int32) {
        var random = ScanRandom(seed: 0x12B1_E4D0 + UInt64(rawValue))
        for ground in Ground.allCases {
            for isLinear in [false, true] {
                // Two paints one on the other: the second finds the first's edges beneath it.
                compare(
                    width: 1 + Int(random.next() % 90), height: 1 + Int(random.next() % 40), ground: ground, isLinear: isLinear,
                    mode: GraphicsContext.BlendMode(rawValue: rawValue), paints: 2, random: &random)
            }
        }
    }

    @Test("Rasters a pixel either side of a whole word of the row's marks land as before", arguments: [1, 63, 64, 65, 127, 128, 129, 300])
    func widthsAboutAWord(width: Int) {
        var random = ScanRandom(seed: 0x30_4D + UInt64(width))
        for ground in Ground.allCases {
            compare(width: width, height: 1 + Int(random.next() % 12), ground: ground, isLinear: false, mode: .normal, paints: 6, random: &random)
        }
    }

    @Test("Shapes past an edge, off the canvas, of no size, or on a canvas of none, land as before")
    func offTheCanvas() {
        let colour = CanvasSource.flat(CanvasRGBA(red: 200, green: 100, blue: 50, alpha: 180))
        for (width, height) in [(0, 0), (0, 5), (5, 0), (1, 1), (7, 3)] {
            for rect in [
                CGRect(x: -20, y: -20, width: 5, height: 5), CGRect(x: 20, y: 0, width: 5, height: 5),
                CGRect(x: -3, y: -3, width: 100, height: 100), CGRect(x: 0.5, y: 0.5, width: 0, height: 0),
                CGRect(x: 0, y: 0, width: 1, height: 1), CGRect(x: 6.3, y: -1, width: 4, height: 3.2),
                CGRect(x: 0.4, y: 0.4, width: 0.2, height: 0.2), CGRect(x: -1e300, y: 1, width: 2e300, height: 1),
            ] {
                let polygons = [Path(rect), Path(ellipseIn: rect)].flatMap { $0.contours(tolerance: 0.05).map(\.points) }
                let (new, old) = (CanvasRaster(width: width, height: height), CanvasRaster(width: width, height: height))
                new.paint(polygons: polygons, evenOdd: false, antialiased: true, source: colour, opacity: 1, mode: .normal, clip: nil)
                OldPaint.paint(
                    old, polygons: polygons, evenOdd: false, antialiased: true, source: colour, opacity: 1, mode: .normal, clip: nil)
                #expect(firstDifference(new, old) == nil, "\(rect) on \(width) × \(height)")
                #expect(new.isOpaque == old.isOpaque)
            }
        }
    }

    @Test("A picture laid pixel for pixel, on the canvas or past its edges, lands as before", arguments: [false, true])
    func pictureMatchesTheOldPaint(isLinear: Bool) {
        var random = ScanRandom(seed: 0x59121E + (isLinear ? 1 : 0))
        let modes: [GraphicsContext.BlendMode] = [.normal, .normal, .multiply, .copy, .sourceAtop, .destinationOver]
        for turn in 0..<60 {
            let (width, height) = (1 + Int(random.next() % 40), 1 + Int(random.next() % 30))
            let ground = Ground.allCases[turn % Ground.allCases.count]
            let seed = random.next()
            let rasters = (0..<2).map { _ in Self.raster(width: width, height: height, ground: ground, isLinear: isLinear, seed: seed) }
            let across = 1 + Int(random.next() % 20)
            let rgba = (0..<(across * 9)).map { _ in
                let value = random.next()
                return CanvasRGBA(
                    red: UInt8(truncatingIfNeeded: value), green: UInt8(truncatingIfNeeded: value >> 8), blue: 40,
                    alpha: [0, 255, UInt8(truncatingIfNeeded: value >> 16)][Int(value >> 24) % 3])
            }
            let picture = ImagePaintPixels(
                width: across, height: 9, rgba: rgba.flatMap { [$0.red, $0.green, $0.blue, $0.alpha] }, pointWidth: 1, pointHeight: 1)
            let (x, y) = (Int(random.next() % 60) - 15, Int(random.next() % 45) - 10)
            let opacity = [1, 1, 0.995, 0.4, 0, .nan][Int(random.next() % 6)]
            let mode = modes[Int(random.next() % UInt64(modes.count))]
            let clip =
                turn.isMultiple(of: 3)
                ? CanvasMask(width: width, height: height, previous: nil) { x, y in [1, 0, 0.5][(x / 3 + y) % 3] } : nil
            rasters[0].paint(picture, x: x, y: y, opacity: opacity, mode: mode, clip: clip)
            OldPaint.lay(on: rasters[1], mode: mode, clip: clip) { column, row in
                guard (x..<(x + across)).contains(column), (y..<(y + 9)).contains(row) else { return nil }
                return (rgba[(row - y) * across + column - x], opacity)
            }
            #expect(firstDifference(rasters[0], rasters[1]) == nil, "at (\(x), \(y)), \(opacity), mode \(mode.rawValue), \(ground)")
        }
    }

    // MARK: Fixtures

    /// What a raster holds before it is painted.
    private enum Ground: CaseIterable {
        case clear, plain, translucent, bands, noise
    }

    /// Paints the same random shapes both ways over the same ground.
    private func compare(
        width: Int, height: Int, ground: Ground, isLinear: Bool, mode: GraphicsContext.BlendMode, paints: Int, random: inout ScanRandom
    ) {
        func byte() -> UInt8 { UInt8(truncatingIfNeeded: random.next()) }
        let seed = random.next()
        let rasters = (0..<2).map { _ in Self.raster(width: width, height: height, ground: ground, isLinear: isLinear, seed: seed) }
        let (new, old) = (rasters[0], rasters[1])
        for _ in 0..<paints {
            let polygons = ShapeCoverageScanTests.shapePolygons(random: &random, width: width, height: height)
            let colour = CanvasRGBA(red: byte(), green: byte(), blue: byte(), alpha: [255, 255, 0, 1, 26, 128, byte()][Int(random.next() % 7)])
            let opacity = [1, 1, 1, 0.995, 0.1, 0.5, 1.5, 0, -0.5, .nan][Int(random.next() % 10)]
            let (evenOdd, antialiased) = (random.next().isMultiple(of: 2), !random.next().isMultiple(of: 4))
            var clip: CanvasMask?
            if random.next().isMultiple(of: 3) {
                clip = CanvasMask(width: width, height: height, previous: nil) { x, y in [1, 1, 0, 0.5, 0.125][(x / 5 + y / 2) % 5] }
            }
            new.paint(
                polygons: polygons, evenOdd: evenOdd, antialiased: antialiased, source: .flat(colour), opacity: opacity, mode: mode,
                clip: clip)
            OldPaint.paint(
                old, polygons: polygons, evenOdd: evenOdd, antialiased: antialiased, source: .flat(colour), opacity: opacity, mode: mode,
                clip: clip)
            #expect(
                firstDifference(new, old) == nil,
                "\(colour) at \(opacity), mode \(mode.rawValue), \(ground), \(width) × \(height), linear \(isLinear), clip \(clip != nil)")
        }
        #expect(new.isOpaque == stride(from: 3, to: old.bytes.count, by: 4).allSatisfy { old.bytes[$0] == 255 })
    }

    /// A raster of `ground`, the same each time for one `seed`.
    private static func raster(width: Int, height: Int, ground: Ground, isLinear: Bool, seed: UInt64) -> CanvasRaster {
        var random = ScanRandom(seed: seed)
        let base = random.next()
        func colour(_ value: UInt64, alpha: UInt8) -> CanvasRGBA {
            CanvasRGBA(
                red: UInt8(truncatingIfNeeded: value), green: UInt8(truncatingIfNeeded: value >> 8),
                blue: UInt8(truncatingIfNeeded: value >> 16), alpha: alpha)
        }
        let raster = CanvasRaster(width: width, height: height, isLinear: isLinear)
        guard ground != .clear else { return raster }
        raster.transformPixels { x, _, _ in
            switch ground {
            case .clear: .clear
            case .plain: colour(base, alpha: 255)
            case .translucent: colour(base, alpha: 77)
            case .bands: colour(base &+ UInt64(x / 7 % 3) &* 0x31_71_53, alpha: x / 7 % 3 == 2 ? 90 : 255)
            case .noise: colour(random.next(), alpha: random.next().isMultiple(of: 2) ? 255 : UInt8(truncatingIfNeeded: random.next()))
            }
        }
        return raster
    }
}
