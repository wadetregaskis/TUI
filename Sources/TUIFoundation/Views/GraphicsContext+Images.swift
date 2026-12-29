//  🖥️ TUI — A Terminal UI framework for Swift
//  GraphicsContext+Images.swift
//
//  Drawing images: their pixels through the whole transform, stretched or
//  tiled.
//
//  Created by Wade Tregaskis
//  License: MIT

#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import TUICore
import TUIStyling
import TUIView

// MARK: - Images

extension GraphicsContext {
    /// An image prepared for drawing — mirrors SwiftUI's
    /// `GraphicsContext.ResolvedImage`.
    public struct ResolvedImage {
        /// The image.
        let image: Image
        /// Its pixels: `nil` for a symbol, drawn in glyphs, and while a picture
        /// loads, when it has no size and draws nothing. Reading them again
        /// after the load redraws the canvas.
        let pixels: ImagePaintPixels?

        /// The image's size, in the context's units.
        public let size: CGSize
        /// The distance from the image's top to its baseline, its bottom: the
        /// baseline a cell's picture sits on.
        public let baseline: CGFloat
        /// The colour a template image is drawn in, or a symbol's. `nil` keeps
        /// what it would draw in as a view.
        public var shading: Shading?
    }

    /// `image` prepared for drawing — mirrors SwiftUI's `resolve(_:)`.
    public func resolve(_ image: Image) -> ResolvedImage {
        let views = surface.views
        let (pixels, size) = MainActor.assumeIsolated { views.prepare(image) }
        return ResolvedImage(image: image, pixels: pixels, size: size, baseline: size.height, shading: nil)
    }

    /// Draws `image` to fill `rect`, stretched to it — mirrors SwiftUI's
    /// `draw(_:in:style:)`.
    ///
    /// - Parameters:
    ///   - image: The image.
    ///   - rect: Where to draw it, in the context's coordinates.
    ///   - style: The fill rule and antialiasing of the rectangle's edge.
    public func draw(_ image: ResolvedImage, in rect: CGRect, style: FillStyle = FillStyle()) {
        let rect = rect.standardized
        guard let pixels = image.pixels else {
            // A picture that is loading has no size, and at its own size it
            // draws nothing: a cell is not a size either.
            if case .raster = image.image.content, rect.width <= 0 || rect.height <= 0 { return }
            let (views, width, height) = (surface.views, cellLength(rect.width), cellLength(rect.height / surface.unitsPerRow))
            let picture = image.image
            let cells = MainActor.assumeIsolated { views.cells(of: picture, width: width, height: height) }
            stamp(cells, atCellOf: rect.origin.applying(transform))
            return
        }
        guard let device = invertibleDevice else { return }
        // Fast path: 1:1 unscaled, unrotated non-template image with no filters copies pixels directly without
        // per-pixel inverse-transform sampling (matching package `draw(_ pixels:in:)`).
        if image.image.templateRenderingMode != .template, filters.isEmpty,
            Self.wholePixelPlace(of: pixels, in: rect, device: device) != nil
        {
            draw(pixels, in: rect)
            return
        }
        let picture = pictureSource(pixels, rect: rect, device: device, smooth: image.image.interpolationQuality != Image.Interpolation.none)
        var source = picture
        if image.image.templateRenderingMode == .template {
            let ink = self.source(of: image.shading ?? .foreground, bounds: rect)
            source = .sampled { x, y in ink.colour(x, y).fading(Double(picture.colour(x, y).alpha) / 255) }
        }
        paint(source, filling: rect, device: device, antialiased: style.isAntialiased)
    }

    /// This context's coordinates to pixels of the grid, or `nil` where they
    /// can't be turned back, as nothing drawn through that covers a pixel.
    private var invertibleDevice: CGAffineTransform? {
        let device = transform.concatenating(surface.deviceMatrix)
        let det = device.a * device.d - device.b * device.c
        return det.isFinite && abs(det) > 1e-12 ? device : nil
    }

    /// Paints `rect`, which `device` takes to pixels, with a picture's `source`.
    private func paint(_ source: CanvasSource, filling rect: CGRect, device: CGAffineTransform, antialiased: Bool) {
        let polygons = Path(rect).applying(device).contours(tolerance: Self.flattening).map(\.points)
        let inverse = device.inverted()
        paint(source, over: surface.cells(under: polygons)) { raster, source, opacity, mode, clip in
            raster.paint(
                polygons: polygons, evenOdd: false, antialiased: antialiased, source: source, opacity: opacity,
                mode: mode, clip: clip)
        } covering: { [surface] column, row in
            let cell = CGRect(
                x: CGFloat(column * surface.grid.across), y: CGFloat(row * surface.grid.down),
                width: CGFloat(surface.grid.across), height: CGFloat(surface.grid.down))
            let inside = CGPoint(x: cell.midX, y: cell.midY).applying(inverse)
            return rect.contains(inside) ? 1 : 0
        }
    }

    /// Draws `pixels` to fill `rect`: copied one for one, at the nearest whole
    /// pixel, where `rect` is as many of the grid's pixels as they are, and
    /// stretched to it as an image is otherwise.
    ///
    /// For pixels already at hand, which ask nothing of a loading state.
    package func draw(_ pixels: ImagePaintPixels, in rect: CGRect) {
        let rect = rect.standardized
        guard let device = invertibleDevice else { return }
        // A filter is asked for each colour, or for the drawing: `paint` does both.
        guard filters.isEmpty, let place = Self.wholePixelPlace(of: pixels, in: rect, device: device) else {
            paint(pictureSource(pixels, rect: rect, device: device, smooth: true), filling: rect, device: device, antialiased: true)
            return
        }
        let source = CanvasSource.sampled { x, y in
            let (across, down) = (x - place.x, y - place.y)
            guard across >= 0, down >= 0, across < pixels.width, down < pixels.height else { return .clear }
            return pixels.pixel(x: across, y: down)
        }
        let corners = [
            CGPoint(x: place.x, y: place.y), CGPoint(x: place.x + pixels.width, y: place.y + pixels.height),
        ]
        paint(source, over: surface.cells(under: [corners])) { raster, _, opacity, mode, clip in
            raster.paint(pixels, x: place.x, y: place.y, opacity: opacity, mode: mode, clip: clip)
        } covering: { _, _ in
            // The source is clear past the picture, so its mean alpha over the
            // cell says the rest.
            1
        }
    }

    /// The pixel of the grid that the first of `pixels` is copied to where they
    /// fill `rect`, or `nil` where `device` turns `rect` or makes it another
    /// size than theirs.
    private static func wholePixelPlace(
        of pixels: ImagePaintPixels, in rect: CGRect, device: CGAffineTransform
    ) -> (x: Int, y: Int)? {
        guard device.b == 0, device.c == 0, device.a > 0, device.d > 0 else { return nil }
        let box = rect.applying(device)
        // Within the error of the arithmetic that made `rect` out of cells.
        guard abs(box.width - CGFloat(pixels.width)) < 0.01, abs(box.height - CGFloat(pixels.height)) < 0.01,
            abs(box.minX) < CGFloat(1 << 24), abs(box.minY) < CGFloat(1 << 24)
        else { return nil }
        return (Int(clamping: box.minX.rounded()), Int(clamping: box.minY.rounded()))
    }

    /// Draws `image` at its own size, `anchor` of it at `point` — mirrors
    /// SwiftUI's `draw(_:at:anchor:)`.
    public func draw(_ image: ResolvedImage, at point: CGPoint, anchor: UnitPoint = .center) {
        draw(image, in: Self.rect(of: image.size, at: point, anchor: anchor))
    }

    /// Draws `image` to fill `rect` — mirrors SwiftUI's `draw(_:in:style:)`.
    public func draw(_ image: Image, in rect: CGRect, style: FillStyle = FillStyle()) {
        draw(resolve(image), in: rect, style: style)
    }

    /// Draws `image` at its own size, `anchor` of it at `point` — mirrors
    /// SwiftUI's `draw(_:at:anchor:)`.
    public func draw(_ image: Image, at point: CGPoint, anchor: UnitPoint = .center) {
        draw(resolve(image), at: point, anchor: anchor)
    }

    static func rect(of size: CGSize, at point: CGPoint, anchor: UnitPoint) -> CGRect {
        CGRect(
            x: point.x - size.width * CGFloat(anchor.x), y: point.y - size.height * CGFloat(anchor.y),
            width: size.width, height: size.height)
    }

    /// How many of the picture's pixels a pixel of the grid spans, along the
    /// worse axis.
    private func pixelScale(of pixels: ImagePaintPixels, rect: CGRect, device: CGAffineTransform) -> Double {
        let box = rect.applying(device)
        guard box.width > 0, box.height > 0 else { return 1 }
        return max(Double(pixels.width) / Double(box.width), Double(pixels.height) / Double(box.height))
    }

    /// `pixels` stretched over `rect`. A shrunk picture averages the pixels each
    /// of the grid's spans; an enlarged one blends its nearest four, unless
    /// ``Image/interpolation(_:)`` said not to.
    private func pictureSource(
        _ pixels: ImagePaintPixels, rect: CGRect, device: CGAffineTransform, smooth: Bool
    ) -> CanvasSource {
        guard rect.width > 0, rect.height > 0, pixels.width > 0, pixels.height > 0 else { return .flat(.clear) }
        let inverse = device.inverted()
        let pixelScale = pixelScale(of: pixels, rect: rect, device: device)
        // `Int(clamping:)`: a rect shrunk to a denormal width has a scale past
        // `Int`, which `Int(_:)` refused before the `min` (LEAF-11).
        let taps = max(1, min(4, Int(clamping: pixelScale.rounded(.up))))
        return .sampled { x, y in
            pixels.averagedSample(
                x: x, y: y, taps: taps, rect: rect, inverse: inverse, smooth: smooth)
        }
    }

    // MARK: Tiling

    /// An image repeated from `origin`, for a `tiledImage` shading. A symbol, or
    /// a picture still loading, paints nothing.
    func tiledSource(_ image: Image, origin: CGPoint, sourceRect: CGRect, scale: CGFloat) -> CanvasSource {
        guard scale.isFinite, scale > 0 else { return .flat(.clear) }
        let views = surface.views
        let (pixels, size) = MainActor.assumeIsolated { views.prepare(image) }
        guard let pixels else { return .flat(.clear) }
        return tiled(pixels, tile: CGSize(width: size.width * scale, height: size.height * scale), origin: origin, sourceRect: sourceRect)
    }

    /// An ``ImagePaint`` as a shading: its pixels, asked for by whatever drew
    /// with it, repeated at its own size.
    func tiledSource(_ paint: ImagePaintSource) -> CanvasSource {
        var loaded = paint
        if loaded.pixels == nil, case .raster = loaded.content {
            let views = surface.views
            let materialized = MainActor.assumeIsolated {
                Paint.image(paint).materializingImages(in: views.nextImageContext(), owner: CanvasViews.self)
            }
            if case .image(let image) = materialized.kind { loaded = image }
        }
        guard let pixels = loaded.pixels else { return .flat(.clear) }
        let size = surface.unitSize(of: pixels)
        let scale = paint.scale.isFinite && paint.scale > 0 ? CGFloat(paint.scale) : 1
        let limit = ImageTileRaster.tileOriginLimit
        let origin = CGPoint(
            x: CGFloat(min(limit, max(-limit, paint.tileOrigin.x))),
            y: CGFloat(min(limit, max(-limit, paint.tileOrigin.y))) * surface.unitsPerRow)
        return tiled(
            pixels, tile: CGSize(width: size.width * scale, height: size.height * scale),
            origin: origin, sourceRect: paint.sourceRect
        ).mapped { $0.fading(paint.opacity) }
    }

    private func tiled(_ pixels: ImagePaintPixels, tile: CGSize, origin: CGPoint, sourceRect: CGRect) -> CanvasSource {
        guard tile.width.isFinite, tile.width > 0, tile.height.isFinite, tile.height > 0,
            origin.x.isFinite, origin.y.isFinite,
            sourceRect.origin.x.isFinite, sourceRect.origin.y.isFinite,
            sourceRect.size.width.isFinite, sourceRect.size.height.isFinite
        else { return .flat(.clear) }
        let rx0 = min(Double(sourceRect.origin.x), Double(sourceRect.origin.x + sourceRect.size.width))
        let rx1 = max(Double(sourceRect.origin.x), Double(sourceRect.origin.x + sourceRect.size.width))
        let ry0 = min(Double(sourceRect.origin.y), Double(sourceRect.origin.y + sourceRect.size.height))
        let ry1 = max(Double(sourceRect.origin.y), Double(sourceRect.origin.y + sourceRect.size.height))
        let minX = max(0.0, rx0)
        let maxX = min(1.0, rx1)
        let minY = max(0.0, ry0)
        let maxY = min(1.0, ry1)
        let spanX = maxX - minX
        let spanY = maxY - minY
        guard spanX > 0, spanY > 0 else { return .flat(.clear) }
        let tileWidth = Double(tile.width) * spanX
        let tileHeight = Double(tile.height) * spanY
        guard tileWidth.isFinite, tileWidth > 0, tileHeight.isFinite, tileHeight > 0 else { return .flat(.clear) }
        let combined = transform.concatenating(surface.deviceMatrix)
        let det = combined.a * combined.d - combined.b * combined.c
        guard det.isFinite, det != 0 else { return .flat(.clear) }
        let inverse = combined.inverted()
        return .sampled { x, y in
            let point = CGPoint(x: CGFloat(x) + 0.5, y: CGFloat(y) + 0.5).applying(inverse)
            guard point.x.isFinite, point.y.isFinite else { return .clear }
            let across = (Double(point.x) - Double(origin.x)) / tileWidth
            let down = (Double(point.y) - Double(origin.y)) / tileHeight
            guard across.isFinite, down.isFinite else { return .clear }
            var fx = across.truncatingRemainder(dividingBy: 1)
            if fx < 0 { fx += 1 }
            if fx >= 1 || !fx.isFinite { fx = 0 }
            var fy = down.truncatingRemainder(dividingBy: 1)
            if fy < 0 { fy += 1 }
            if fy >= 1 || !fy.isFinite { fy = 0 }
            let unitX = minX + fx * spanX
            let unitY = minY + fy * spanY
            return pixels.nearest(unitX * Double(pixels.width), unitY * Double(pixels.height))
        }
    }
}

extension CanvasSource {
    /// The colour at (`x`, `y`).
    func colour(_ x: Int, _ y: Int) -> CanvasRGBA {
        switch self {
        case .flat(let flat): flat
        case .byRow(let row): row(y)
        case .byColumn(let columns, let fallback): x >= 0 && x < columns.count ? columns[x] : fallback(x)
        case .sampled(let sample): sample(x, y)
        case .blocks(let blocks): blocks.colour(x, y)
        }
    }
}

extension ImagePaintPixels {
    /// The pixel a point, in pixels, falls in, the edge's beyond the edge.
    func nearest(_ across: Double, _ down: Double) -> CanvasRGBA {
        guard width > 0, height > 0 else { return .clear }
        let clampedX = max(0, min(width - 1, Int(clamping: across.rounded(.down))))
        let clampedY = max(0, min(height - 1, Int(clamping: down.rounded(.down))))
        return pixel(x: clampedX, y: clampedY)
    }

    /// The four pixels nearest a point, in pixels, mixed by how near.
    func blended(_ across: Double, _ down: Double) -> CanvasRGBA {
        guard width > 0, height > 0, across.isFinite, down.isFinite else { return .clear }
        let (x, y) = (max(0, min(Double(width - 1), across - 0.5)), max(0, min(Double(height - 1), down - 0.5)))
        let (x0, y0) = (Int(clamping: x), Int(clamping: y))
        let (x1, y1) = (min(width - 1, x0 + 1), min(height - 1, y0 + 1))
        let (fx, fy) = (x - Double(x0), y - Double(y0))
        let (topLeft, topRight) = (pixel(x: x0, y: y0), pixel(x: x1, y: y0))
        let (bottomLeft, bottomRight) = (pixel(x: x0, y: y1), pixel(x: x1, y: y1))
        let invFx = 1 - fx
        let invFy = 1 - fy
        let a00 = Double(topLeft.alpha)
        let a10 = Double(topRight.alpha)
        let a01 = Double(bottomLeft.alpha)
        let a11 = Double(bottomRight.alpha)
        let mixed = (a00 * invFx + a10 * fx) * invFy + (a01 * invFx + a11 * fx) * fy
        guard mixed > 0 else { return .clear }
        // A colour counts for as much as it shows: a clear pixel is black, and
        // mixed in by its place alone it darkened the edges of what is beside it.
        func colour(_ c00: UInt8, _ c10: UInt8, _ c01: UInt8, _ c11: UInt8) -> UInt8 {
            let top = Double(c00) * a00 * invFx + Double(c10) * a10 * fx
            let bottom = Double(c01) * a01 * invFx + Double(c11) * a11 * fx
            return UInt8.clampedByte((top * invFy + bottom * fy) / mixed)
        }
        return CanvasRGBA(
            red: colour(topLeft.red, topRight.red, bottomLeft.red, bottomRight.red),
            green: colour(topLeft.green, topRight.green, bottomLeft.green, bottomRight.green),
            blue: colour(topLeft.blue, topRight.blue, bottomLeft.blue, bottomRight.blue),
            alpha: UInt8.clampedByte(mixed))
    }

    /// The pixel at (`x`, `y`), which must be one of the picture's.
    func pixel(x: Int, y: Int) -> CanvasRGBA {
        let index = (y * width + x) * 4
        return CanvasRGBA(red: rgba[index], green: rgba[index + 1], blue: rgba[index + 2], alpha: rgba[index + 3])
    }
}

extension GraphicsContext.Surface {
    /// A picture's natural size, in the context's units: its points in cells
    /// where the terminal says how big a cell is, else its pixels in cells.
    func unitSize(of pixels: ImagePaintPixels) -> CGSize {
        CanvasViews.unitSize(of: pixels, environment: environment, unitsPerRow: unitsPerRow)
    }
}

extension ImagePaintPixels {
    /// What this pixels, stretched over `rect`, show at the canvas pixel (`x`, `y`): the
    /// average of `taps` × `taps` samples across it. Apart from its one caller because,
    /// inside the closure, the arithmetic runs past the type-check budget.
    fileprivate func averagedSample(
        x: Int, y: Int, taps: Int, rect: CGRect, inverse: CGAffineTransform, smooth: Bool
    ) -> CanvasRGBA {
        let step = CGFloat(taps)
        var red = 0.0
        var green = 0.0
        var blue = 0.0
        var total = 0.0
        for tapY in 0..<taps {
            for tapX in 0..<taps {
                let offsetX: CGFloat = (CGFloat(tapX) + 0.5) / step
                let offsetY: CGFloat = (CGFloat(tapY) + 0.5) / step
                let point = CGPoint(x: CGFloat(x) + offsetX, y: CGFloat(y) + offsetY).applying(inverse)
                let across: Double = Double((point.x - rect.minX) / rect.width) * Double(width)
                let down: Double = Double((point.y - rect.minY) / rect.height) * Double(height)
                let colour = smooth && taps == 1 ? blended(across, down) : nearest(across, down)
                let alpha = Double(colour.alpha)
                red += Double(colour.red) * alpha
                green += Double(colour.green) * alpha
                blue += Double(colour.blue) * alpha
                total += alpha
            }
        }
        guard total > 0 else { return .clear }
        let samples = Double(taps * taps)
        return CanvasRGBA(
            red: UInt8.clampedByte(red / total), green: UInt8.clampedByte(green / total),
            blue: UInt8.clampedByte(blue / total), alpha: UInt8.clampedByte(total / samples))
    }
}
