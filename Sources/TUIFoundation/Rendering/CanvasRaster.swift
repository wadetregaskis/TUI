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
    case sampled((_ x: Int, _ y: Int) -> CanvasRGBA)

    /// This source with each colour through `transform`.
    func mapped(_ transform: @escaping (CanvasRGBA) -> CanvasRGBA) -> Self {
        switch self {
        case .flat(let colour): .flat(transform(colour))
        case .sampled(let sample): .sampled { transform(sample($0, $1)) }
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

    /// The share of `pixel` kept.
    func share(at index: Int) -> Double { Double(alpha[index]) / 255 }

    /// The mean share kept over the block of pixels of cell (`column`, `row`).
    func meanShare(column: Int, row: Int, across: Int, down: Int) -> Double {
        var sum = 0
        for y in (row * down)..<((row + 1) * down) {
            for x in (column * across)..<((column + 1) * across) { sum += Int(alpha[y * width + x]) }
        }
        return Double(sum) / Double(across * down * 255)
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
    private var touched: TouchedTiles

    /// A grid of `width` × `height` pixels of `fill`.
    init(width: Int, height: Int, fill: CanvasRGBA = .clear, isLinear: Bool = false) {
        self.width = max(0, width)
        self.height = max(0, height)
        self.isLinear = isLinear
        bytes = [UInt8](repeating: 0, count: self.width * self.height * 4)
        touched = TouchedTiles(width: self.width, height: self.height)
        guard fill != .clear else { return }
        touched.markAll()
        store(fill, pixels: 0..<(self.width * self.height))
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
        return stride(from: 3, to: bytes.count, by: 4).allSatisfy { bytes[$0] == 255 }
    }

    /// Replaces the pixels, `transform` asked for each — what a filter does.
    func transformPixels(_ transform: (_ x: Int, _ y: Int, CanvasRGBA) -> CanvasRGBA) {
        touched.markAll()
        for y in 0..<height {
            for x in 0..<width {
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

    /// Stores `colour` in each of `pixels`, four bytes at a time.
    private func store(_ colour: CanvasRGBA, pixels: Range<Int>) {
        // The value whose bytes in memory are red, green, blue, alpha.
        let rgba = UInt32(colour.red) | UInt32(colour.green) << 8 | UInt32(colour.blue) << 16 | UInt32(colour.alpha) << 24
        let pattern = UInt32(littleEndian: rgba)
        bytes.withUnsafeMutableBytes { raw in
            for pixel in pixels { unsafe raw.storeBytes(of: pattern, toByteOffset: pixel * 4, as: UInt32.self) }
        }
    }

    // MARK: Painting

    /// Paints `polygons`, in pixel coordinates, with `source`.
    ///
    /// Only the polygons' bounding box of the grid is walked, so a small shape
    /// on a large canvas costs what a small shape costs (``ShapeCoverage``).
    func paint(
        polygons: [[CGPoint]], evenOdd: Bool, antialiased: Bool, source: CanvasSource, opacity: Double,
        mode: GraphicsContext.BlendMode, clip: CanvasMask?
    ) {
        guard let box = Self.pixelBox(of: polygons, width: width, height: height) else { return }
        touched.mark(x: box.minX..<box.maxX, y: box.minY..<box.maxY)
        let shifted = polygons.map { polygon in
            polygon.map { CGPoint(x: $0.x - CGFloat(box.minX), y: $0.y - CGFloat(box.minY)) }
        }
        let coverage = ShapeCoverage(
            polygons: shifted, evenOdd: evenOdd, width: box.maxX - box.minX, height: box.maxY - box.minY,
            samples: Self.samplesPerSide(pixelsInBox: (box.maxX - box.minX) * (box.maxY - box.minY)))
        // A pixel's share by its count, worked out once a count rather than once
        // a pixel: a count is at most a pixel's samples.
        let whole = Double(coverage.samples * coverage.samples)
        let shares = (0...(coverage.samples * coverage.samples)).map { count in
            let share = Double(count) / whole
            return antialiased ? share : share >= 0.5 ? 1 : 0
        }
        // Where an opaque flat colour, laid normally and unclipped, lands at
        // full strength, `composite` would store it as it is: it is stored so
        // a run at a time, without asking.
        var opaque: CanvasRGBA?
        if case .flat(let colour) = source, colour.alpha == 255, mode == .normal, clip == nil { opaque = colour }
        let replaces = shares.map { opaque != nil && $0 * opacity >= 1 }
        coverage.counts.withUnsafeBufferPointer { counts in
            for y in box.minY..<box.maxY {
                let base = (y - box.minY) * coverage.width - box.minX
                var x = box.minX
                while x < box.maxX {
                    let count = unsafe Int(counts[base + x])
                    if count == 0 {
                        // Nothing covered: the most common pixel of a sparse path's box.
                        x += 1
                        continue
                    }
                    if let opaque, replaces[count] {
                        var end = x + 1
                        while end < box.maxX, unsafe replaces[Int(counts[base + end])] { end += 1 }
                        store(opaque, pixels: (y * width + x)..<(y * width + end))
                        x = end
                        continue
                    }
                    let share = shares[count]
                    if share > 0 {
                        composite(at: y * width + x, source: source, x: x, y: y, share: share * opacity, mode: mode, clip: clip)
                    }
                    x += 1
                }
            }
        }
    }

    /// Lays `layer`, a raster of this size, over this one at `opacity`.
    func paint(layer: CanvasRaster, opacity: Double, mode: GraphicsContext.BlendMode, clip: CanvasMask?) {
        guard layer.width == width, layer.height == height else { return }
        touched.mark(layer.touched)
        // Its alpha read first: most of a layer is commonly clear.
        let drawn = layer.bytes
        for y in 0..<height {
            for x in 0..<width where drawn[(y * width + x) * 4 + 3] > 0 {
                let colour = layer.load(at: (y * width + x) * 4)
                composite(at: y * width + x, source: .flat(colour), x: x, y: y, share: opacity, mode: mode, clip: clip)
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
        for row in top..<bottom {
            for column in left..<right {
                let colour = picture.pixel(x: column - x, y: row - y)
                composite(at: row * width + column, source: .flat(colour), x: column, y: row, share: opacity, mode: mode, clip: clip)
            }
        }
    }

    /// Paints one pixel, `share` of the way: a raw write, past any polygon.
    func paintPixel(x: Int, y: Int, source: CanvasSource, opacity: Double, mode: GraphicsContext.BlendMode, clip: CanvasMask?) {
        guard x >= 0, y >= 0, x < width, y < height else { return }
        touched.mark(x: x..<(x + 1), y: y..<(y + 1))
        composite(at: y * width + x, source: source, x: x, y: y, share: opacity, mode: mode, clip: clip)
    }

    private func composite(
        at pixel: Int, source: CanvasSource, x: Int, y: Int, share: Double, mode: GraphicsContext.BlendMode, clip: CanvasMask?
    ) {
        let kept = share * (clip?.share(at: pixel) ?? 1)
        guard kept > 0 else { return }
        let colour: CanvasRGBA
        switch source {
        case .flat(let flat): colour = flat
        case .sampled(let sample): colour = sample(x, y)
        }
        let index = pixel * 4
        // Nearly every pixel of an opaque shape lands here.
        if mode == .normal, kept >= 1, colour.alpha == 255 {
            store(colour, at: index)
            return
        }
        // Profiled (fun's Toadie in pixels): a sprite's clear pixels, laid normally, were blended one by one, and
        // blending was nearly a third of drawing the board. Clear over anything, in encoded sRGB, is what was there.
        if mode == .normal, colour.alpha == 0, !isLinear { return }
        store(mode.composite(colour, share: kept, over: load(at: index), linear: isLinear), at: index)
    }

    // MARK: Geometry

    /// The pixels of a grid `polygons` may touch, or `nil` for none. A point
    /// that is not finite is left to ``ShapeCoverage``, which skips its edges.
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

// MARK: - Blending

extension GraphicsContext.BlendMode {
    /// `source` laid over `backdrop` by this mode, `share` of the way: the
    /// antialiased edge of a shape, a clip's, a layer's opacity.
    ///
    /// The separable and HSL modes mix as ``TUICore/BlendMode`` does for a view
    /// (W3C compositing: the mixed colour, by the backdrop's alpha, then source
    /// over). The Porter-Duff operators weigh source and backdrop by the pair
    /// `(Fa, Fb)` of their table.
    func composite(_ source: CanvasRGBA, share: Double, over backdrop: CanvasRGBA, linear: Bool) -> CanvasRGBA {
        let sa = Double(source.alpha) / 255
        let ba = Double(backdrop.alpha) / 255
        let cs = Self.channels(of: source, linear: linear)
        let cb = Self.channels(of: backdrop, linear: linear)
        if let weights = porterDuffWeights(sa: sa, ba: ba) {
            // A whole colour by its table's weights, then `share` of the way
            // from the backdrop: outside a shape, nothing changes.
            let outA = sa * weights.0 + ba * weights.1
            func channel(_ s: Double, _ b: Double) -> Double {
                let drawn = s * sa * weights.0 + b * ba * weights.1
                return drawn * share + b * ba * (1 - share)
            }
            let alpha = outA * share + ba * (1 - share)
            return Self.pixel(channel(cs.red, cb.red), channel(cs.green, cb.green), channel(cs.blue, cb.blue), alpha, linear)
        }
        let a = sa * share
        if self == .plusLighter || self == .plusDarker {
            let alpha = min(1, a + ba)
            func channel(_ s: Double, _ b: Double) -> Double {
                let sum = s * a + b * ba
                return self == .plusLighter ? min(alpha, sum) : max(0, sum - (a + ba - alpha))
            }
            return Self.pixel(channel(cs.red, cb.red), channel(cs.green, cb.green), channel(cs.blue, cb.blue), alpha, linear)
        }
        let mixed = ba > 0 ? (viewMode?.blended(cs, over: cb) ?? cs) : cs
        func channel(_ s: Double, _ m: Double, _ b: Double) -> Double {
            let drawn = (1 - ba) * s + ba * min(1, max(0, m))
            return a * drawn + ba * (1 - a) * b
        }
        let alpha = a + ba * (1 - a)
        return Self.pixel(
            channel(cs.red, mixed.red, cb.red), channel(cs.green, mixed.green, cb.green),
            channel(cs.blue, mixed.blue, cb.blue), alpha, linear)
    }

    /// The Porter-Duff weights `(Fa, Fb)`, for the modes that are those.
    private func porterDuffWeights(sa: Double, ba: Double) -> (Double, Double)? {
        switch self {
        case .clear: (0, 0)
        case .copy: (1, 0)
        case .sourceIn: (ba, 0)
        case .sourceOut: (1 - ba, 0)
        case .sourceAtop: (ba, 1 - sa)
        case .destinationOver: (1 - ba, 1)
        case .destinationIn: (0, sa)
        case .destinationOut: (0, 1 - sa)
        case .destinationAtop: (1 - ba, sa)
        case .xor: (1 - ba, 1 - sa)
        default: nil
        }
    }

    /// The mode a view blends by that mixes as this one does: the one blend
    /// table (`BlendMode.blended(_:over:)`), measured against macOS.
    private var viewMode: TUICore.BlendMode? {
        switch self {
        case .multiply: .multiply
        case .screen: .screen
        case .overlay: .overlay
        case .darken: .darken
        case .lighten: .lighten
        case .colorDodge: .colorDodge
        case .colorBurn: .colorBurn
        case .softLight: .softLight
        case .hardLight: .hardLight
        case .difference: .difference
        case .exclusion: .exclusion
        case .hue: .hue
        case .saturation: .saturation
        case .color: .color
        case .luminosity: .luminosity
        default: nil
        }
    }

    private static func channels(of colour: CanvasRGBA, linear: Bool) -> TUICore.BlendMode.Channels {
        (decode(colour.red, linear), decode(colour.green, linear), decode(colour.blue, linear))
    }

    private static func decode(_ channel: UInt8, _ linear: Bool) -> Double {
        let encoded = Double(channel) / 255
        guard linear else { return encoded }
        return encoded <= 0.04045 ? encoded / 12.92 : pow((encoded + 0.055) / 1.055, 2.4)
    }

    /// Premultiplied channels and their alpha, as a pixel.
    private static func pixel(_ red: Double, _ green: Double, _ blue: Double, _ alpha: Double, _ linear: Bool) -> CanvasRGBA {
        guard alpha > 0 else { return .clear }
        func encode(_ premultiplied: Double) -> UInt8 {
            var value = min(1, max(0, premultiplied / alpha))
            if linear { value = value <= 0.0031308 ? value * 12.92 : 1.055 * pow(value, 1 / 2.4) - 0.055 }
            return UInt8(clamping: Int(clamping: (value * 255).rounded()))
        }
        return CanvasRGBA(
            red: encode(red), green: encode(green), blue: encode(blue),
            alpha: UInt8(clamping: Int(clamping: (min(1, alpha) * 255).rounded())))
    }
}
