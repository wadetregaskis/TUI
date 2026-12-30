//  🖥️ TUI — A Terminal UI framework for Swift
//  CanvasPaintOracleTests.swift
//
//  A canvas paints a path a run of pixels at a time where an opaque colour
//  covers them whole, and works out a share once a count rather than once a
//  pixel; a clip keeps by a table of its counts. The bytes must be the ones
//  painting pixel by pixel through the old scan's coverage gave, every one:
//  that painting is kept here as the oracle.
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
@Suite("Canvas painting: the old pixel-by-pixel paint's bytes exactly")
struct CanvasPaintOracleTests {
    @Test("Paths painted with every kind of source, opacity, mode and clip land as before", arguments: 0..<4)
    func paintMatchesTheOldPaint(batch: Int) {
        var random = ScanRandom(seed: 0xCA_4A5 + UInt64(batch))
        for _ in 0..<40 {
            let (width, height) = (1 + Int(random.next() % 60), 1 + Int(random.next() % 50))
            let polygons = ShapeCoverageScanTests.shapePolygons(random: &random, width: width, height: height)
            let backdrop = Self.backdrop(random: &random, width: width, height: height)
            let paint = Self.paint(random: &random, width: width, height: height)
            let (new, old) = (backdrop(), backdrop())
            new.paint(
                polygons: polygons, evenOdd: paint.evenOdd, antialiased: paint.antialiased, source: paint.source,
                opacity: paint.opacity, mode: paint.mode, clip: paint.clip)
            OldPaint.paint(
                old, polygons: polygons, evenOdd: paint.evenOdd, antialiased: paint.antialiased, source: paint.source,
                opacity: paint.opacity, mode: paint.mode, clip: paint.clip)
            #expect(firstDifference(new, old) == nil, "\(polygons.count) polygons on \(width) × \(height), \(paint)")
        }
    }

    @Test("A fill over more than 40,000 pixels, sampled 2 × 2, lands as before")
    func largeFill() {
        var random = ScanRandom(seed: 0xB0A2D)
        for _ in 0..<3 {
            let polygons = ShapeCoverageScanTests.shapePolygons(random: &random, width: 230, height: 190)
                + [[CGPoint(x: -0.5, y: 0.25), CGPoint(x: 229.3, y: 0.25), CGPoint(x: 229.3, y: 189.6), CGPoint(x: -0.5, y: 189.6)]]
            let backdrop = Self.backdrop(random: &random, width: 230, height: 190)
            for opacity in [1.0, 0.5] {
                let (new, old) = (backdrop(), backdrop())
                let source = CanvasSource.flat(CanvasRGBA(red: 20, green: 30, blue: 40, alpha: 255))
                new.paint(polygons: polygons, evenOdd: false, antialiased: true, source: source, opacity: opacity, mode: .normal, clip: nil)
                OldPaint.paint(
                    old, polygons: polygons, evenOdd: false, antialiased: true, source: source, opacity: opacity, mode: .normal,
                    clip: nil)
                #expect(firstDifference(new, old) == nil)
            }
        }
    }

    @Test("A layer laid over a raster lands as before")
    func layerMatchesTheOldPaint() {
        var random = ScanRandom(seed: 0x1A7E)
        for _ in 0..<20 {
            let (width, height) = (1 + Int(random.next() % 40), 1 + Int(random.next() % 30))
            let layer = Self.backdrop(random: &random, width: width, height: height)()
            let backdrop = Self.backdrop(random: &random, width: width, height: height)
            let paint = Self.paint(random: &random, width: width, height: height)
            let (new, old) = (backdrop(), backdrop())
            new.paint(layer: layer, opacity: paint.opacity, mode: paint.mode, clip: paint.clip)
            OldPaint.lay(on: old, mode: paint.mode, clip: paint.clip) { x, y in
                // The old paint skipped a clear pixel in every mode; some clear what is there by one.
                layer[x, y].alpha > 0 || paint.mode.clearsUnderClearPixels ? (layer[x, y], paint.opacity) : nil
            }
            #expect(firstDifference(new, old) == nil)
        }
    }

    @Test("A clip keeps what the old per-pixel clip kept, and has its bounds", arguments: [false, true])
    func clipMatchesTheOldClip(inverse: Bool) {
        var random = ScanRandom(seed: 0xC11B + (inverse ? 1 : 0))
        for _ in 0..<12 {
            let columns = 1 + Int(random.next() % 10)
            let antialiased = random.next().isMultiple(of: 2)
            var first: CanvasMask?
            var drawn: CanvasMask?
            var paths: [Path] = []
            var device = CGAffineTransform.identity
            _ = canvasSurface(columns: columns, rows: 3) { context, size in
                device = context.surface.deviceMatrix
                for _ in 0..<2 {
                    let polygons = ShapeCoverageScanTests.shapePolygons(
                        random: &random, width: Int(size.width), height: Int(size.height))
                    var path = Path()
                    for polygon in polygons { path.addLines(polygon) }
                    paths.append(path)
                    context.clip(to: path, style: FillStyle(antialiased: antialiased), options: inverse ? .inverse : [])
                    if first == nil { first = context.clipMask }
                }
                drawn = context.clipMask
            }
            guard let first, let drawn else {
                Issue.record("no clip")
                continue
            }
            let old = [paths[0], paths[1]].reduce(nil as OldMask?) { previous, path in
                let polygons = path.applying(device).contours(tolerance: GraphicsContext.flattening).map(\.points)
                return OldMask(
                    counts: OldScan.counts(polygons: polygons, evenOdd: false, width: first.width, height: first.height, samples: 4),
                    width: first.width, height: first.height, previous: previous, antialiased: antialiased, inverse: inverse)
            }
            #expect(drawn.alpha == old?.alpha)
            let bounds: [Int] = [drawn.bounds.minX, drawn.bounds.minY, drawn.bounds.maxX, drawn.bounds.maxY]
            let oldBounds: [Int] = old.map { [$0.bounds.minX, $0.bounds.minY, $0.bounds.maxX, $0.bounds.maxY] } ?? []
            #expect(bounds == oldBounds)
        }
    }

    @Test("Small, disjoint, and inverse clips on a larger canvas match the old clip")
    func smallAndDisjointClipsMatchOldClip() {
        let cases: [(paths: [Path], inverse: [Bool], antialiased: Bool)] = [
            // Small clip inside a larger canvas.
            ([Path(CGRect(x: 3.25, y: 1.5, width: 4.5, height: 2.25))], [false], true),
            // Disjoint stacked normal clips -> empty mask.
            ([Path(CGRect(x: 1, y: 1, width: 2, height: 2)), Path(CGRect(x: 10, y: 1, width: 2, height: 2))], [false, false], true),
            // Off-canvas normal clip -> empty mask.
            ([Path(CGRect(x: -5, y: -5, width: 2, height: 2))], [false], false),
            // Off-canvas inverse clip -> full canvas kept.
            ([Path(CGRect(x: -5, y: -5, width: 2, height: 2))], [true], true),
            // Normal clip followed by disjoint inverse clip -> preserves first clip.
            ([Path(CGRect(x: 1, y: 1, width: 3, height: 2)), Path(CGRect(x: 12, y: 1, width: 3, height: 2))], [false, true], true),
            // Normal clip followed by overlapping inverse clip -> punches a hole.
            ([Path(CGRect(x: 1, y: 1, width: 6, height: 3)), Path(CGRect(x: 3, y: 1.5, width: 2, height: 1.5))], [false, true], true),
            // A first inverse clip that takes whole rows off the bottom, off
            // the top, off both, and past the canvas's edges: the rows it
            // clears are outside the bounds.
            ([Path(CGRect(x: 0, y: 3, width: 20, height: 3))], [true], true),
            ([Path(CGRect(x: 0, y: 0, width: 20, height: 2))], [true], true),
            ([Path(CGRect(x: -4, y: 2, width: 40, height: 20))], [true], false),
            ([Path(CGRect(x: -4, y: -9, width: 40, height: 11))], [true], true),
            ([Path(CGRect(x: 0, y: 2, width: 20, height: 2))], [true], true),
            ([Path(CGRect(x: 4, y: 3, width: 6, height: 3))], [true], true),
        ]
        for testCase in cases {
            var drawn: CanvasMask?
            var device = CGAffineTransform.identity
            _ = canvasSurface(columns: 20, rows: 6) { context, _ in
                device = context.surface.deviceMatrix
                for (path, inverse) in zip(testCase.paths, testCase.inverse) {
                    context.clip(
                        to: path, style: FillStyle(antialiased: testCase.antialiased),
                        options: inverse ? .inverse : [])
                }
                drawn = context.clipMask
            }
            guard let drawn else {
                Issue.record("no clip")
                continue
            }
            let old = zip(testCase.paths, testCase.inverse).reduce(nil as OldMask?) { previous, step in
                let polygons = step.0.applying(device).contours(tolerance: GraphicsContext.flattening).map(\.points)
                return OldMask(
                    counts: OldScan.counts(
                        polygons: polygons, evenOdd: false, width: drawn.width, height: drawn.height, samples: 4),
                    width: drawn.width, height: drawn.height, previous: previous,
                    antialiased: testCase.antialiased, inverse: step.1)
            }
            #expect(drawn.alpha == old?.alpha)
            let bounds = [drawn.bounds.minX, drawn.bounds.minY, drawn.bounds.maxX, drawn.bounds.maxY]
            let oldBounds = old.map { [$0.bounds.minX, $0.bounds.minY, $0.bounds.maxX, $0.bounds.maxY] } ?? []
            #expect(bounds == oldBounds)
        }
    }

    @Test("A raster made with a fill holds its bytes in every pixel, in order")
    func filledRaster() {
        let colour = CanvasRGBA(red: 1, green: 2, blue: 3, alpha: 4)
        let raster = CanvasRaster(width: 5, height: 3, fill: colour)
        #expect(raster.bytes == Array(repeating: [UInt8]([1, 2, 3, 4]), count: 15).flatMap(\.self))
    }

    @Test("Repeated, distinct, and linear-colour gradient fills match independent draws byte for byte")
    func gradientRampMemoAndLazyColumnsMatch() {
        let warm = Gradient(colors: [.rgb(220, 80, 20), .rgb(40, 20, 10)])
        let cool = Gradient(colors: [.rgb(20, 120, 240), .rgb(10, 30, 80)])
        let rects: [(CGRect, Gradient, Bool, GraphicsContext.GradientOptions)] = [
            (CGRect(x: 0, y: 0, width: 4, height: 4), warm, true, []),
            (CGRect(x: 4, y: 0, width: 4, height: 4), warm, true, []),
            (CGRect(x: 8, y: 0, width: 4, height: 4), warm, false, [.linearColor]),
            (CGRect(x: 12, y: 0, width: 4, height: 4), cool, false, []),
        ]
        let combined = canvasSurface(columns: 16, rows: 2) { context, _ in
            for (rect, gradient, upright, options) in rects {
                let start = CGPoint(x: rect.minX, y: rect.minY)
                let end = upright ? CGPoint(x: rect.minX, y: rect.maxY) : CGPoint(x: rect.maxX, y: rect.minY)
                context.fill(Path(rect), with: .linearGradient(gradient, startPoint: start, endPoint: end, options: options))
            }
        }
        // Each shape drawn on its own fresh surface (no shared ramp cache) must match its slice of `combined`.
        for (rect, gradient, upright, options) in rects {
            let single = canvasSurface(columns: 16, rows: 2) { context, _ in
                let start = CGPoint(x: rect.minX, y: rect.minY)
                let end = upright ? CGPoint(x: rect.minX, y: rect.maxY) : CGPoint(x: rect.maxX, y: rect.minY)
                context.fill(Path(rect), with: .linearGradient(gradient, startPoint: start, endPoint: end, options: options))
            }
            let minX = Int(rect.minX) * combined.grid.across
            let maxX = Int(rect.maxX) * combined.grid.across
            for y in 0..<combined.raster.height {
                for x in minX..<maxX {
                    #expect(combined.raster[x, y] == single.raster[x, y], "mismatch at (\(x), \(y))")
                }
            }
        }
    }

    // MARK: Fixtures

    /// What a paint is drawn with.
    private struct Paint: CustomStringConvertible {
        let evenOdd: Bool
        let antialiased: Bool
        let source: CanvasSource
        let opacity: Double
        let mode: GraphicsContext.BlendMode
        let clip: CanvasMask?

        var description: String {
            "evenOdd \(evenOdd), antialiased \(antialiased), opacity \(opacity), mode \(mode.rawValue), clip \(clip != nil)"
        }
    }

    /// A random paint: flat colours opaque and not, a sampled source, the
    /// strengths either side of whole, a few modes, and a clip or none.
    private static func paint(random: inout ScanRandom, width: Int, height: Int) -> Paint {
        func byte() -> UInt8 { UInt8(truncatingIfNeeded: random.next()) }
        let source: CanvasSource =
            switch random.next() % 6 {
            case 0, 1: .flat(CanvasRGBA(red: byte(), green: byte(), blue: byte(), alpha: 255))
            case 2: .flat(CanvasRGBA(red: byte(), green: byte(), blue: byte(), alpha: byte()))
            case 3:
                .byRow { y in
                    CanvasRGBA(
                        red: UInt8(truncatingIfNeeded: y * 9), green: 120, blue: UInt8(truncatingIfNeeded: y * 5),
                        alpha: y.isMultiple(of: 3) ? 255 : UInt8(truncatingIfNeeded: y * 17))
                }
            case 4:
                .byColumn { x in
                    CanvasRGBA(
                        red: UInt8(truncatingIfNeeded: x * 7), green: 80, blue: UInt8(truncatingIfNeeded: x * 3),
                        alpha: x.isMultiple(of: 2) ? 255 : UInt8(truncatingIfNeeded: x * 19))
                }
            default:
                .sampled { x, y in
                    CanvasRGBA(
                        red: UInt8(truncatingIfNeeded: x * 7), green: UInt8(truncatingIfNeeded: y * 11), blue: 90,
                        alpha: (x + y).isMultiple(of: 3) ? 255 : UInt8(truncatingIfNeeded: x * 13 + y))
                }
            }
        let modes: [GraphicsContext.BlendMode] = [.normal, .normal, .normal, .multiply, .copy, .sourceAtop, .plusLighter]
        let opacities = [1, 1, 1, 0.5, 0.25, 1.5, 0]
        var clip: CanvasMask?
        if random.next().isMultiple(of: 3) {
            var shares = ScanRandom(seed: random.next())
            clip = CanvasMask(width: width, height: height, previous: nil) { _, _ in
                [0, 1, 1, 0.5, 0.125][Int(shares.next() % 5)]
            }
        }
        return Paint(
            evenOdd: random.next().isMultiple(of: 2), antialiased: !random.next().isMultiple(of: 4), source: source,
            opacity: opacities[Int(random.next() % UInt64(opacities.count))], mode: modes[Int(random.next() % UInt64(modes.count))],
            clip: clip)
    }

    /// A maker of one random raster, clear in places, the same each time.
    private static func backdrop(random: inout ScanRandom, width: Int, height: Int) -> () -> CanvasRaster {
        let seed = random.next()
        return {
            var pixels = ScanRandom(seed: seed)
            let raster = CanvasRaster(width: width, height: height)
            raster.transformPixels { _, _, _ in
                let value = pixels.next()
                guard !value.isMultiple(of: 3) else { return .clear }
                return CanvasRGBA(
                    red: UInt8(truncatingIfNeeded: value >> 8), green: UInt8(truncatingIfNeeded: value >> 16),
                    blue: UInt8(truncatingIfNeeded: value >> 24), alpha: value.isMultiple(of: 2) ? 255 : UInt8(truncatingIfNeeded: value >> 32))
            }
            return raster
        }
    }
}

/// The first pixel, `(x, y)`, where `new` and `old` differ, or `nil`: a
/// failure names one pixel rather than printing two rasters' bytes.
func firstDifference(_ new: CanvasRaster, _ old: CanvasRaster) -> String? {
    guard let index = new.bytes.indices.first(where: { new.bytes[$0] != old.bytes[$0] }) else { return nil }
    let pixel = index / 4
    return "(\(pixel % new.width), \(pixel / new.width)): \(new[pixel % new.width, pixel / new.width]) "
        + "rather than \(old[pixel % new.width, pixel / new.width])"
}

/// `CanvasRaster.paint(polygons:…)` before it painted runs: the old scan's
/// coverage, a pixel at a time.
enum OldPaint {
    static func paint(
        _ raster: CanvasRaster, polygons: [[CGPoint]], evenOdd: Bool, antialiased: Bool, source: CanvasSource, opacity: Double,
        mode: GraphicsContext.BlendMode, clip: CanvasMask?
    ) {
        guard let box = CanvasRaster.pixelBox(of: polygons, width: raster.width, height: raster.height) else { return }
        let shifted = polygons.map { polygon in
            polygon.map { CGPoint(x: $0.x - CGFloat(box.minX), y: $0.y - CGFloat(box.minY)) }
        }
        let (width, height) = (box.maxX - box.minX, box.maxY - box.minY)
        let samples = width * height > 40_000 ? 2 : 4
        let counts = OldScan.counts(polygons: shifted, evenOdd: evenOdd, width: width, height: height, samples: samples)
        lay(on: raster, mode: mode, clip: clip) { x, y in
            guard (box.minX..<box.maxX).contains(x), (box.minY..<box.maxY).contains(y) else { return nil }
            let count = counts[(y - box.minY) * width + x - box.minX]
            guard count > 0 else { return nil }
            var share = Double(count) / Double(samples * samples)
            if !antialiased { share = share >= 0.5 ? 1 : 0 }
            return share > 0 ? (source.colour(x, y), share * opacity) : nil
        }
    }

    /// Lays what `drawn` gives for each pixel, and how much of it, as the
    /// raster did one pixel at a time: an opaque colour laid normally at an
    /// opacity past 1 replaces what is there, where blending it would not.
    static func lay(
        on raster: CanvasRaster, mode: GraphicsContext.BlendMode, clip: CanvasMask?, _ drawn: (Int, Int) -> (CanvasRGBA, Double)?
    ) {
        raster.transformPixels { x, y, under in
            guard let (colour, share) = drawn(x, y) else { return under }
            let kept = share * (clip.map { Double($0.alpha[y * raster.width + x]) / 255 } ?? 1)
            guard kept > 0 else { return under }
            if mode == .normal, kept >= 1, colour.alpha == 255 { return colour }
            if mode == .normal, colour.alpha == 0, !raster.isLinear { return under }
            return mode.composite(colour, share: kept, over: under, linear: raster.isLinear)
        }
    }
}

/// A clip's mask as `clip(to:)` made it before: a share asked of the
/// coverage, and the bounds widened, a pixel at a time.
private struct OldMask {
    var alpha: [UInt8]
    var bounds = (minX: 0, minY: 0, maxX: 0, maxY: 0)

    init(counts: [UInt16], width: Int, height: Int, previous: Self?, antialiased: Bool, inverse: Bool) {
        alpha = [UInt8](repeating: 0, count: width * height)
        var seen = (minX: width, minY: height, maxX: 0, maxY: 0)
        for y in 0..<height {
            for x in 0..<width {
                let index = y * width + x
                var share = Double(counts[index]) / Double(16)
                if !antialiased { share = share >= 0.5 ? 1 : 0 }
                let kept = (inverse ? 1 - share : share) * Double(previous?.alpha[index] ?? 255)
                guard kept > 0 else { continue }
                alpha[index] = UInt8(clamping: Int(clamping: min(255, kept.rounded())))
                seen = (min(seen.minX, x), min(seen.minY, y), max(seen.maxX, x + 1), max(seen.maxY, y + 1))
            }
        }
        if seen.minX < seen.maxX { bounds = seen }
    }
}
