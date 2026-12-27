//  🖥️ TUI — A Terminal UI framework for Swift
//  CanvasRaster.swift
//
//  The pixels a `GraphicsContext` paints into: a grid of RGBA, what a polygon
//  covers of it, and how a colour lands on what is already there.
//
//  Created by Wade Tregaskis
//  License: MIT

#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import TUICore

/// One pixel: encoded sRGB channels and a straight alpha.
struct CanvasRGBA: Equatable, Sendable {
    var red: UInt8
    var green: UInt8
    var blue: UInt8
    var alpha: UInt8

    static let clear = Self(red: 0, green: 0, blue: 0, alpha: 0)

    /// This colour at `share` of its alpha.
    func fading(_ share: Double) -> Self {
        var faded = self
        faded.alpha = UInt8(clamping: Int(clamping: (Double(alpha) * share).rounded()))
        return faded
    }
}

/// What a draw paints with, asked for its colour at a pixel of the grid.
enum CanvasSource {
    case flat(CanvasRGBA)
    case byRow((_ y: Int) -> CanvasRGBA)
    case byColumn([CanvasRGBA], fallback: (_ x: Int) -> CanvasRGBA)
    case sampled((_ x: Int, _ y: Int) -> CanvasRGBA)
    case blocks(CanvasBlocks)

    /// This source with each colour through `transform`.
    func mapped(_ transform: @escaping (CanvasRGBA) -> CanvasRGBA) -> Self {
        switch self {
        case .flat(let colour): .flat(transform(colour))
        case .byRow(let row): .byRow { transform(row($0)) }
        case .byColumn(let columns, let fallback):
            .byColumn(columns.map(transform), fallback: { transform(fallback($0)) })
        case .sampled(let sample): .sampled { transform(sample($0, $1)) }
        case .blocks(let blocks):
            if let mapped = blocks.mapped(transform) { .blocks(mapped) } else { .sampled { transform(blocks.colour($0, $1)) } }
        }
    }
}

/// Which pixels a clip keeps, and how much of each, once and for all: a new
/// clip is a new mask, so a context's copies can share one.
final class CanvasMask {
    let width: Int
    let height: Int
    private(set) var alpha: [UInt8]
    /// The pixels the mask keeps any of, `minX..<maxX` × `minY..<maxY`.
    private(set) var bounds = (minX: 0, minY: 0, maxX: 0, maxY: 0)

    /// A mask from per-pixel shares, intersected with what `previous` kept.
    init(width: Int, height: Int, previous: CanvasMask?, share: (_ x: Int, _ y: Int) -> Double) {
        self.width = width
        self.height = height
        alpha = [UInt8](repeating: 0, count: width * height)
        var seen = (minX: width, minY: height, maxX: 0, maxY: 0)
        for y in 0..<height {
            // The row's first and last pixel kept, to widen the bounds by once.
            var row = (minX: width, maxX: 0)
            for x in 0..<width {
                let index = y * width + x
                let kept = share(x, y) * Double(previous?.alpha[index] ?? 255)
                guard kept > 0 else { continue }
                alpha[index] = UInt8(clamping: Int(clamping: min(255, kept.rounded())))
                if row.minX == width { row.minX = x }
                row.maxX = x + 1
            }
            guard row.minX < row.maxX else { continue }
            seen = (min(seen.minX, row.minX), min(seen.minY, y), max(seen.maxX, row.maxX), y + 1)
        }
        if seen.minX < seen.maxX { bounds = seen }
    }

    /// The mean share kept over the block of pixels of cell (`column`, `row`).
    func meanShare(column: Int, row: Int, across: Int, down: Int) -> Double {
        var sum = 0
        for y in (row * down)..<((row + 1) * down) {
            for x in (column * across)..<((column + 1) * across) { sum += Int(alpha[y * width + x]) }
        }
        return Double(sum) / Double(across * down * 255)
    }

    private struct ClipScan {
        let polygons: [[CGPoint]]
        let evenOdd: Bool
        let samples: Int
        let keptShare: [Double]
        let keptByte: [UInt8]
        let width: Int
        let height: Int
        let polyBox: (minX: Int, minY: Int, maxX: Int, maxY: Int)?
        let previous: CanvasMask?
    }

    /// A mask from `polygons` in pixel coordinates, scanned only over the
    /// polygons' bounding box via ``CoverageScan`` rather than the whole raster.
    init(
        polygons: [[CGPoint]], evenOdd: Bool, antialiased: Bool, inverse: Bool,
        width: Int, height: Int, previous: CanvasMask?
    ) {
        self.width = width
        self.height = height
        let samples = 4
        let whole = samples * samples
        let keptShare = (0...whole).map { count -> Double in
            var share = Double(count) / Double(whole)
            if !antialiased { share = share >= 0.5 ? 1 : 0 }
            return inverse ? 1 - share : share
        }
        let keptByte = keptShare.map { UInt8(clamping: Int(clamping: min(255, ($0 * 255).rounded()))) }
        let scan = ClipScan(
            polygons: polygons, evenOdd: evenOdd, samples: samples, keptShare: keptShare, keptByte: keptByte,
            width: width, height: height, polyBox: CanvasRaster.pixelBox(of: polygons, width: width, height: height),
            previous: previous)

        if !inverse {
            var buffer = [UInt8](repeating: 0, count: width * height)
            let newBounds = Self.fillNormalClip(into: &buffer, scan: scan)
            alpha = buffer
            bounds = newBounds
        } else {
            let (buffer, newBounds) = Self.fillInverseClip(scan: scan)
            alpha = buffer
            bounds = newBounds
        }
    }

    private static func fillNormalClip(
        into buffer: inout [UInt8], scan: ClipScan
    ) -> (minX: Int, minY: Int, maxX: Int, maxY: Int) {
        guard let polyBox = scan.polyBox else { return (0, 0, 0, 0) }
        let box: (minX: Int, minY: Int, maxX: Int, maxY: Int)
        if let prev = scan.previous {
            let b = (
                minX: max(polyBox.minX, prev.bounds.minX), minY: max(polyBox.minY, prev.bounds.minY),
                maxX: min(polyBox.maxX, prev.bounds.maxX), maxY: min(polyBox.maxY, prev.bounds.maxY))
            guard b.minX < b.maxX, b.minY < b.maxY else { return (0, 0, 0, 0) }
            box = b
        } else {
            box = polyBox
        }
        let shifted = scan.polygons.map {
            $0.map { CGPoint(x: $0.x - CGFloat(box.minX), y: $0.y - CGFloat(box.minY)) }
        }
        var seen = (minX: scan.width, minY: scan.height, maxX: 0, maxY: 0)
        buffer.withUnsafeMutableBufferPointer { dst in
            CoverageScan.rows(
                of: shifted, evenOdd: scan.evenOdd, width: box.maxX - box.minX, height: box.maxY - box.minY,
                samples: scan.samples
            ) { localY, runs in
                let y = box.minY + localY
                let rowBase = y * scan.width + box.minX
                var rowBounds = (minX: scan.width, maxX: 0)
                for run in runs where scan.keptShare[run.count] > 0 {
                    if let prev = scan.previous {
                        let share = scan.keptShare[run.count]
                        for localX in run.pixels {
                            let index = rowBase + localX
                            let kept = share * Double(prev.alpha[index])
                            guard kept > 0 else { continue }
                            unsafe dst[index] = UInt8(clamping: Int(clamping: min(255, kept.rounded())))
                            let x = box.minX + localX
                            if rowBounds.minX == scan.width { rowBounds.minX = x }
                            rowBounds.maxX = x + 1
                        }
                    } else {
                        unsafe dst[(rowBase + run.pixels.lowerBound)..<(rowBase + run.pixels.upperBound)]
                            .update(repeating: scan.keptByte[run.count])
                        if rowBounds.minX == scan.width { rowBounds.minX = box.minX + run.pixels.lowerBound }
                        rowBounds.maxX = box.minX + run.pixels.upperBound
                    }
                }
                if rowBounds.minX < rowBounds.maxX {
                    seen = (min(seen.minX, rowBounds.minX), min(seen.minY, y), max(seen.maxX, rowBounds.maxX), y + 1)
                }
            }
        }
        return seen.minX < seen.maxX ? seen : (0, 0, 0, 0)
    }

    private static func fillInverseClip(
        scan: ClipScan
    ) -> ([UInt8], (minX: Int, minY: Int, maxX: Int, maxY: Int)) {
        if let prev = scan.previous {
            var buffer = prev.alpha
            let prevBounds = prev.bounds
            guard prevBounds.minX < prevBounds.maxX, prevBounds.minY < prevBounds.maxY else {
                return (buffer, (0, 0, 0, 0))
            }
            guard let polyBox = scan.polyBox else { return (buffer, prevBounds) }
            let overlap = (
                minX: max(polyBox.minX, prevBounds.minX), minY: max(polyBox.minY, prevBounds.minY),
                maxX: min(polyBox.maxX, prevBounds.maxX), maxY: min(polyBox.maxY, prevBounds.maxY))
            guard overlap.minX < overlap.maxX, overlap.minY < overlap.maxY else { return (buffer, prevBounds) }
            let shifted = scan.polygons.map {
                $0.map { CGPoint(x: $0.x - CGFloat(overlap.minX), y: $0.y - CGFloat(overlap.minY)) }
            }
            buffer.withUnsafeMutableBufferPointer { dst in
                CoverageScan.rows(
                    of: shifted, evenOdd: scan.evenOdd, width: overlap.maxX - overlap.minX,
                    height: overlap.maxY - overlap.minY, samples: scan.samples
                ) { localY, runs in
                    let rowBase = (overlap.minY + localY) * scan.width + overlap.minX
                    for run in runs where scan.keptShare[run.count] < 1 {
                        let share = scan.keptShare[run.count]
                        if share == 0 {
                            unsafe dst[(rowBase + run.pixels.lowerBound)..<(rowBase + run.pixels.upperBound)]
                                .update(repeating: 0)
                        } else {
                            for localX in run.pixels {
                                let index = rowBase + localX
                                let kept = share * Double(prev.alpha[index])
                                unsafe dst[index] = kept > 0
                                    ? UInt8(clamping: Int(clamping: min(255, kept.rounded()))) : 0
                            }
                        }
                    }
                }
            }
            return (buffer, computeBounds(of: buffer, width: scan.width, within: prevBounds))
        }
        var buffer = [UInt8](repeating: 255, count: scan.width * scan.height)
        guard scan.width > 0, scan.height > 0 else { return (buffer, (0, 0, 0, 0)) }
        guard let polyBox = scan.polyBox else { return (buffer, (0, 0, scan.width, scan.height)) }
        let shifted = scan.polygons.map {
            $0.map { CGPoint(x: $0.x - CGFloat(polyBox.minX), y: $0.y - CGFloat(polyBox.minY)) }
        }
        buffer.withUnsafeMutableBufferPointer { dst in
            CoverageScan.rows(
                of: shifted, evenOdd: scan.evenOdd, width: polyBox.maxX - polyBox.minX,
                height: polyBox.maxY - polyBox.minY, samples: scan.samples
            ) { localY, runs in
                let rowBase = (polyBox.minY + localY) * scan.width + polyBox.minX
                for run in runs where scan.keptShare[run.count] < 1 {
                    unsafe dst[(rowBase + run.pixels.lowerBound)..<(rowBase + run.pixels.upperBound)]
                        .update(repeating: scan.keptByte[run.count])
                }
            }
        }
        // Over the whole canvas, whether or not the shape's box reaches its
        // top and bottom: a row outside the box is kept whole and one inside
        // may be cleared whole. (A box short of either edge was answered with
        // the whole canvas, so a shape that cleared the bottom rows still
        // gave them as bounds.)
        return (buffer, computeBounds(of: buffer, width: scan.width, within: (0, 0, scan.width, scan.height)))
    }

    /// Tight bounding box of non-zero entries in `alpha` within `region`.
    private static func computeBounds(
        of alpha: [UInt8], width: Int, within region: (minX: Int, minY: Int, maxX: Int, maxY: Int)
    ) -> (minX: Int, minY: Int, maxX: Int, maxY: Int) {
        var seen = (minX: region.maxX, minY: region.maxY, maxX: 0, maxY: 0)
        alpha.withUnsafeBufferPointer { buf in
            for y in region.minY..<region.maxY {
                let rowStart = y * width
                var first = region.minX
                while first < region.maxX, unsafe buf[rowStart + first] == 0 { first += 1 }
                guard first < region.maxX else { continue }
                var last = region.maxX - 1
                while last > first, unsafe buf[rowStart + last] == 0 { last -= 1 }
                seen = (min(seen.minX, first), min(seen.minY, y), max(seen.maxX, last + 1), y + 1)
            }
        }
        return seen.minX < seen.maxX ? seen : (0, 0, 0, 0)
    }
}

/// A rectangle of pixels: what `GraphicsContext` paints into, one for the
/// canvas and one for each layer.
///
/// A class because a context's copies draw into one destination, as SwiftUI's
/// do. Channels are straight alpha, which is what a terminal's picture is sent
/// in; they blend in encoded sRGB unless the canvas asked for linear light
/// (`ColorRenderingMode`), matching `Opacity as composition`, rule 5.
final class CanvasRaster {
    let width: Int
    let height: Int
    /// Four bytes a pixel — red, green, blue, alpha — row by row.
    private(set) var bytes: [UInt8]
    /// Whether colours decode to linear light to mix.
    let isLinear: Bool
    /// Where anything has been written, so that finding the clear cells costs
    /// what was drawn rather than the whole grid (``clearCells(grid:columns:rows:)``).
    private(set) var touched: TouchedTiles

    /// A grid of `width` × `height` pixels of `fill`.
    init(width: Int, height: Int, fill: CanvasRGBA = .clear, isLinear: Bool = false) {
        self.width = max(0, width)
        self.height = max(0, height)
        self.isLinear = isLinear
        bytes = [UInt8](repeating: 0, count: self.width * self.height * 4)
        touched = TouchedTiles(width: self.width, height: self.height)
        guard fill != .clear else { return }
        touched.markAll()
        bytes.withUnsafeMutableBytes { unsafe $0.fill(0..<(self.width * self.height), with: fill) }
    }

    /// The pixel at (`x`, `y`), or clear outside the grid.
    subscript(x: Int, y: Int) -> CanvasRGBA {
        guard x >= 0, y >= 0, x < width, y < height else { return .clear }
        return load(at: (y * width + x) * 4)
    }

    // Profiled (fun's Starhive, 45 sprites on a 936 × 648 picture, debug):
    // reading every cell took 500–595 of 2,740 main-thread samples, for a canvas
    // nearly all clear.
    /// For each cell of a grid `columns` × `rows` cells of `grid` pixels each,
    /// row by row, whether every pixel of it is clear; a pixel past the raster
    /// is.
    ///
    /// Only the cells under a tile something wrote to are read (``TouchedTiles``):
    /// the rest have held clear since the raster was made. A cell is given up at
    /// its first pixel that is not clear.
    func clearCells(grid: (across: Int, down: Int), columns: Int, rows: Int) -> [Bool] {
        let columns = max(0, columns)
        let rows = max(0, rows)
        var clear = [Bool](repeating: true, count: columns * rows)
        // A cell of no pixels is clear, as is every cell where nothing was written.
        guard grid.across > 0, grid.down > 0, !touched.tiles.isEmpty || touched.everywhere else { return clear }
        bytes.withUnsafeBufferPointer { bytes in
            func isClear(column: Int, row: Int) -> Bool {
                let xs = min(width, column * grid.across)..<min(width, (column + 1) * grid.across)
                for y in min(height, row * grid.down)..<min(height, (row + 1) * grid.down) {
                    for x in xs where unsafe bytes[(y * width + x) * 4 + 3] > 0 { return false }
                }
                return true
            }
            guard !touched.everywhere else {
                for row in 0..<rows {
                    for column in 0..<columns { clear[row * columns + column] = isClear(column: column, row: row) }
                }
                return
            }
            // A cell under two tiles is read once.
            var read = [Bool](repeating: false, count: columns * rows)
            for tile in touched.tiles {
                let pixels = touched.pixels(of: tile)
                // The cells the tile's pixels lie in; none past the grid's.
                let first = (column: pixels.x.lowerBound / grid.across, row: pixels.y.lowerBound / grid.down)
                let last = (
                    column: min(columns, (pixels.x.upperBound - 1) / grid.across + 1),
                    row: min(rows, (pixels.y.upperBound - 1) / grid.down + 1)
                )
                guard first.column < last.column, first.row < last.row else { continue }
                for row in first.row..<last.row {
                    for column in first.column..<last.column where !read[row * columns + column] {
                        read[row * columns + column] = true
                        clear[row * columns + column] = isClear(column: column, row: row)
                    }
                }
            }
        }
        return clear
    }

    /// Whether every pixel is opaque.
    var isOpaque: Bool {
        // A tile nothing wrote to is clear.
        guard touched.everywhere || touched.tiles.count == touched.count else { return false }
        // A row's pixels all at once, as most pictures are opaque and then
        // every pixel is read. What a row's bytes have in common has every bit
        // of an alpha where each of its alphas is 255.
        let colours = CanvasRGBA(red: 255, green: 255, blue: 255, alpha: 0).pattern
        return bytes.withUnsafeBytes { bytes in
            (0..<height).allSatisfy { row in
                let start = row * width * 4
                guard let pixels = unsafe UnsafeRawBufferPointer(rebasing: bytes[start..<(start + width * 4)]).baseAddress else { return true }
                var common = UInt32.max
                for pixel in 0..<width { unsafe common &= pixels.loadUnaligned(fromByteOffset: pixel &* 4, as: UInt32.self) }
                return common | colours == .max
            }
        }
    }

    /// Replaces the pixels, `transform` asked for each — what a filter does.
    /// When `preservingClear` is true, untouched tiles (guaranteed clear) are
    /// skipped and `touched` stays restricted to the tiles already written.
    func transformPixels(
        preservingClear: Bool = false,
        _ transform: (_ x: Int, _ y: Int, CanvasRGBA) -> CanvasRGBA
    ) {
        if preservingClear && !touched.everywhere {
            for tile in touched.tiles {
                let box = touched.pixels(of: tile)
                for y in box.y {
                    for x in box.x {
                        let index = (y * width + x) * 4
                        store(transform(x, y, load(at: index)), at: index)
                    }
                }
            }
            return
        }
        touched.markAll()
        for y in 0..<height {
            for x in 0..<width {
                let index = (y * width + x) * 4
                store(transform(x, y, load(at: index)), at: index)
            }
        }
    }

    /// Replaces the pixels within `xRange` × `yRange` and marks only those
    /// tiles as touched.
    func transformPixels(
        inX xRange: Range<Int>, y yRange: Range<Int>,
        _ transform: (_ x: Int, _ y: Int, CanvasRGBA) -> CanvasRGBA
    ) {
        guard !xRange.isEmpty, !yRange.isEmpty else { return }
        touched.mark(x: xRange, y: yRange)
        for y in yRange {
            for x in xRange {
                let index = (y * width + x) * 4
                store(transform(x, y, load(at: index)), at: index)
            }
        }
    }

    @inline(__always) private func load(at index: Int) -> CanvasRGBA {
        CanvasRGBA(red: bytes[index], green: bytes[index + 1], blue: bytes[index + 2], alpha: bytes[index + 3])
    }

    @inline(__always) private func store(_ colour: CanvasRGBA, at index: Int) {
        bytes[index] = colour.red
        bytes[index + 1] = colour.green
        bytes[index + 2] = colour.blue
        bytes[index + 3] = colour.alpha
    }

    // MARK: Painting

    /// Paints `polygons`, in pixel coordinates, with `source`.
    ///
    /// Only the polygons' bounding box of the grid is walked, so a small shape
    /// on a large canvas costs what a small shape costs (``CoverageScan``).
    func paint(
        polygons: [[CGPoint]], evenOdd: Bool, antialiased: Bool, source: CanvasSource, opacity: Double,
        mode: GraphicsContext.BlendMode, clip: CanvasMask?
    ) {
        guard let box = Self.pixelBox(of: polygons, width: width, height: height) else { return }
        touched.mark(x: box.minX..<box.maxX, y: box.minY..<box.maxY)
        let shifted = polygons.map { polygon in
            polygon.map { CGPoint(x: $0.x - CGFloat(box.minX), y: $0.y - CGFloat(box.minY)) }
        }
        let boxWidth = box.maxX - box.minX
        let boxHeight = box.maxY - box.minY
        let samples = Self.samplesPerSide(pixelsInBox: boxWidth * boxHeight)
        // How strongly a pixel is painted by its count, worked out once a count
        // rather than once a pixel: a count is at most a pixel's samples.
        let whole = Double(samples * samples)
        let strengths = (0...(samples * samples)).map { count in
            let share = Double(count) / whole
            return (antialiased ? share : share >= 0.5 ? 1 : 0) * opacity
        }
        // The runs are painted as they are found, so no pixel's count is kept.
        let kept = clip?.alpha
        let job = ScanJob(
            shifted: shifted, evenOdd: evenOdd, box: box, samples: samples,
            strengths: strengths, mode: mode, kept: kept)
        switch source {
        case .flat(let colour):
            // Laid normally in encoded sRGB, a clear colour changes nothing.
            guard mode != .normal || colour.alpha > 0 || isLinear else { return }
            var paint = CanvasFlatPaint(colour, strengths: strengths, mode: mode, isLinear: isLinear)
            bytes.withUnsafeMutableBytes { bytes in
                CoverageScan.rows(of: shifted, evenOdd: evenOdd, width: boxWidth, height: boxHeight, samples: samples) { row, runs in
                    let start = (box.minY + row) * width + box.minX
                    for run in runs {
                        let pixels = (start + run.pixels.lowerBound)..<(start + run.pixels.upperBound)
                        unsafe paint.lay(over: pixels, count: run.count, of: bytes, kept: kept)
                    }
                }
            }
        case .byRow(let rowColour):
            paintByRow(job, rowColour: rowColour)
        case .byColumn(let columns, let fallback):
            paintByColumn(job, columns: columns, fallback: fallback)
        case .sampled(let sample):
            bytes.withUnsafeMutableBytes { bytes in
                CoverageScan.rows(of: shifted, evenOdd: evenOdd, width: boxWidth, height: boxHeight, samples: samples) { row, runs in
                    let y = box.minY + row
                    for run in runs where strengths[run.count] > 0 {
                        for x in (box.minX + run.pixels.lowerBound)..<(box.minX + run.pixels.upperBound) {
                            let share = strengths[run.count] * Self.share(keptBy: kept, at: y * width + x)
                            guard share > 0 else { continue }
                            unsafe bytes.lay(sample(x, y), at: y * width + x, share: share, mode: mode, isLinear: isLinear)
                        }
                    }
                }
            }
        case .blocks(let blocks):
            bytes.withUnsafeMutableBytes { bytes in
                CoverageScan.rows(of: shifted, evenOdd: evenOdd, width: boxWidth, height: boxHeight, samples: samples) { row, runs in
                    let y = box.minY + row
                    for run in runs where strengths[run.count] > 0 {
                        let strength = strengths[run.count]
                        let xs = (box.minX + run.pixels.lowerBound)..<(box.minX + run.pixels.upperBound)
                        blocks.runs(of: xs, y: y) { xs, colour in
                            // As `lay(_:at:share:mode:isLinear:)` has it, a run at a time.
                            if mode == .normal, colour.alpha == 0, !isLinear { return }
                            if mode == .normal, colour.alpha == 255, strength >= 1, kept == nil {
                                unsafe bytes.fill((y * width + xs.lowerBound)..<(y * width + xs.upperBound), with: colour)
                                return
                            }
                            for pixel in (y * width + xs.lowerBound)..<(y * width + xs.upperBound) {
                                let share = strength * Self.share(keptBy: kept, at: pixel)
                                unsafe bytes.lay(colour, at: pixel, share: share, mode: mode, isLinear: isLinear)
                            }
                        }
                    }
                }
            }
        }
    }

    // Measured in SwiftUI on macOS 15.8, for a layer and for a filtered fill.
    /// Lays `layer`, a raster of this size, over this one at `opacity`: all of
    /// it, so a mode that keeps only what the layer covers clears the rest, as
    /// far as the clip goes.
    func paint(layer: CanvasRaster, opacity: Double, mode: GraphicsContext.BlendMode, clip: CanvasMask?) {
        guard layer.width == width, layer.height == height else { return }
        let clears = mode.clearsUnderClearPixels
        if !clears && !layer.touched.everywhere {
            guard !layer.touched.tiles.isEmpty else { return }
            touched.mark(layer.touched)
            let kept = clip?.alpha
            layer.bytes.withUnsafeBytes { layerBytes in
                bytes.withUnsafeMutableBytes { bytes in
                    for tile in layer.touched.tiles {
                        let box = layer.touched.pixels(of: tile)
                        for row in box.y {
                            for column in box.x {
                                let pixel = row * width + column
                                let colour = unsafe CanvasRGBA(
                                    pattern: layerBytes.loadUnaligned(fromByteOffset: pixel * 4, as: UInt32.self))
                                guard colour.alpha > 0 else { continue }
                                let share = opacity * Self.share(keptBy: kept, at: pixel)
                                unsafe bytes.lay(colour, at: pixel, share: share, mode: mode, isLinear: isLinear)
                            }
                        }
                    }
                }
            }
            return
        }
        if clears { touched.markAll() } else { touched.mark(layer.touched) }
        let kept = clip?.alpha
        layer.bytes.withUnsafeBytes { layer in
            bytes.withUnsafeMutableBytes { bytes in
                for pixel in 0..<(width * height) {
                    let colour = unsafe CanvasRGBA(pattern: layer.loadUnaligned(fromByteOffset: pixel * 4, as: UInt32.self))
                    // Most of a layer is commonly clear.
                    guard colour.alpha > 0 || clears else { continue }
                    let share = opacity * Self.share(keptBy: kept, at: pixel)
                    unsafe bytes.lay(colour, at: pixel, share: share, mode: mode, isLinear: isLinear)
                }
            }
        }
    }

    /// Lays `picture` over this one pixel for pixel, its first at (`x`, `y`);
    /// what falls outside is left out.
    func paint(_ picture: ImagePaintPixels, x: Int, y: Int, opacity: Double, mode: GraphicsContext.BlendMode, clip: CanvasMask?) {
        let (left, right) = (max(0, x), min(width, x + picture.width))
        let (top, bottom) = (max(0, y), min(height, y + picture.height))
        guard left < right, top < bottom else { return }
        touched.mark(x: left..<right, y: top..<bottom)
        let kept = clip?.alpha
        bytes.withUnsafeMutableBytes { bytes in
            for row in top..<bottom {
                for column in left..<right {
                    let share = opacity * Self.share(keptBy: kept, at: row * width + column)
                    let colour = picture.pixel(x: column - x, y: row - y)
                    unsafe bytes.lay(colour, at: row * width + column, share: share, mode: mode, isLinear: isLinear)
                }
            }
        }
    }

    /// Paints one pixel, `share` of the way: a raw write, past any polygon.
    func paintPixel(x: Int, y: Int, source: CanvasSource, opacity: Double, mode: GraphicsContext.BlendMode, clip: CanvasMask?) {
        guard x >= 0, y >= 0, x < width, y < height else { return }
        touched.mark(x: x..<(x + 1), y: y..<(y + 1))
        let share = opacity * Self.share(keptBy: clip?.alpha, at: y * width + x)
        guard share > 0 else { return }
        let colour = source.colour(x, y)
        bytes.withUnsafeMutableBytes { unsafe $0.lay(colour, at: y * width + x, share: share, mode: mode, isLinear: isLinear) }
    }

    private struct ScanJob {
        let shifted: [[CGPoint]]
        let evenOdd: Bool
        let box: (minX: Int, minY: Int, maxX: Int, maxY: Int)
        let samples: Int
        let strengths: [Double]
        let mode: GraphicsContext.BlendMode
        let kept: [UInt8]?
        var boxWidth: Int { box.maxX - box.minX }
        var boxHeight: Int { box.maxY - box.minY }
    }

    private func paintByRow(_ job: ScanJob, rowColour: (_ y: Int) -> CanvasRGBA) {
        bytes.withUnsafeMutableBytes { bytes in
            CoverageScan.rows(
                of: job.shifted, evenOdd: job.evenOdd, width: job.boxWidth, height: job.boxHeight, samples: job.samples
            ) { row, runs in
                let y = job.box.minY + row
                let colour = rowColour(y)
                if job.mode == .normal, colour.alpha == 0, !isLinear { return }
                let start = y * width + job.box.minX
                for run in runs where job.strengths[run.count] > 0 {
                    let strength = job.strengths[run.count]
                    let pixels = (start + run.pixels.lowerBound)..<(start + run.pixels.upperBound)
                    if job.mode == .normal, colour.alpha == 255, strength >= 1, job.kept == nil {
                        unsafe bytes.fill(pixels, with: colour)
                    } else {
                        for pixel in pixels {
                            let share = strength * Self.share(keptBy: job.kept, at: pixel)
                            guard share > 0 else { continue }
                            unsafe bytes.lay(colour, at: pixel, share: share, mode: job.mode, isLinear: isLinear)
                        }
                    }
                }
            }
        }
    }

    private func paintByColumn(_ job: ScanJob, columns: [CanvasRGBA], fallback: (_ x: Int) -> CanvasRGBA) {
        var slice: [CanvasRGBA] = []
        slice.reserveCapacity(job.boxWidth)
        var packed: [UInt8] = []
        packed.reserveCapacity(job.boxWidth * 4)
        var allOpaque = true
        for x in job.box.minX..<job.box.maxX {
            let colour = x >= 0 && x < columns.count ? columns[x] : fallback(x)
            slice.append(colour)
            packed.append(colour.red)
            packed.append(colour.green)
            packed.append(colour.blue)
            packed.append(colour.alpha)
            if colour.alpha != 255 { allOpaque = false }
        }
        packed.withUnsafeBytes { packedBytes in
            bytes.withUnsafeMutableBytes { bytes in
                CoverageScan.rows(
                    of: job.shifted, evenOdd: job.evenOdd, width: job.boxWidth, height: job.boxHeight,
                    samples: job.samples
                ) { row, runs in
                    let y = job.box.minY + row
                    let rowStart = y * width + job.box.minX
                    for run in runs where job.strengths[run.count] > 0 {
                        let strength = job.strengths[run.count]
                        if job.mode == .normal, allOpaque, strength >= 1, job.kept == nil,
                            let dstBase = bytes.baseAddress, let srcBase = packedBytes.baseAddress
                        {
                            let count = run.pixels.upperBound - run.pixels.lowerBound
                            unsafe dstBase.advanced(by: (rowStart + run.pixels.lowerBound) * 4)
                                .copyMemory(from: srcBase.advanced(by: run.pixels.lowerBound * 4), byteCount: count * 4)
                            continue
                        }
                        for localX in run.pixels {
                            let pixel = rowStart + localX
                            let share = strength * Self.share(keptBy: job.kept, at: pixel)
                            guard share > 0 else { continue }
                            unsafe bytes.lay(slice[localX], at: pixel, share: share, mode: job.mode, isLinear: isLinear)
                        }
                    }
                }
            }
        }
    }

    /// The share of `pixel` that a clip of shares `kept` keeps: all, with none.
    @inline(__always) private static func share(keptBy kept: [UInt8]?, at pixel: Int) -> Double {
        guard let kept else { return 1 }
        return Double(kept[pixel]) / 255
    }

    // MARK: Geometry

    /// The pixels of a grid `polygons` may touch, or `nil` for none. A point
    /// that is not finite is left to ``CoverageScan``, which skips its edges.
    static func pixelBox(
        of polygons: [[CGPoint]], width: Int, height: Int
    ) -> (minX: Int, minY: Int, maxX: Int, maxY: Int)? {
        var box = (minX: CGFloat.infinity, minY: CGFloat.infinity, maxX: -CGFloat.infinity, maxY: -CGFloat.infinity)
        for polygon in polygons {
            for point in polygon where point.x.isFinite && point.y.isFinite {
                box = (min(box.minX, point.x), min(box.minY, point.y), max(box.maxX, point.x), max(box.maxY, point.y))
            }
        }
        // Held to the grid while still floats: a far-off point lies past any
        // `Int`.
        let minX = Int(clamping: max(0, min(Double(width), Double(box.minX.rounded(.down)))))
        let minY = Int(clamping: max(0, min(Double(height), Double(box.minY.rounded(.down)))))
        let maxX = Int(clamping: max(0, min(Double(width), Double(box.maxX.rounded(.up)))))
        let maxY = Int(clamping: max(0, min(Double(height), Double(box.maxY.rounded(.up)))))
        guard box.minX <= box.maxX, minX < maxX, minY < maxY else { return nil }
        return (minX, minY, maxX, maxY)
    }

    /// The sample points along a pixel's side: four, as a shape's half blocks
    /// are measured at, and two over the many pixels of a terminal's picture,
    /// where a pixel is too small to see the difference and a fill would pay
    /// for it four times over.
    private static func samplesPerSide(pixelsInBox: Int) -> Int {
        pixelsInBox > 40_000 ? 2 : 4
    }
}
