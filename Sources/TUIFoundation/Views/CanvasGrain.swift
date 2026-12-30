//  🖥️ TUI — A Terminal UI framework for Swift
//  CanvasGrain.swift
//
//  How finely a `Canvas` draws in a cell: a TUI addition, since a pixel in
//  SwiftUI is whatever the display has, and a terminal offers several answers.
//
//  Created by Wade Tregaskis
//  License: MIT

/// How finely a ``Canvas`` draws — a TUI addition; see
/// ``View/canvasGrain(_:)``.
///
/// ``automatic`` and ``pixels(downsampledBy:)`` draw a picture where the terminal
/// shows them. Every other grain is a vocabulary of glyphs: a cell draws one of
/// them in two colours, so a finer grain gives sharper edges, not more colours.
public struct CanvasGrain: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case cells, halfBlocks, quadrants, sextants, octants, braille
    }

    /// The glyphs it draws in; `nil` for ``automatic`` and
    /// ``pixels(downsampledBy:)``, which draw a picture where they can.
    let kind: Kind?

    /// How many of the terminal's pixels, each way, make one of the picture's;
    /// `nil` where that wasn't said.
    var downsampling: Int?

    /// The finest the terminal offers: the terminal's own pixels where it
    /// places pictures in its cell grid (``View/terminalGraphics(_:)`` and
    /// ``View/gradientGraphics(_:)`` can turn them off), otherwise
    /// ``quadrants``, or ``halfBlocks`` where quadrants wouldn't draw well:
    /// where the terminal's font has none (the classic Windows console in its
    /// default font, Consolas), or where the terminal draws block glyphs short
    /// of the line (Apple's Terminal), so a quadrant's top would stand lower
    /// than the colour of the cell beside it.
    ///
    /// On Kitty virtual-placement terminals, a canvas larger than 297 cells is
    /// tiled into strips and side-by-side bands automatically; on Sixel and
    /// classic-placement terminals, a canvas wider than 297 columns draws
    /// glyphs.
    ///
    /// A picture keeps at least eight pixels each way in a cell, if the terminal
    /// has them, and few more: 8 × 17 where its cell is 16 × 34. For all of
    /// them, ask for ``pixels(downsampledBy:)``.
    public static let automatic = Self(kind: nil)

    /// The terminal's own pixels, or one for each square of `factor` × `factor`
    /// of them: `1` is every pixel the terminal has, `2` a quarter of them.
    ///
    /// For what has more detail than ``automatic`` keeps, such as a photograph,
    /// small print or an ``EmojiPicture``:
    ///
    /// ```swift
    /// Canvas { context, size in
    ///     context.draw(photograph, in: CGRect(origin: .zero, size: size))
    /// }
    /// .canvasGrain(.pixels())
    /// ```
    ///
    /// It costs more: on a Retina display, a canvas at `1` has four times the
    /// pixels of an ``automatic`` one to draw, and to send whenever they change.
    ///
    /// A factor that doesn't divide the terminal's cell into whole pixels, or
    /// that leaves the canvas more than four million of them, is taken as the
    /// next one up that does neither. ``GraphicsContext/pixelGrid`` says how
    /// many there are.
    ///
    /// Where the terminal shows no pictures, this is ``automatic``.
    ///
    /// - Parameter factor: How many of the terminal's pixels, each way, make one
    ///   of the canvas's; from 1.
    /// - Returns: The grain.
    public static func pixels(downsampledBy factor: Int = 1) -> Self {
        Self(kind: nil, downsampling: max(1, factor))
    }

    /// One colour a cell.
    public static let cells = Self(kind: .cells)

    /// Two pixels a cell, one above the other, each its own colour: `▀ ▄`. What
    /// a ``Shape`` is rasterised at.
    public static let halfBlocks = Self(kind: .halfBlocks)

    /// Two pixels by two: `▘ ▝ ▖ ▗ ▚ ▞ ▙ ▛ ▜ ▟`.
    public static let quadrants = Self(kind: .quadrants)

    /// Two pixels by three, from Symbols for Legacy Computing (Unicode 13).
    /// A terminal or font without them draws boxes instead, so this is asked
    /// for, never assumed.
    public static let sextants = Self(kind: .sextants)

    /// Two pixels by four, from Symbols for Legacy Computing Supplement
    /// (Unicode 16): the finest solid grain, and the least widely drawn.
    public static let octants = Self(kind: .octants)

    /// Two pixels by four, as Braille dots: as fine as ``octants`` and in
    /// nearly every font, with gaps between the dots, so it suits lines and
    /// plots better than filled areas.
    public static let braille = Self(kind: .braille)

    /// The most pixels a canvas sends as a picture a frame. Past 4 megapixels,
    /// a 16 MB array for one canvas, it draws in cells.
    static var largestPicture: Int { 1 << 22 }

    /// The pixels a cell has in the picture of a canvas of `columns` × `rows`
    /// cells, each `cell` of the terminal's pixels. `nil` where the canvas draws
    /// in cells: at a grain of glyphs, or too big for a picture.
    ///
    /// Always the cell's size over a factor that divides it both ways, as a
    /// ramp's picture is, so the terminal's fit is exact.
    func pictureGrid(cellPixels cell: TerminalCellPixels, columns: Int, rows: Int) -> (across: Int, down: Int)? {
        guard kind == nil else { return nil }
        /// The cell at `factor`, where it's whole pixels, `least` each way at
        /// the fewest.
        func grid(_ factor: Int, least: Int) -> (across: Int, down: Int)? {
            guard cell.width.isMultiple(of: factor), cell.height.isMultiple(of: factor),
                cell.width / factor >= least, cell.height / factor >= least
            else { return nil }
            return (cell.width / factor, cell.height / factor)
        }
        func fits(_ grid: (across: Int, down: Int)) -> Bool {
            columns * grid.across * rows * grid.down <= Self.largestPicture
        }
        let coarsest = max(1, min(cell.width, cell.height))
        guard let downsampling else {
            // The coarsest that keeps what a ramp's cell does.
            let least = GradientRaster.minimumPixelsPerCell
            let chosen = (1...coarsest).reversed().lazy.compactMap { grid($0, least: least) }.first ?? (cell.width, cell.height)
            return fits(chosen) ? chosen : nil
        }
        // As fine as asked, or the nearest coarser that fits; with none, the
        // nearest finer. Two pixels a cell each way is what quadrants have.
        let asked = min(downsampling, coarsest)
        for factor in Array(asked...coarsest) + (1..<asked).reversed() {
            if let chosen = grid(factor, least: 2), fits(chosen) { return chosen }
        }
        return nil
    }

    /// The glyphs this grain draws in, ``automatic``'s being ``quadrants``.
    var resolvedKind: Kind { kind ?? .quadrants }

    /// This grain where the terminal `environment` describes draws it in
    /// cells: ``automatic`` is ``halfBlocks`` where the font has no quadrants
    /// (``EnvironmentValues/fontHasQuadrants``) or the terminal draws Block
    /// Elements short of the line (``EnvironmentValues/blockElementsFillTheLine``),
    /// and every grain asked for by name is itself, as a grain the font may
    /// lack is asked for, never assumed.
    ///
    /// Short of the line, a glyph's ink misses the top of its cell, where a
    /// cell of one colour (a space on its field) fills it: Apple's Terminal
    /// inks 22 of a line's 28 pixels, leaving 5 above and 1 below. Half blocks
    /// keep that from showing where quadrants can't. A cell of two colours is
    /// `▄` on the top's field, which reaches the top; and the bottom half of a
    /// shape's edge is `▄` alone. Only a top half over nothing, `▀`, still
    /// shows the gap. Quadrants would show it in every cell whose ink reaches
    /// the top, `▘ ▝ ▛ ▜ ▙ ▟` among them: the edge of an area chart, which
    /// rose and fell by a sixth of a row as it scrolled. (`BlockElementDrawing`
    /// keeps a shape's corners out of quadrants there for the same reason.)
    func inCells(of environment: EnvironmentValues) -> Self {
        kind == nil && !BlockElementDrawing(environment).drawsQuadrants ? .halfBlocks : self
    }
}

extension EnvironmentValues {
    private struct CanvasGrainKey: EnvironmentKey {
        static let defaultValue = CanvasGrain.automatic
    }

    /// How finely the ``Canvas`` views beneath draw. See
    /// ``View/canvasGrain(_:)``.
    public var canvasGrain: CanvasGrain {
        get { self[CanvasGrainKey.self] }
        set { self[CanvasGrainKey.self] = newValue }
    }
}

extension View {
    /// Sets how finely the ``Canvas`` views within this view draw — a TUI
    /// addition, as SwiftUI's canvas draws in the display's pixels.
    ///
    /// The default is fine enough for most drawing (``CanvasGrain/automatic``).
    /// Ask for ``CanvasGrain/pixels(downsampledBy:)`` for every pixel the
    /// terminal has, or name a grain of glyphs for a look,
    /// or to reach further on a terminal you know draws it:
    ///
    /// ```swift
    /// Canvas { context, size in
    ///     context.stroke(plot, with: .color(.green), lineWidth: 0.5)
    /// }
    /// .canvasGrain(.braille)
    /// ```
    ///
    /// - Parameter grain: The grain to draw at.
    /// - Returns: A view whose canvases draw at `grain`.
    nonisolated public func canvasGrain(_ grain: CanvasGrain) -> some View {
        environment(\.canvasGrain, grain)
    }
}
