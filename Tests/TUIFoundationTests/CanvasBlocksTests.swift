//  🖥️ TUI — A Terminal UI framework for Swift
//  CanvasBlocksTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUICore
@testable import TUIFoundation

/// A bitmap drawn by its columns and rows draws what it did when each pixel of
/// the canvas worked out which of the bitmap's it shows.
@Suite("A bitmap on a canvas, a block at a time")
struct CanvasBlocksTests {
    /// A canvas's pixels, wider than it is tall so that the two aren't confused.
    private static let canvas = (width: 40, height: 28)

    @Test("Every pixel is the one it was, whatever the size, place, flip, mode, opacity and clip")
    func everyPixel() {
        var random = ScanRandom(seed: 0xB10C5)
        var squareOn = 0
        for trial in 0..<1_500 {
            let bitmap = Self.bitmap(random: &random)
            let device = Self.device(random: &random)
            let rect = CGRect(
                x: Self.number(-10...30, &random), y: Self.number(-10...20, &random), width: Self.number(0.3...40, &random),
                height: Self.number(0.3...30, &random))
            let corners = [
                CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
                CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY),
            ].map { $0.applying(device) }
            let old = Self.pixelByPixel(bitmap, in: rect, device: device)
            var new = GraphicsContext.source(
                of: bitmap.colours, width: bitmap.width, height: bitmap.height, in: rect, device: device,
                x: 0..<Self.canvas.width, y: 0..<Self.canvas.height)
            if case .blocks = new { squareOn += 1 }
            #expect(Self.differs(new, old) == nil, "trial \(trial): \(rect), \(device)")

            var oldMapped = old
            if random.next().isMultiple(of: 4) {
                func dimmed(_ colour: CanvasRGBA) -> CanvasRGBA { colour.fading(0.6) }
                (new, oldMapped) = (new.mapped(dimmed), old.mapped(dimmed))
            }
            let mode: GraphicsContext.BlendMode = [.normal, .normal, .normal, .multiply, .copy, .destinationOver][Int(random.next() % 6)]
            let opacity = [1, 1, 0.5, 1.5, 0][Int(random.next() % 5)]
            var clip: CanvasMask?
            if random.next().isMultiple(of: 3) {
                var shares = ScanRandom(seed: random.next())
                clip = CanvasMask(width: Self.canvas.width, height: Self.canvas.height, previous: nil) { _, _ in
                    [0, 1, 1, 0.5][Int(shares.next() % 4)]
                }
            }
            let isLinear = random.next().isMultiple(of: 5)
            let rasters = [new, oldMapped].map { source in
                let raster = Self.ground(isLinear: isLinear)
                raster.paint(
                    polygons: [corners], evenOdd: false, antialiased: false, source: source, opacity: opacity, mode: mode,
                    clip: clip)
                return raster
            }
            #expect(
                firstDifference(rasters[0], rasters[1]) == nil,
                "trial \(trial): \(rect), \(device), \(mode.rawValue), \(opacity), linear \(isLinear), clip \(clip != nil)")
        }
        #expect(squareOn > 800, "most of them square on: \(squareOn)")
    }

    @Test("A turned bitmap has no columns of its own to keep")
    func turned() {
        let bitmap = [CanvasRGBA](repeating: .clear, count: 4)
        let source = GraphicsContext.source(
            of: bitmap, width: 2, height: 2, in: CGRect(x: 0, y: 0, width: 8, height: 8),
            device: CGAffineTransform(rotationAngle: 0.2), x: 0..<40, y: 0..<40)
        guard case .sampled = source else {
            Issue.record("a turned bitmap laid as blocks")
            return
        }
    }

    // MARK: Fixtures

    private static func number(_ range: ClosedRange<Double>, _ random: inout ScanRandom) -> CGFloat {
        CGFloat(range.lowerBound + (range.upperBound - range.lowerBound) * Double(random.next() % 4_097) / 4_096)
    }

    private struct Bitmap {
        let colours: [CanvasRGBA]
        let width: Int
        let height: Int
    }

    /// Up to 24 × 24 pixels of a few colours, so that neighbours match.
    private static func bitmap(random: inout ScanRandom) -> Bitmap {
        let palette = [
            CanvasRGBA.clear, CanvasRGBA(red: 200, green: 30, blue: 10, alpha: 255), CanvasRGBA(red: 0, green: 90, blue: 250, alpha: 255),
            CanvasRGBA(red: 10, green: 220, blue: 80, alpha: 120),
        ]
        let (width, height) = (1 + Int(random.next() % 24), 1 + Int(random.next() % 24))
        let colours = (0..<(width * height)).map { _ in palette[Int(random.next() % 4)] }
        return Bitmap(colours: colours, width: width, height: height)
    }

    /// Mostly a scale and a move, sometimes flipped; one in four turned.
    private static func device(random: inout ScanRandom) -> CGAffineTransform {
        var device = CGAffineTransform(translationX: number(-6...20, &random), y: number(-6...14, &random))
        let flip = (x: random.next().isMultiple(of: 3) ? -1.0 : 1, y: random.next().isMultiple(of: 3) ? -1.0 : 1)
        device = device.scaledBy(x: number(0.2...4, &random) * flip.x, y: number(0.2...4, &random) * flip.y)
        return random.next().isMultiple(of: 4) ? device.rotated(by: number(0.1...3, &random)) : device
    }

    private static func ground(isLinear: Bool) -> CanvasRaster {
        let raster = CanvasRaster(width: canvas.width, height: canvas.height, isLinear: isLinear)
        raster.transformPixels { x, y, _ in
            (x + y).isMultiple(of: 5)
                ? .clear : CanvasRGBA(red: UInt8(x * 6), green: UInt8(y * 9), blue: 60, alpha: (x * y).isMultiple(of: 3) ? 255 : 130)
        }
        return raster
    }

    /// The source `drawPixels` had: the place worked out for each pixel.
    private static func pixelByPixel(_ bitmap: Bitmap, in rect: CGRect, device: CGAffineTransform) -> CanvasSource {
        let inverse = device.inverted()
        return .sampled { x, y in
            let point = CGPoint(x: CGFloat(x) + 0.5, y: CGFloat(y) + 0.5).applying(inverse)
            let column = Double((point.x - rect.minX) / rect.width) * Double(bitmap.width)
            let row = Double((point.y - rect.minY) / rect.height) * Double(bitmap.height)
            let across = max(0, min(bitmap.width - 1, Int(clamping: column.rounded(.down))))
            let down = max(0, min(bitmap.height - 1, Int(clamping: row.rounded(.down))))
            return bitmap.colours[down * bitmap.width + across]
        }
    }

    /// The first pixel of the canvas the two give different colours.
    private static func differs(_ new: CanvasSource, _ old: CanvasSource) -> String? {
        for y in 0..<canvas.height {
            for x in 0..<canvas.width where new.colour(x, y) != old.colour(x, y) { return "(\(x), \(y))" }
        }
        return nil
    }
}
