//  🖥️ TUI — A Terminal UI framework for Swift
//  GraphicsContext+Drawing.swift
//
//  Painting paths, clipping, blending and layers: the half of SwiftUI's
//  `GraphicsContext` that lands on a canvas's pixels.
//
//  Created by Wade Tregaskis
//  License: MIT

#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import TUICore
import TUIStyling

extension GraphicsContext {
    // MARK: Blend modes

    /// How what a context draws combines with what it lands on — mirrors
    /// SwiftUI's `GraphicsContext.BlendMode`, its raw values `CGBlendMode`'s.
    ///
    /// All 28 modes are composited on a `Canvas` pixel surface. The view layer's
    /// cell grid (``TUI/BlendMode``) supports the 21 modes other than the seven
    /// Porter-Duff operators `clear`, `copy`, `sourceIn`, `sourceOut`,
    /// `destinationIn`, `destinationAtop`, and `xor`.
    public struct BlendMode: RawRepresentable, Equatable, Sendable {
        /// The underlying `CGBlendMode` integer value.
        public let rawValue: Int32
        /// Creates a blend mode from its raw `CGBlendMode` value.
        public init(rawValue: Int32) { self.rawValue = rawValue }

        /// Paints the source over the backdrop (the default).
        public static var normal: Self { Self(rawValue: 0) }
        /// Multiplies source and backdrop channels; also supported on the cell grid.
        public static var multiply: Self { Self(rawValue: 1) }
        /// Inverse of multiplying inverted channels; also supported on the cell grid.
        public static var screen: Self { Self(rawValue: 2) }
        /// Multiplies or screens according to the backdrop; also supported on the cell grid.
        public static var overlay: Self { Self(rawValue: 3) }
        /// Keeps the darker value of each channel; also supported on the cell grid.
        public static var darken: Self { Self(rawValue: 4) }
        /// Keeps the lighter value of each channel; also supported on the cell grid.
        public static var lighten: Self { Self(rawValue: 5) }
        /// Brightens the backdrop using the source; also supported on the cell grid.
        public static var colorDodge: Self { Self(rawValue: 6) }
        /// Darkens the backdrop using the source; also supported on the cell grid.
        public static var colorBurn: Self { Self(rawValue: 7) }
        /// Applies a softened contrast blend; also supported on the cell grid.
        public static var softLight: Self { Self(rawValue: 8) }
        /// Multiplies or screens according to the source; also supported on the cell grid.
        public static var hardLight: Self { Self(rawValue: 9) }
        /// Takes the absolute difference of each channel; also supported on the cell grid.
        public static var difference: Self { Self(rawValue: 10) }
        /// Takes a lower-contrast difference of each channel; also supported on the cell grid.
        public static var exclusion: Self { Self(rawValue: 11) }
        /// Uses the source's hue with the backdrop's saturation and luminosity; also supported on the cell grid.
        public static var hue: Self { Self(rawValue: 12) }
        /// Uses the source's saturation with the backdrop's hue and luminosity; also supported on the cell grid.
        public static var saturation: Self { Self(rawValue: 13) }
        /// Uses the source's hue and saturation with the backdrop's luminosity; also supported on the cell grid.
        public static var color: Self { Self(rawValue: 14) }
        /// Uses the source's luminosity with the backdrop's hue and saturation; also supported on the cell grid.
        public static var luminosity: Self { Self(rawValue: 15) }
        /// Clears both source and backdrop (`Fa = 0, Fb = 0`); pixel canvas only.
        public static var clear: Self { Self(rawValue: 16) }
        /// Replaces the backdrop with the source (`Fa = 1, Fb = 0`); pixel canvas only.
        public static var copy: Self { Self(rawValue: 17) }
        /// Keeps the source where the backdrop is opaque (`Fa = ba, Fb = 0`); pixel canvas only.
        public static var sourceIn: Self { Self(rawValue: 18) }
        /// Keeps the source where the backdrop is clear (`Fa = 1 - ba, Fb = 0`); pixel canvas only.
        public static var sourceOut: Self { Self(rawValue: 19) }
        /// Draws the source only over the backdrop (`Fa = ba, Fb = 1 - sa`); also supported on the cell grid.
        public static var sourceAtop: Self { Self(rawValue: 20) }
        /// Draws the backdrop over the source (`Fa = 1 - ba, Fb = 1`); also supported on the cell grid.
        public static var destinationOver: Self { Self(rawValue: 21) }
        /// Keeps the backdrop where the source is opaque (`Fa = 0, Fb = sa`); pixel canvas only.
        public static var destinationIn: Self { Self(rawValue: 22) }
        /// Keeps the backdrop where the source is clear (`Fa = 0, Fb = 1 - sa`); also supported on the cell grid.
        public static var destinationOut: Self { Self(rawValue: 23) }
        /// Draws the backdrop only over the source (`Fa = 1 - ba, Fb = sa`); pixel canvas only.
        public static var destinationAtop: Self { Self(rawValue: 24) }
        /// Keeps regions where only one side is opaque (`Fa = 1 - ba, Fb = 1 - sa`); pixel canvas only.
        public static var xor: Self { Self(rawValue: 25) }
        /// Adds premultiplied channels and subtracts excess alpha to darken; also supported on the cell grid.
        public static var plusDarker: Self { Self(rawValue: 26) }
        /// Adds premultiplied channels clamped to the combined alpha; also supported on the cell grid.
        public static var plusLighter: Self { Self(rawValue: 27) }
    }

    // MARK: Filling and stroking

    /// Draws `path` into the context by filling it — mirrors SwiftUI's
    /// `fill(_:with:style:)`.
    ///
    /// - Parameters:
    ///   - path: The path to fill.
    ///   - shading: The colour or pattern to fill it with.
    ///   - style: The fill rule and antialiasing.
    public func fill(_ path: Path, with shading: Shading, style: FillStyle = FillStyle()) {
        let device = transform.concatenating(surface.deviceMatrix)
        let polygons = path.applying(device).contours(tolerance: Self.flattening).map(\.points)
        paint(
            polygons: polygons, evenOdd: style.isEOFilled, antialiased: style.isAntialiased,
            shading: shading, bounds: path.boundingRect)
    }

    /// Draws `path` into the context by stroking it — mirrors SwiftUI's
    /// `stroke(_:with:style:)`. The line's width and dashes are in the context's
    /// units, so a transform scales them, as SwiftUI's does.
    ///
    /// - Parameters:
    ///   - path: The path to stroke.
    ///   - shading: The colour or pattern to stroke it with.
    ///   - style: The stroke's width, caps, joins and dashes.
    public func stroke(_ path: Path, with shading: Shading, style: StrokeStyle) {
        let device = transform.concatenating(surface.deviceMatrix)
        let scale = max(abs(device.a) + abs(device.c), abs(device.b) + abs(device.d), 0.001)
        let contours = path.contours(tolerance: Self.flattening / scale)
        let polygons = ShapeStroker.polygons(of: contours, style: style).map { polygon in
            polygon.map { $0.applying(device) }
        }
        paint(polygons: polygons, evenOdd: false, antialiased: true, shading: shading, bounds: path.boundingRect)
    }

    /// Draws `path` into the context by stroking it `lineWidth` wide — mirrors
    /// SwiftUI's `stroke(_:with:lineWidth:)`.
    ///
    /// - Parameters:
    ///   - path: The path to stroke.
    ///   - shading: The colour or pattern to stroke it with.
    ///   - lineWidth: The line's width, in the context's units.
    public func stroke(_ path: Path, with shading: Shading, lineWidth: CGFloat = 1) {
        stroke(path, with: shading, style: StrokeStyle(lineWidth: lineWidth))
    }

    /// Curves straight to within a twentieth of a pixel of the grid, as a
    /// rasterised shape's are: finer than a pixel's samples.
    static var flattening: CGFloat { 0.05 }

    // MARK: Painting

    /// The raster paths land on.
    var target: CanvasRaster { layer ?? surface.raster }

    // H-86, LEAF-12: `bounds` made lazy for a flat colour's fill.
    /// `polygons`, in pixels, painted with `shading` under this context's state.
    ///
    /// `bounds`, the path's box, is an autoclosure: only a ramp reads it, and
    /// a path's box is its segments and their extremes, about ten arrays a
    /// call that a flat colour's fill never needed.
    func paint(
        polygons: [[CGPoint]], evenOdd: Bool, antialiased: Bool, shading: Shading, bounds: @autoclosure () -> CGRect
    ) {
        let cells = surface.cells(under: polygons)
        // What the drawing covers of each cell of its box, measured once, and
        // only where a glyph lies under it: most paints land on none.
        let shares =
            surface.hasGlyphs(in: cells) ? Self.cellShares(of: polygons, evenOdd: evenOdd, grid: surface.grid, cells: cells) : nil
        paint(source(of: shading, bounds: bounds()), over: shares == nil ? Surface.noCells : cells) { raster, source, opacity, mode, clip in
            raster.paint(
                polygons: polygons, evenOdd: evenOdd, antialiased: antialiased, source: source, opacity: opacity,
                mode: mode, clip: clip)
        } covering: { column, row in
            shares?.coverage(x: column - cells.columns.lowerBound, y: row - cells.rows.lowerBound) ?? 0
        }
    }

    // H-86, LEAF-3: a paint asks only the glyphs under it.
    /// `source` drawn by `draw` under this context's state: straight into the
    /// raster, its colours through the colour filters; or, where a filter needs
    /// the drawing's pixels, into a layer of its own that lands whole.
    ///
    /// `cells` holds every cell the drawing may land in, and only a glyph there
    /// is asked its `share`: a paint costs the glyphs under it, not every glyph
    /// drawn so far. A filter that needs pixels spreads them
    /// past the drawing, so its layer asks every glyph.
    func paint(
        _ source: CanvasSource,
        over cells: Surface.CellBox,
        draw: (_ raster: CanvasRaster, _ source: CanvasSource, _ opacity: Double, _ mode: BlendMode, _ clip: CanvasMask?) -> Void,
        covering share: (_ column: Int, _ row: Int) -> Double
    ) {
        let raster = target
        if layer == nil { surface.notePaint() }
        if filters.contains(where: \.needsPixels) {
            let drawing = CanvasRaster(width: raster.width, height: raster.height, isLinear: raster.isLinear)
            draw(drawing, source, 1, .normal, nil)
            let landed = applyingFilters(to: drawing)
            raster.paint(layer: landed, opacity: opacity, mode: blendMode, clip: clipMask)
            coverGlyphs(by: landed)
            return
        }
        let mapped = filters.isEmpty ? source : source.mapped { filtered($0) }
        draw(raster, mapped, opacity, blendMode, clipMask)
        // A layer covers what is older when it lands, not as it is drawn;
        // inside a layer, a paint covers only glyphs drawn earlier in the same
        // layer (`serial > layerStart`), and a `clipToLayer` mask covers none.
        guard !suppressesGlyphs, !keepsWhatIsThere else { return }
        let opacity = opacity
        surface.coverGlyphs(olderThan: Int.max, newerThan: layer == nil ? 0 : layerStart, in: cells) { column, row in
            // How much of the cell the paint hides: its share of the cell, as
            // strong as it is drawn. A see-through paint hides less than it
            // covers, and one at opacity 0 nothing.
            let hidden = share(column, row) * clippedShare(column: column, row: row) * opacity
            // The source's alpha only lowers it: under the bar already, it
            // needs no samples.
            guard hidden >= Surface.coveringShare else { return hidden }
            return hidden * meanAlpha(of: mapped, column: column, row: row)
        }
    }

    /// The mean alpha, 0 to 1, of `source` over cell (`column`, `row`)'s
    /// pixels; 0 for a cell off the raster, where nothing lands.
    private func meanAlpha(of source: CanvasSource, column: Int, row: Int) -> Double {
        let grid = surface.grid
        let raster = target
        guard column >= 0, row >= 0, (column + 1) * grid.across <= raster.width, (row + 1) * grid.down <= raster.height
        else { return 0 }
        switch source {
        case .flat(let colour):
            return Double(colour.alpha) / 255
        case .byRow(let rowColour):
            var total = 0
            for y in (row * grid.down)..<((row + 1) * grid.down) { total += Int(rowColour(y).alpha) }
            return Double(total) / Double(255 * grid.down)
        case .byColumn(let columnColour):
            var total = 0
            for x in (column * grid.across)..<((column + 1) * grid.across) { total += Int(columnColour(x).alpha) }
            return Double(total) / Double(255 * grid.across)
        case .sampled, .blocks:
            var total = 0
            for y in (row * grid.down)..<((row + 1) * grid.down) {
                for x in (column * grid.across)..<((column + 1) * grid.across) { total += Int(source.colour(x, y).alpha) }
            }
            return Double(total) / Double(255 * grid.across * grid.down)
        }
    }

    /// The share of a cell the clip keeps.
    func clippedShare(column: Int, row: Int) -> Double {
        guard let clipMask else { return 1 }
        let grid = surface.grid
        guard column >= 0, row >= 0, (column + 1) * grid.across <= clipMask.width, (row + 1) * grid.down <= clipMask.height
        else { return 0 }
        return clipMask.meanShare(column: column, row: row, across: grid.across, down: grid.down)
    }

    /// Whether a paint goes beneath what is there, or keeps it: a glyph under
    /// one stays, as the pixels do.
    private var keepsWhatIsThere: Bool { blendMode == .destinationOver || blendMode == .destinationIn }

    /// Takes glyphs under `drawing`'s pixels off the surface: those older than
    /// this context's layer, or any at all with no layer.
    func coverGlyphs(by drawing: CanvasRaster) {
        guard !suppressesGlyphs else { return }
        coverGlyphs(by: drawing, olderThan: Int.max, newerThan: layer == nil ? 0 : layerStart)
    }

    /// Takes off the glyphs older than `serial` (and newer than `newerThan`)
    /// that `drawing`, landing at this context's opacity through its clip,
    /// hides: by the rule a path's paint covers by, its mean alpha over the
    /// cell, as strong as it lands. A mode that keeps what the drawing covers
    /// and clears the rest hides the others, and one that keeps nothing of what
    /// was there hides them all.
    private func coverGlyphs(by drawing: CanvasRaster, olderThan serial: Int, newerThan: Int = 0) {
        guard blendMode != .destinationOver else { return }
        let keepsCovered = blendMode == .destinationIn || blendMode == .destinationAtop
        let hidesAll = blendMode.clearsUnderClearPixels && !keepsCovered
        let grid = surface.grid
        let opacity = opacity
        surface.coverGlyphs(olderThan: serial, newerThan: newerThan) { column, row in
            guard column >= 0, row >= 0, (column + 1) * grid.across <= drawing.width, (row + 1) * grid.down <= drawing.height
            else { return 0 }
            var total = 0
            for y in (row * grid.down)..<((row + 1) * grid.down) {
                for x in (column * grid.across)..<((column + 1) * grid.across) { total += Int(drawing[x, y].alpha) }
            }
            let covered = Double(total) / Double(255 * grid.across * grid.down)
            let hidden = (hidesAll ? 1 : keepsCovered ? 1 - covered : covered) * opacity
            return hidden * clippedShare(column: column, row: row)
        }
    }

    /// The share of each of `cells` that `polygons`, in pixels, cover: one
    /// coverage of the box at a cell a unit, its pixel (0, 0) the box's first
    /// cell. Sampled 4 × 4 a cell, as each cell was alone before: the shares
    /// are those, not the paint's own pixel coverage, which samples a cell
    /// more finely and would move which glyphs a shape's edge covers.
    private static func cellShares(
        of polygons: [[CGPoint]], evenOdd: Bool, grid: (across: Int, down: Int), cells: Surface.CellBox
    ) -> ShapeCoverage {
        let (left, top) = (CGFloat(cells.columns.lowerBound), CGFloat(cells.rows.lowerBound))
        let moved = polygons.map { polygon in
            polygon.map { CGPoint(x: $0.x / CGFloat(grid.across) - left, y: $0.y / CGFloat(grid.down) - top) }
        }
        return ShapeCoverage(polygons: moved, evenOdd: evenOdd, width: cells.columns.count, height: cells.rows.count)
    }

    /// `colour` through this context's colour filters.
    func filtered(_ colour: CanvasRGBA) -> CanvasRGBA {
        // The drawing's own colour, filtered: content, not a framework ink.
        // swiftlint:disable:next framework_colour_literal
        var color = Color.rgb(colour.red, colour.green, colour.blue)
        for filter in filters where !filter.needsPixels { color = filter.applied(to: color) }
        guard let rgb = color.rgbComponents else { return colour }
        return CanvasRGBA(red: rgb.red, green: rgb.green, blue: rgb.blue, alpha: colour.alpha)
    }

    // MARK: Clipping

    /// Options for a clip — mirrors SwiftUI's `GraphicsContext.ClipOptions`.
    public struct ClipOptions: OptionSet, Sendable {
        public let rawValue: UInt32
        public init(rawValue: UInt32) { self.rawValue = rawValue }

        /// Keeps what the clip's shape does not cover.
        public static var inverse: Self { Self(rawValue: 1) }
    }

    /// The bounding rectangle of the clip in force, in this context's
    /// coordinates — mirrors SwiftUI's `clipBoundingRect`.
    public var clipBoundingRect: CGRect {
        let grid = surface.grid
        let box =
            clipMask?.bounds
            ?? (minX: 0, minY: 0, maxX: surface.frame.columns * grid.across, maxY: surface.frame.rows * grid.down)
        let rect = CGRect(
            x: CGFloat(box.minX), y: CGFloat(box.minY), width: CGFloat(box.maxX - box.minX), height: CGFloat(box.maxY - box.minY))
        let combined = transform.concatenating(surface.deviceMatrix)
        let det = combined.a * combined.d - combined.b * combined.c
        guard det.isFinite, abs(det) > 1e-12 else { return .null }
        return rect.applying(combined.inverted())
    }

    /// Clips what this context draws next to `path` — mirrors SwiftUI's
    /// `clip(to:style:options:)`.
    ///
    /// A glyph is not cut: it is drawn where the clip keeps at least half of its
    /// cell, and not otherwise.
    ///
    /// - Parameters:
    ///   - path: The path to clip to.
    ///   - style: The fill rule and antialiasing.
    ///   - options: Whether to keep the outside instead.
    public mutating func clip(to path: Path, style: FillStyle = FillStyle(), options: ClipOptions = ClipOptions()) {
        let raster = target
        let device = transform.concatenating(surface.deviceMatrix)
        let polygons = path.applying(device).contours(tolerance: Self.flattening).map(\.points)
        clipMask = CanvasMask(
            polygons: polygons, evenOdd: style.isEOFilled, antialiased: style.isAntialiased,
            inverse: options.contains(.inverse), width: raster.width, height: raster.height, previous: clipMask)
    }

    /// Clips what this context draws next to the alpha of what `content` draws
    /// into a new layer — mirrors SwiftUI's `clipToLayer(opacity:options:content:)`.
    ///
    /// - Parameters:
    ///   - opacity: The strength the layer clips at.
    ///   - options: Whether to keep what the layer does not draw instead.
    ///   - content: Draws the layer. Its glyphs clip nothing.
    public mutating func clipToLayer(
        opacity: Double = 1, options: ClipOptions = ClipOptions(), content: (inout Self) throws -> Void
    ) rethrows {
        let drawn = try layerDrawing(suppressingGlyphs: true, content: content)
        let inverse = options.contains(.inverse)
        clipMask = CanvasMask(width: drawn.width, height: drawn.height, previous: clipMask) { x, y in
            let share = Double(drawn[x, y].alpha) / 255 * opacity
            return inverse ? 1 - share : share
        }
    }

    // MARK: Layers

    /// Draws `content` into a new transparency layer of this context's, and then
    /// the layer into this context as one drawing, through its opacity, filters,
    /// blend mode and clip — mirrors SwiftUI's `drawLayer(content:)`.
    ///
    /// The transform carries in. A glyph has no layer to blend in, so one drawn
    /// inside takes this context's opacity and filters in its own cell at once.
    ///
    /// - Parameter content: Draws the layer.
    public func drawLayer(content: (inout Self) throws -> Void) rethrows {
        let start = surface.nextSerial()
        let drawn = try layerDrawing(layerStart: start, content: content)
        let raster = target
        if layer == nil { surface.notePaint() }
        let landed = filters.contains(where: \.needsPixels) ? applyingFilters(to: drawn) : drawn
        if !filters.isEmpty, !filters.contains(where: \.needsPixels) {
            landed.transformPixels { _, _, colour in colour.alpha == 0 ? colour : filtered(colour) }
        }
        raster.paint(layer: landed, opacity: opacity, mode: blendMode, clip: clipMask)
        // Covered as it lands: a glyph the layer itself drew is on top of it.
        // Landing in another layer it covers that layer's own older glyphs; those
        // before the outer one wait for it to land.
        if !suppressesGlyphs {
            coverGlyphs(by: landed, olderThan: start, newerThan: layer == nil ? 0 : layerStart)
        }
    }

    /// What `content` draws, in a raster of its own.
    private func layerDrawing(
        suppressingGlyphs: Bool = false, layerStart: Int = 0, content: (inout Self) throws -> Void
    ) rethrows -> CanvasRaster {
        let raster = target
        var inner = self
        inner.layer = CanvasRaster(width: raster.width, height: raster.height, isLinear: raster.isLinear)
        inner.layerStart = layerStart
        inner.opacity = 1
        inner.filters = []
        inner.blendMode = .normal
        if let clipMask { inner.enclosingClipMasks.append(clipMask) }
        inner.clipMask = nil
        inner.suppressesGlyphs = suppressingGlyphs || self.suppressesGlyphs
        inner.enclosing = (opacity * enclosing.opacity, filters + enclosing.filters)
        try content(&inner)
        return inner.layer ?? raster
    }
}
