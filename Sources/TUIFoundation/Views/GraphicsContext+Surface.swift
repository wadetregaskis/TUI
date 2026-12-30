//  🖥️ TUI — A Terminal UI framework for Swift
//  GraphicsContext+Surface.swift
//
//  What a `GraphicsContext` draws into: cells for glyphs and, once something
//  paints, pixels beneath them.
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

extension GraphicsContext {
    /// What a context draws into, shared by its copies: each glyph written, the
    /// last write to a cell winning, as later drawing covers earlier; and the
    /// pixels paths and images paint.
    final class Surface {
        struct Cell: Equatable {
            var character: String
            var width: Int
            var style: SGRState
            var opacity: Double
            /// When it was written, among everything drawn on this surface.
            var serial = 0
            /// The alpha claims the glyph's text made over it, from the cell's
            /// top-left: a translucent ink or field, which the bytes spell
            /// opaque. Claimed beside ``opacity``, which is the context's.
            var claims: [OpacityRegion] = []
        }

        /// One row of glyphs stored contiguously from `firstColumn`
        /// (`cells[column - firstColumn]`), eliminating per-glyph `Dictionary`
        /// hashing while allocating only the column span actually written.
        private struct RowSpan {
            var firstColumn: Int
            var cells: [Cell?]
            var glyphCount: Int

            var isEmpty: Bool { glyphCount == 0 }
            var endColumn: Int { firstColumn + cells.count }

            init(firstColumn: Int, cell: Cell) {
                self.firstColumn = firstColumn
                self.cells = [cell]
                self.glyphCount = 1
            }

            subscript(column: Int) -> Cell? {
                let index = column - firstColumn
                guard index >= 0, index < cells.count else { return nil }
                return cells[index]
            }

            mutating func remove(at column: Int) {
                let index = column - firstColumn
                guard index >= 0, index < cells.count, cells[index] != nil else { return }
                cells[index] = nil
                glyphCount -= 1
            }

            mutating func place(_ cell: Cell, at column: Int) {
                if let before = self[column - 1], before.width > 1 { remove(at: column - 1) }
                for covered in column..<(column + cell.width) where covered != column { remove(at: covered) }
                if cells.isEmpty {
                    firstColumn = column
                    cells = [cell]
                    glyphCount = 1
                    return
                }
                if column < firstColumn {
                    let prepend = firstColumn - column
                    var grown: [Cell?] = []
                    grown.reserveCapacity(prepend + cells.count)
                    grown.append(cell)
                    if prepend > 1 { grown.append(contentsOf: repeatElement(nil, count: prepend - 1)) }
                    grown.append(contentsOf: cells)
                    cells = grown
                    firstColumn = column
                    glyphCount += 1
                    return
                }
                let index = column - firstColumn
                if index >= cells.count {
                    let gap = index - cells.count
                    if gap > 0 { cells.append(contentsOf: repeatElement(nil, count: gap)) }
                    cells.append(cell)
                    glyphCount += 1
                    return
                }
                if cells[index] == nil { glyphCount += 1 }
                cells[index] = cell
            }

            /// Dictionary view of this row for test inspection.
            var asDictionary: [Int: Cell] {
                var out: [Int: Cell] = [:]
                out.reserveCapacity(glyphCount)
                for (offset, cell) in cells.enumerated() {
                    if let cell { out[firstColumn + offset] = cell }
                }
                return out
            }
        }

        /// Dense row storage for clipped canvases (`0..<frame.rows`), allocated
        /// lazily on the first glyph write so paint-only canvases pay nothing.
        private var frameRows: [RowSpan?] = []
        /// Sparse row storage for unclipped text surfaces (which can overhang
        /// the frame by `reach`).
        private var sparseRows: [Int: RowSpan] = [:]
        /// Whether any glyph has been written to this surface.
        private var hasGlyphRows = false

        /// Row → column → cell dictionary view (used by tests).
        var rows: [Int: [Int: Cell]] {
            var out: [Int: [Int: Cell]] = [:]
            if clipsToFrame {
                for (row, span) in frameRows.enumerated() {
                    if let span, !span.isEmpty { out[row] = span.asDictionary }
                }
            } else {
                for (row, span) in sparseRows where !span.isEmpty {
                    out[row] = span.asDictionary
                }
            }
            return out
        }

        /// How far past a text's frame a glyph may be drawn, in columns and
        /// rows: farther is past any screen a person reads, and the buffer
        /// made from the surface spans every cell between, so a renderer that
        /// translated by `1 / sin(t)` near zero would otherwise allocate
        /// millions of rows a frame.
        static let reach = (columns: 256, rows: 128)

        /// The rectangle a glyph's origin must lie in: the frame, and for a
        /// text ``reach`` round it.
        private let bounds: (minX: CGFloat, minY: CGFloat, maxX: CGFloat, maxY: CGFloat)

        /// The frame, in cells.
        let frame: (columns: Int, rows: Int)
        /// Whether a glyph must lie wholly inside the frame to be drawn: a
        /// canvas's must, a text's may land past it, by ``reach``.
        private let clipsToFrame: Bool
        /// How many of the context's units a row is tall: the cell aspect in a
        /// ``Canvas``, whose units are a shape's, and 1 in a text, whose are its
        /// layout's.
        let unitsPerRow: CGFloat
        /// A cell's pixels.
        let grid: (across: Int, down: Int)
        /// The grain the pixels become cells at, where they do.
        let grain: CanvasGrain
        /// What text, images and symbols are drawn through.
        let views: CanvasViews
        /// The container values of the canvas's symbols, in their order: what
        /// a symbol's tag is looked up in, with no actor to hop to.
        let symbolValues: [ContainerValues]
        /// The view's environment.
        let environment: EnvironmentValues
        /// The environment's palette, read once for the surface: a cell, a pixel
        /// and a filtered glyph each resolve their colours against it, and an
        /// environment lookup a cell was a fifth of what writing one cost.
        let palette: any Palette
        /// The depth the cells are drawn at, read once for the surface, as
        /// ``palette`` is: the render the surface is made in is the one it is
        /// drawn in.
        let colorDepth: ColorDepth
        /// What a canvas's pixels start as, where it said it is opaque.
        private let backdrop: CanvasRGBA?
        /// Whether colours mix in linear light (`ColorRenderingMode`).
        private let isLinear: Bool

        /// The pixels, once anything paints: a text that only draws glyphs, and
        /// a canvas that only writes them, make none.
        private(set) lazy var raster = CanvasRaster(
            width: frame.columns * grid.across, height: frame.rows * grid.down, fill: backdrop ?? .clear, isLinear: isLinear)
        private(set) var hasPaint = false

        /// Whether something was painted with a colour that has no channels,
        /// which a picture cannot hold.
        private(set) var hasColourWithoutChannels = false
        /// The colour a pixel's channels stand for, for each colour painted that
        /// has none of its own: the cells can spell it, as a pixel cannot.
        private(set) var spelling: [UInt32: Color] = [:]

        /// Key for ``rampTables``: the gradient (its stops and colour space)
        /// and whether it mixes in linear light. `palette` and `colorDepth` are
        /// fixed for the surface's lifetime.
        private struct RampKey: Hashable {
            let gradient: Gradient
            let linear: Bool
        }

        /// Per-canvas memo of 256-step gradient ramp tables.
        /// Key: `(gradient, linear)` — everything `rampTable(_:linear:)` reads
        /// beyond `Surface.palette` (fixed for the surface). Bound: 64 entries
        /// (cleared when full). Dropped: with this `Surface` at render end.
        private var rampTables: [RampKey: [CanvasRGBA]] = [:]
        private static let rampTableLimit = 64

        func rampTable(for gradient: Gradient, linear: Bool, build: () -> [CanvasRGBA]) -> [CanvasRGBA] {
            let key = RampKey(gradient: gradient, linear: linear)
            if let cached = rampTables[key] { return cached }
            let table = build()
            if rampTables.count >= Self.rampTableLimit { rampTables.removeAll(keepingCapacity: true) }
            rampTables[key] = table
            return table
        }

        private var lastSerial = 0

        /// How many glyphs paints have asked the share of their cell they hide
        /// (``coverGlyphs(olderThan:in:share:)``), for a test that bounds it by
        /// the glyphs under the paints.
        private(set) var glyphsAsked = 0

        /// A surface for a text whose frame is `width` × `height` cells. Units
        /// are cells, and a glyph may land past the frame, by ``reach``.
        @MainActor init(textOf width: Int, _ height: Int, context: RenderContext) {
            bounds = (
                CGFloat(-Self.reach.columns), CGFloat(-Self.reach.rows),
                CGFloat(width + Self.reach.columns), CGFloat(height + Self.reach.rows))
            frame = (width, height)
            clipsToFrame = false
            unitsPerRow = 1
            grain = context.environment.canvasGrain.inCells(of: context.environment)
            grid = grain.cellPixels
            views = CanvasViews(context: context, unitsPerRow: 1)
            symbolValues = []
            environment = context.environment
            palette = context.environment.palette
            colorDepth = ColorDepth.current
            backdrop = nil
            isLinear = false
        }

        /// A surface for a canvas of `columns` × `rows` cells at `grid` pixels
        /// a cell. A glyph lands inside the frame or nowhere: a canvas clips to
        /// its frame.
        @MainActor init(
            canvasOf columns: Int, _ rows: Int, unitsPerRow: Double, grid: (across: Int, down: Int), grain: CanvasGrain,
            backdrop: CanvasRGBA?, isLinear: Bool, symbols: [Subview], context: RenderContext
        ) {
            bounds = (0, 0, CGFloat(columns), CGFloat(rows))
            frame = (columns, rows)
            clipsToFrame = true
            self.unitsPerRow = CGFloat(unitsPerRow)
            self.grid = grid
            self.grain = grain
            self.backdrop = backdrop
            self.isLinear = isLinear
            views = CanvasViews(context: context, unitsPerRow: CGFloat(unitsPerRow), symbols: symbols)
            symbolValues = symbols.map(\.containerValues)
            environment = context.environment
            palette = context.environment.palette
            colorDepth = ColorDepth.current
        }

        /// From the context's units past its transform to pixels of the grid.
        var deviceMatrix: CGAffineTransform {
            CGAffineTransform(scaleX: CGFloat(grid.across), y: CGFloat(grid.down) / unitsPerRow)
        }

        func nextSerial() -> Int {
            lastSerial += 1
            return lastSerial
        }

        /// Says the surface's own pixels have been painted.
        func notePaint() { hasPaint = true }

        /// `color` as a pixel: its channels, or a stand-in for them where the
        /// terminal decides it and has not said (``Color/rgbComponents``).
        func pixel(of color: Color) -> CanvasRGBA {
            // Most are channels already, which the palette has no say in.
            let resolved = if case .rgb = color.value { color } else { color.resolve(with: palette) }
            if let rgb = resolved.rgbComponents {
                return CanvasRGBA(red: rgb.red, green: rgb.green, blue: rgb.blue, alpha: resolved.alpha)
            }
            hasColourWithoutChannels = true
            // A stand-in the pixels mix with, and that the cells swap back. Its
            // own value only shows where it was mixed with something else.
            let spelled = resolved.opaqueSpelling
            var stand = (red: UInt8(192), green: UInt8(192), blue: UInt8(192))
            if let known = spelling.first(where: { $0.value == spelled })?.key {
                stand = (UInt8(known >> 16 & 0xFF), UInt8(known >> 8 & 0xFF), UInt8(known & 0xFF))
            } else {
                // A channel apart per colour, so two stand-ins are two colours.
                stand.blue &+= UInt8(truncatingIfNeeded: spelling.count)
                spelling[UInt32(stand.red) << 16 | UInt32(stand.green) << 8 | UInt32(stand.blue)] = spelled
            }
            return CanvasRGBA(red: stand.red, green: stand.green, blue: stand.blue, alpha: resolved.alpha)
        }

        // MARK: Glyphs

        /// Whether a glyph at `origin`, in cells, is drawn: inside ``bounds``,
        /// which a non-finite coordinate never is.
        func reaches(_ origin: CGPoint) -> Bool {
            origin.x >= bounds.minX && origin.x <= bounds.maxX && origin.y >= bounds.minY && origin.y <= bounds.maxY
        }

        func write(_ cell: Cell, column: Int, row: Int) {
            guard cell.opacity > 0 else { return }
            // A canvas clips to its frame, and a glyph cannot be cut: one that
            // would cross the edge is not drawn. ``bounds`` admits an origin ON
            // the right and bottom edges (a point there is in the frame), which
            // put a glyph in the column or row past it, and a wide glyph in the
            // last column ran a cell over; the buffer then came out wider or
            // taller than the canvas, and a frame cutting it back left the row
            // a cell short where it cut the wide glyph.
            if clipsToFrame {
                guard column >= 0, row >= 0, column + cell.width <= frame.columns, row < frame.rows else { return }
                if frameRows.isEmpty {
                    frameRows = Array(repeating: nil, count: frame.rows)
                }
                if frameRows[row] == nil {
                    frameRows[row] = RowSpan(firstColumn: column, cell: cell)
                } else {
                    frameRows[row]?.place(cell, at: column)
                }
                hasGlyphRows = true
                return
            }
            if var line = sparseRows.removeValue(forKey: row) {
                line.place(cell, at: column)
                sparseRows[row] = line
            } else {
                sparseRows[row] = RowSpan(firstColumn: column, cell: cell)
            }
            hasGlyphRows = true
        }

        private func rowSpan(at row: Int) -> RowSpan? {
            if clipsToFrame {
                guard row >= 0, row < frameRows.count else { return nil }
                return frameRows[row]
            }
            return sparseRows[row]
        }

        /// How much of a glyph's cell a paint must hide to cover the glyph:
        /// its share of the cell times its alpha and opacity
        /// (``coverGlyphs(olderThan:share:)``).
        ///
        /// SwiftUI composites a paint over text pixel by pixel, so text under a
        /// faint fill shows through it, tinted. A cell holds a glyph or pixels,
        /// not both, and a glyph's ink cannot be tinted by what is over it; so
        /// the cell goes to whichever the eye would see more of. A paint that
        /// hides less than half the cell leaves the glyph, untinted, with the
        /// paint as its field; one that hides more takes the cell.
        static let coveringShare = 0.5

        /// A block of cells, `columns` × `rows`: where a paint may land.
        typealias CellBox = (columns: Range<Int>, rows: Range<Int>)

        /// No cells: what a paint that can hide no cell's half lands in.
        static let noCells: CellBox = (0..<0, 0..<0)

        /// The cells of the frame that `polygons`, in pixels, may touch.
        func cells(under polygons: [[CGPoint]]) -> CellBox {
            guard
                let box = CanvasRaster.pixelBox(
                    of: polygons, width: frame.columns * grid.across, height: frame.rows * grid.down)
            else { return Self.noCells }
            let columns = (box.minX / grid.across)..<((box.maxX + grid.across - 1) / grid.across)
            return (columns, (box.minY / grid.down)..<((box.maxY + grid.down - 1) / grid.down))
        }

        /// Whether a glyph lies in `cells`, or a wide one reaches into them.
        func hasGlyphs(in cells: CellBox) -> Bool {
            guard hasGlyphRows, !cells.columns.isEmpty else { return false }
            for row in cells.rows {
                guard let line = rowSpan(at: row), !line.isEmpty else { continue }
                let low = max(line.firstColumn, cells.columns.lowerBound)
                let high = min(line.endColumn, cells.columns.upperBound)
                if low < high {
                    for column in low..<high where line[column] != nil { return true }
                }
                if Self.wideGlyph(before: cells.columns.lowerBound, in: line) { return true }
            }
            return false
        }

        /// Whether a glyph that starts in the column before `column` takes
        /// that one too.
        private static func wideGlyph(before column: Int, in line: RowSpan) -> Bool {
            (line[column - 1]?.width ?? 1) > 1
        }

        /// Removes the glyphs older than `serial` whose cell `share` says the
        /// paint hides at least ``coveringShare`` of: either cell, of a wide
        /// one, as half of it cannot be drawn. A glyph and pixels cannot
        /// share a cell, so a paint that hides most of one takes it.
        ///
        /// Only the glyphs in `cells` are asked, or every glyph where it is
        /// `nil`; and a row is written only where a glyph goes, in place.
        func coverGlyphs(
            olderThan serial: Int, newerThan: Int = 0, in cells: CellBox? = nil,
            share: (_ column: Int, _ row: Int) -> Double
        ) {
            guard hasGlyphRows else { return }
            guard let cells else {
                if clipsToFrame {
                    for row in frameRows.indices where frameRows[row]?.isEmpty == false {
                        coverGlyphs(inRow: row, columns: nil, olderThan: serial, newerThan: newerThan, share: share)
                    }
                } else {
                    for row in Array(sparseRows.keys) {
                        coverGlyphs(inRow: row, columns: nil, olderThan: serial, newerThan: newerThan, share: share)
                    }
                }
                return
            }
            guard !cells.columns.isEmpty else { return }
            for row in cells.rows {
                coverGlyphs(inRow: row, columns: cells.columns, olderThan: serial, newerThan: newerThan, share: share)
            }
        }

        /// ``coverGlyphs(olderThan:newerThan:in:share:)`` over row `row`, its
        /// glyphs in `columns` or all of them.
        private func coverGlyphs(
            inRow row: Int, columns: Range<Int>?, olderThan serial: Int, newerThan: Int,
            share: (_ column: Int, _ row: Int) -> Double
        ) {
            guard let line = rowSpan(at: row), !line.isEmpty else { return }
            var covered: [Int] = []
            func asks(_ cell: Cell, at column: Int) -> Bool {
                guard cell.serial > newerThan, cell.serial < serial else { return false }
                var taken = column..<(column + max(1, cell.width))
                if let columns { taken = taken.clamped(to: columns) }
                guard !taken.isEmpty else { return false }
                glyphsAsked += 1
                return taken.contains { share($0, row) >= Self.coveringShare }
            }
            let scanStart = columns.map { max(line.firstColumn, $0.lowerBound - 1) } ?? line.firstColumn
            let scanEnd = columns.map { min(line.endColumn, $0.upperBound) } ?? line.endColumn
            if scanStart < scanEnd {
                for column in scanStart..<scanEnd {
                    if let cell = line[column], asks(cell, at: column) { covered.append(column) }
                }
            }
            guard !covered.isEmpty else { return }
            if clipsToFrame {
                for column in covered { frameRows[row]?.remove(at: column) }
            } else {
                for column in covered { sparseRows[row]?.remove(at: column) }
            }
        }

        /// The extent drawn: the smallest rectangle holding every cell
        /// written and the frame, `width` × `height` at the origin.
        func extent(including width: Int, _ height: Int) -> (minX: Int, minY: Int, maxX: Int, maxY: Int) {
            var extent = (minX: 0, minY: 0, maxX: width, maxY: height)
            guard hasGlyphRows else { return extent }
            func fold(row: Int, line: RowSpan) {
                guard !line.isEmpty else { return }
                for (offset, cell) in line.cells.enumerated() {
                    guard let cell else { continue }
                    let column = line.firstColumn + offset
                    extent.minX = min(extent.minX, column)
                    extent.maxX = max(extent.maxX, column + cell.width)
                    extent.minY = min(extent.minY, row)
                    extent.maxY = max(extent.maxY, row + 1)
                }
            }
            if clipsToFrame {
                for (row, line) in frameRows.enumerated() {
                    if let line { fold(row: row, line: line) }
                }
            } else {
                for (row, line) in sparseRows { fold(row: row, line: line) }
            }
            return extent
        }

        /// The cells as a buffer covering `extent`, its top-left the
        /// extent's, with the fade each cell was drawn at claimed for the
        /// compositor (`OpacityRegion`), and a cell nothing was drawn in left
        /// blank: what is beneath shows there.
        func buffer(covering extent: (minX: Int, minY: Int, maxX: Int, maxY: Int)) -> FrameBuffer {
            var lines: [String] = []
            var widths: [Int] = []
            var claims: [OpacityRegion] = []
            for row in extent.minY..<extent.maxY {
                let drawn = line(row: row, from: extent.minX, to: extent.maxX)
                lines.append(drawn.text)
                widths.append(max(drawn.width, extent.maxX - extent.minX))
                for var claim in drawn.claims {
                    claim.offsetY = row - extent.minY
                    claims.append(claim)
                }
            }
            var buffer = FrameBuffer(lines: lines, width: extent.maxX - extent.minX, lineWidths: widths)
            buffer.opacityRegions = claims
            return buffer
        }

        /// Row `row` of the cells between two columns: the text, the width to
        /// its last glyph, and the fades owed, each claimed at row 0.
        private func line(
            row: Int, from start: Int, to end: Int, samplingPictureBackground: Bool = false
        ) -> (text: String, width: Int, claims: [OpacityRegion]) {
            // Spelled as UTF-8 and made a String once: a String for each change
            // of style was 12.9% of a frame of cells each in a colour of its
            // own (Stress canvas-cells, 2026-12-23).
            var line: [UInt8] = []
            var state = SGRState()
            var column = start
            var drawnWidth = 0
            var claims: [OpacityRegion] = []
            let cells = rowSpan(at: row)
            while column < end {
                guard let cell = cells?[column] else {
                    if !state.isDefault {
                        line.append(contentsOf: "\u{1B}[0m".utf8)
                        state = SGRState()
                    }
                    line.append(UInt8(ascii: " "))
                    column += 1
                    continue
                }
                var style = cell.style
                if samplingPictureBackground, !style.namesBackground, !style.reversesVideo,
                    let ground = pictureBackground(column: column, width: cell.width, row: row)
                {
                    style = style.settingBackground(ground)
                }
                style.appendRendered(changingFrom: state, to: &line)
                state = style
                line.append(contentsOf: cell.character.utf8)
                if cell.opacity < 1 {
                    claims.append(
                        OpacityRegion(offsetX: column - start, offsetY: 0, width: cell.width, height: 1, opacity: cell.opacity))
                }
                for var claim in cell.claims {
                    claim.offsetX += column - start
                    claims.append(claim)
                }
                column += cell.width
                drawnWidth = column - start
            }
            if !state.isDefault { line.append(contentsOf: "\u{1B}[0m".utf8) }
            return (String.utf8Decoded(line), drawnWidth, claims)
        }

        /// The mean colour of the raster pixels under cell `(column, row)`
        /// spanning `width` columns, or `nil` when every pixel there is clear.
        /// Used when stamping glyphs over Kitty picture placeholders, which
        /// carry no SGR background of their own.
        private func pictureBackground(column: Int, width: Int, row: Int) -> Color? {
            let x0 = max(0, column * grid.across)
            let x1 = min(raster.width, (column + width) * grid.across)
            let y0 = max(0, row * grid.down)
            let y1 = min(raster.height, (row + 1) * grid.down)
            guard x0 < x1, y0 < y1 else { return nil }
            var sums = (red: 0, green: 0, blue: 0, alpha: 0, count: 0)
            for y in y0..<y1 {
                for x in x0..<x1 {
                    let pixel = raster[x, y]
                    let alpha = Int(pixel.alpha)
                    sums.red += Int(pixel.red) * alpha
                    sums.green += Int(pixel.green) * alpha
                    sums.blue += Int(pixel.blue) * alpha
                    sums.alpha += alpha
                    sums.count += 1
                }
            }
            guard sums.alpha > 0 else { return nil }
            var red = (sums.red + sums.alpha / 2) / sums.alpha
            var green = (sums.green + sums.alpha / 2) / sums.alpha
            var blue = (sums.blue + sums.alpha / 2) / sums.alpha
            let maxAlpha = sums.count * 255
            if sums.alpha < maxAlpha,
                let bg = backdrop.map({ (red: $0.red, green: $0.green, blue: $0.blue) })
                    ?? palette.background.resolve(with: palette).rgbComponents
            {
                let rem = maxAlpha - sums.alpha
                red = (red * sums.alpha + Int(bg.red) * rem + maxAlpha / 2) / maxAlpha
                green = (green * sums.alpha + Int(bg.green) * rem + maxAlpha / 2) / maxAlpha
                blue = (blue * sums.alpha + Int(bg.blue) * rem + maxAlpha / 2) / maxAlpha
            }
            // A canvas's own pixels: content, not ink a palette role could name.
            // swiftlint:disable:next framework_colour_literal
            return Color.rgb(UInt8(red), UInt8(green), UInt8(blue))
        }

        // CANVAS-PERF (one composite a run, for each of a treemap's names); overdu,
        // TUI-FEEDBACK.md M2 item 9 (the copying composite over pixel cells).
        /// `base`, whose top-left is cell (`origin.x`, `origin.y`), with every
        /// run of glyphs laid over it. A run alone, so a cell no glyph was
        /// written in stays `base`'s, and a glyph with no field of its own takes
        /// the one beneath it (``FrameBuffer/composited(with:at:)``).
        ///
        /// The runs are laid in place, a row at a time
        /// (``FrameBuffer/composite(rowOverlays:)``), which draws what one
        /// in-place composite a run (``FrameBuffer/composite(with:at:)``) drew
        /// but reads each row's line once for all its runs, and punches the
        /// claims under them once: one composite a run read the row from its
        /// start and copied every claim the canvas made, for each of a
        /// treemap's names. Not the copying
        /// `composited(with:at:)`, which gives the same buffer but rebuilds,
        /// pads and re-measures every row of it per call: over a canvas of pixel
        /// cells, whose rows are long runs of escapes, a treemap's few dozen
        /// names cost more than all its fills. In place needs `base`'s rows to be one width, which
        /// ``ShapeCells/buffer()`` and a picture's rows say they are; a base
        /// that does not say so is composited by copying, as before.
        func glyphs(
            over base: FrameBuffer, origin: (x: Int, y: Int) = (0, 0), samplingPictureBackground: Bool = false
        ) -> FrameBuffer {
            guard hasGlyphRows else { return base }
            var runs: [FrameBuffer.RowOverlay] = []
            func appendRuns(row: Int, cells: RowSpan) {
                guard !cells.isEmpty else { return }
                var column = cells.firstColumn
                let limit = cells.endColumn
                while column < limit {
                    guard cells[column] != nil else {
                        column += 1
                        continue
                    }
                    var end = column
                    while let cell = cells[end] { end += cell.width }
                    let run = line(row: row, from: column, to: end, samplingPictureBackground: samplingPictureBackground)
                    runs.append(
                        FrameBuffer.RowOverlay(
                            row: row - origin.y, column: column - origin.x, line: run.text, width: end - column,
                            opacityRegions: run.claims))
                    column = end
                }
            }
            if clipsToFrame {
                for (row, cells) in frameRows.enumerated() {
                    if let cells { appendRuns(row: row, cells: cells) }
                }
            } else {
                for (row, cells) in sparseRows.sorted(by: { $0.key < $1.key }) {
                    appendRuns(row: row, cells: cells)
                }
            }
            // Laid as one composite a run would lay each, a row's line read
            // once for all its runs (`FrameBuffer.composite(rowOverlays:)`).
            var result = base
            result.composite(rowOverlays: runs)
            return result
        }

        /// The surface as a buffer covering `extent`: the glyphs alone where
        /// nothing painted, or over the pixels' cells.
        func bufferOverPixels(covering extent: (minX: Int, minY: Int, maxX: Int, maxY: Int)) -> FrameBuffer {
            guard hasPaint else { return buffer(covering: extent) }
            let cells = pixelCells(monochrome: ColorDepth.current == .noColor).buffer()
            var base = cells
            if extent.minX != 0 || extent.minY != 0 || extent.maxX != frame.columns || extent.maxY != frame.rows {
                let width = extent.maxX - extent.minX
                let blank = String(repeating: " ", count: width)
                base = FrameBuffer(
                    lines: Array(repeating: blank, count: extent.maxY - extent.minY), width: width,
                    lineWidths: Array(repeating: width, count: extent.maxY - extent.minY))
                base = base.composited(with: cells, at: (x: -extent.minX, y: -extent.minY))
            }
            return glyphs(over: base, origin: (extent.minX, extent.minY))
        }

        /// The pixels as cells at the grain.
        func pixelCells(monochrome: Bool) -> ShapeCells {
            CanvasCells.cells(
                of: raster, grain: grain, columns: frame.columns, rows: frame.rows, monochrome: monochrome, backdrop: backdrop,
                spelling: spelling)
        }
    }
}
