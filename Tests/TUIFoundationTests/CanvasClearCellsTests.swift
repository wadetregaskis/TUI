//  🖥️ TUI — A Terminal UI framework for Swift
//  CanvasClearCellsTests.swift
//
//  A canvas's raster keeps which tiles of its pixels anything wrote to, and
//  finds its clear cells, and whether it is opaque, from those alone. The
//  answers must be the ones reading every pixel gave, for any paints: that
//  reading is kept here as the oracle.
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
@Suite("Canvas clear cells: what reading every pixel says")
struct CanvasClearCellsTests {
    @Test("Random paints on a clear raster leave the clear cells a full read finds", arguments: 0..<4)
    func clearCellsMatchAFullRead(batch: Int) {
        var random = ScanRandom(seed: 0xC1EA_0000 + UInt64(batch))
        for _ in 0..<40 {
            let (width, height) = (1 + Int(random.next() % 70), 1 + Int(random.next() % 60))
            let raster = CanvasRaster(width: width, height: height)
            for _ in 0..<Int(random.next() % 6) { Self.paintSomething(on: raster, random: &random) }
            for _ in 0..<4 {
                let grid = (across: Int(random.next() % 10), down: Int(random.next() % 19))
                // A grid that covers the raster, falls short of it or reaches past it.
                let columns = grid.across == 0 ? Int(random.next() % 8) : width / grid.across + Int(random.next() % 3) - 1
                let rows = grid.down == 0 ? Int(random.next() % 8) : height / grid.down + Int(random.next() % 3) - 1
                #expect(
                    raster.clearCells(grid: grid, columns: columns, rows: rows)
                        == Self.fullRead(raster, grid: grid, columns: columns, rows: rows),
                    "\(width) × \(height) pixels, \(columns) × \(rows) cells of \(grid)")
            }
            #expect(raster.isOpaque == Self.everyPixelOpaque(raster), "\(width) × \(height)")
        }
    }

    @Test("A raster made of a colour, or painted whole, is read whole")
    func filledAndTransformedRasters() {
        var random = ScanRandom(seed: 0xF111)
        let filled = CanvasRaster(width: 20, height: 12, fill: CanvasRGBA(red: 1, green: 2, blue: 3, alpha: 255))
        #expect(filled.isOpaque)
        #expect(filled.clearCells(grid: (3, 4), columns: 7, rows: 3) == Self.fullRead(filled, grid: (3, 4), columns: 7, rows: 3))
        let transformed = CanvasRaster(width: 20, height: 12)
        transformed.transformPixels { x, y, _ in
            (x + y).isMultiple(of: 7) ? CanvasRGBA(red: 9, green: 9, blue: 9, alpha: 40) : .clear
        }
        #expect(transformed.clearCells(grid: (3, 4), columns: 7, rows: 3) == Self.fullRead(transformed, grid: (3, 4), columns: 7, rows: 3))
        Self.paintSomething(on: transformed, random: &random)
        #expect(transformed.clearCells(grid: (2, 5), columns: 10, rows: 3) == Self.fullRead(transformed, grid: (2, 5), columns: 10, rows: 3))
    }

    @Test("Untouched, a raster is clear in every cell and not opaque")
    func untouched() {
        let raster = CanvasRaster(width: 30, height: 20)
        #expect(raster.clearCells(grid: (9, 18), columns: 4, rows: 2).allSatisfy { $0 })
        #expect(!raster.isOpaque)
    }

    // MARK: Paints

    /// One paint of a random kind: a path, a pixel, or a layer of either laid
    /// over it.
    private static func paintSomething(on raster: CanvasRaster, random: inout ScanRandom) {
        let colour = CanvasRGBA(
            red: UInt8(truncatingIfNeeded: random.next()), green: 40, blue: 90,
            alpha: [255, 255, 128, 1, 0][Int(random.next() % 5)])
        let opacity = [1, 1, 0.5, 0.001, 0][Int(random.next() % 5)]
        switch random.next() % 4 {
        case 0:
            raster.paintPixel(
                x: Int(random.next() % UInt64(raster.width + 4)) - 2, y: Int(random.next() % UInt64(raster.height + 4)) - 2,
                source: .flat(colour), opacity: opacity, mode: .normal, clip: nil)
        case 1:
            let layer = CanvasRaster(width: raster.width, height: raster.height)
            paintSomething(on: layer, random: &random)
            raster.paint(layer: layer, opacity: opacity, mode: .normal, clip: nil)
        default:
            // A small shape, as a sprite is, or one of the oracle's own.
            let polygons: [[CGPoint]]
            if random.next().isMultiple(of: 2) {
                let (x, y) = (CGFloat(random.next() % UInt64(raster.width)), CGFloat(random.next() % UInt64(raster.height)))
                polygons = [[CGPoint(x: x, y: y), CGPoint(x: x + 2.5, y: y), CGPoint(x: x + 2.5, y: y + 1.5), CGPoint(x: x, y: y + 1.5)]]
            } else {
                polygons = ShapeCoverageScanTests.shapePolygons(random: &random, width: raster.width, height: raster.height)
            }
            raster.paint(
                polygons: polygons, evenOdd: false, antialiased: !random.next().isMultiple(of: 3), source: .flat(colour),
                opacity: opacity, mode: [.normal, .copy, .clear, .multiply][Int(random.next() % 4)], clip: nil)
        }
    }

    // MARK: The oracle

    /// The clear cells as they were found before the raster kept its tiles:
    /// every pixel of every cell read.
    private static func fullRead(_ raster: CanvasRaster, grid: (across: Int, down: Int), columns: Int, rows: Int) -> [Bool] {
        var clear = [Bool](repeating: true, count: max(0, columns) * max(0, rows))
        for row in 0..<max(0, rows) {
            for column in 0..<max(0, columns) {
                for y in (row * grid.down)..<((row + 1) * grid.down) {
                    for x in (column * grid.across)..<((column + 1) * grid.across) where raster[x, y].alpha > 0 {
                        clear[row * columns + column] = false
                    }
                }
            }
        }
        return clear
    }

    private static func everyPixelOpaque(_ raster: CanvasRaster) -> Bool {
        (0..<raster.height).allSatisfy { y in (0..<raster.width).allSatisfy { raster[$0, y].alpha == 255 } }
    }

    @Test("ROI-limited blur and clear-preserving transforms match full-canvas results and keep clearCells accurate")
    func roiBlurAndFiltersMatchFullCanvas() {
        let boxes: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
            (20, 12, 8, 6),     // interior
            (0, 0, 5, 4),       // top-left edge
            (58, 28, 6, 4),     // bottom-right edge
        ]
        for (bx, by, bw, bh) in boxes {
            let roi = CanvasRaster(width: 64, height: 32)
            let full = CanvasRaster(width: 64, height: 32)
            let rect = [[
                CGPoint(x: bx, y: by),
                CGPoint(x: bx + bw, y: by),
                CGPoint(x: bx + bw, y: by + bh),
                CGPoint(x: bx, y: by + bh),
            ]]
            let paint = CanvasRGBA(red: 200, green: 120, blue: 60, alpha: 220)
            roi.paint(polygons: rect, evenOdd: false, antialiased: true, source: .flat(paint), opacity: 1, mode: .normal, clip: nil)
            full.paint(polygons: rect, evenOdd: false, antialiased: true, source: .flat(paint), opacity: 1, mode: .normal, clip: nil)
            full.transformPixels { _, _, c in c }  // markAll()

            // Clear-preserving transform stays sparse and matches full transform.
            roi.transformPixels(preservingClear: true) { _, _, c in
                c.alpha > 0 ? CanvasRGBA(red: 255 &- c.red, green: c.green, blue: c.blue, alpha: c.alpha) : c
            }
            full.transformPixels { _, _, c in
                c.alpha > 0 ? CanvasRGBA(red: 255 &- c.red, green: c.green, blue: c.blue, alpha: c.alpha) : c
            }
            #expect(roi.bytes == full.bytes)
            #expect(roi.clearCells(grid: (2, 2), columns: 32, rows: 16) == Self.fullRead(roi, grid: (2, 2), columns: 32, rows: 16))

            for keepingAlpha in [false, true] {
                let roiBlurred = roi.blurred(radius: (across: 2.0, down: 1.5), keepingAlpha: keepingAlpha)
                let fullBlurred = full.blurred(radius: (across: 2.0, down: 1.5), keepingAlpha: keepingAlpha)
                #expect(roiBlurred.bytes == fullBlurred.bytes, "mismatch for box (\(bx),\(by)) keepingAlpha=\(keepingAlpha)")
                #expect(
                    roiBlurred.clearCells(grid: (2, 2), columns: 32, rows: 16)
                        == Self.fullRead(roiBlurred, grid: (2, 2), columns: 32, rows: 16))
            }
        }
    }
}
