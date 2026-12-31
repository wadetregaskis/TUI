//  🖥️ TUI — A Terminal UI framework for Swift
//  GraphicsContext+Pixels.swift
//
//  TUI additions to `GraphicsContext`, named apart from SwiftUI's: addressing
//  the grid a canvas draws on, a pixel or a cell at a time.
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
    /// The size of the grid this context draws on, in pixels — a TUI addition.
    /// What ``setPixel(x:y:to:)`` addresses: it changes with the terminal and
    /// ``View/canvasGrain(_:)``, so read it rather than assuming one.
    public var pixelGrid: (width: Int, height: Int) {
        (surface.frame.columns * surface.grid.across, surface.frame.rows * surface.grid.down)
    }

    /// Sets one pixel of the grid — a TUI addition, for a plot or a cellular
    /// automaton, where a path would be a square per point. In the grid's
    /// coordinates (``pixelGrid``), past the transform; under the opacity, blend
    /// mode, colour filters and clip.
    ///
    /// - Parameters:
    ///   - x: The pixel's column, from the left.
    ///   - y: The pixel's row, from the top.
    ///   - color: Its colour.
    public func setPixel(x: Int, y: Int, to color: Color) {
        // The pixel's cell, where its share of it can hide half: only at a
        // grain of one or two pixels a cell. A finer grain's pixel asks no glyph.
        let grid = pixelGrid
        let (across, down) = (surface.grid.across, surface.grid.down)
        let reaches = x >= 0 && y >= 0 && x < grid.width && y < grid.height
        let cells: Surface.CellBox =
            reaches && opacity / Double(across * down) >= Surface.coveringShare
            ? (x / across..<x / across + 1, y / down..<y / down + 1) : Surface.noCells
        paint(.flat(surface.pixel(of: color)), over: cells) { raster, source, opacity, mode, clip in
            raster.paintPixel(x: x, y: y, source: source, opacity: opacity, mode: mode, clip: clip)
        } covering: { [surface] column, row in
            let (across, down) = (surface.grid.across, surface.grid.down)
            let (width, height) = (surface.frame.columns * across, surface.frame.rows * down)
            guard x >= 0, y >= 0, x < width, y < height else { return 0 }
            return x / across == column && y / down == row ? 1 / Double(across * down) : 0
        }
    }

    /// Draws a line one pixel wide with no antialiasing between two points — a
    /// TUI addition. ``stroke(_:with:lineWidth:)`` blends a thin line's edge, so
    /// at a grain of a few pixels a cell it thickens and fades; this keeps it
    /// sharp, one pixel a step, as a plot wants.
    ///
    /// - Parameters:
    ///   - start: Where it starts, in the context's coordinates.
    ///   - end: Where it ends, the last pixel included.
    ///   - shading: What to paint it with.
    public func drawLine(from start: CGPoint, to end: CGPoint, with shading: Shading) {
        let device = transform.concatenating(surface.deviceMatrix)
        let (from, to) = (start.applying(device), end.applying(device))
        let grid = pixelGrid
        // Non-finite, or too far off to walk: no line reaches the grid from
        // there in a number of steps worth taking.
        let limit = CGFloat(1 << 16)
        guard from.x.isFinite, from.y.isFinite, to.x.isFinite, to.y.isFinite,
            abs(from.x) < limit, abs(from.y) < limit, abs(to.x) < limit, abs(to.y) < limit
        else { return }
        let pixelBounds = CGRect(
            x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y))
        let source = source(of: shading, bounds: pixelBounds)
        var points: [(x: Int, y: Int)] = []
        var (x, y) = (Int(cells: Double(from.x.rounded(.down))), Int(cells: Double(from.y.rounded(.down))))
        let (lastX, lastY) = (Int(cells: Double(to.x.rounded(.down))), Int(cells: Double(to.y.rounded(.down))))
        let (deltaX, deltaY) = (abs(lastX - x), -abs(lastY - y))
        let (stepX, stepY) = (x < lastX ? 1 : -1, y < lastY ? 1 : -1)
        var error = deltaX + deltaY
        while true {
            if x >= 0, y >= 0, x < grid.width, y < grid.height { points.append((x, y)) }
            if x == lastX, y == lastY { break }
            let doubled = 2 * error
            if doubled >= deltaY {
                error += deltaY
                x += stepX
            }
            if doubled <= deltaX {
                error += deltaX
                y += stepY
            }
        }
        // A line a pixel wide hides no cell's half, and asks no glyph.
        paint(source, over: Surface.noCells) { raster, source, opacity, mode, clip in
            for point in points {
                raster.paintPixel(x: point.x, y: point.y, source: source, opacity: opacity, mode: mode, clip: clip)
            }
        } covering: { _, _ in 0 }
    }

    /// Draws a bitmap to fill `rect` — a TUI addition, for a dense picture your
    /// program computes, without making an ``Image`` of it each frame.
    ///
    /// - Parameters:
    ///   - pixels: The colours, row by row from the top: `width` × `height` of
    ///     them, or nothing is drawn.
    ///   - width: How many pixels a row has.
    ///   - height: How many rows.
    ///   - rect: Where to draw it, in the context's coordinates. Each pixel is a
    ///     sharp block of it.
    public func drawPixels(_ pixels: [Color], width: Int, height: Int, in rect: CGRect) {
        let (expected, overflow) = width.multipliedReportingOverflow(by: height)
        guard width > 0, height > 0, !overflow, pixels.count == expected, rect.width > 0, rect.height > 0 else { return }
        let device = transform.concatenating(surface.deviceMatrix)
        let det = device.a * device.d - device.b * device.c
        guard det.isFinite, abs(det) > 1e-12 else { return }
        let inverse = device.inverted()
        let colours = Self.surfacePixels(of: pixels, width: width, on: surface)
        let polygons = [
            [
                CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
                CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY),
            ].map { $0.applying(device) }
        ]
        let cells = surface.cells(under: polygons)
        let source = Self.source(
            of: colours, width: width, height: height, in: rect, device: device,
            x: (cells.columns.lowerBound * surface.grid.across)..<(cells.columns.upperBound * surface.grid.across),
            y: (cells.rows.lowerBound * surface.grid.down)..<(cells.rows.upperBound * surface.grid.down))
        let across = CGFloat(surface.grid.across)
        let down = CGFloat(surface.grid.down)
        paint(source, over: cells) { raster, source, opacity, mode, clip in
            raster.paint(polygons: polygons, evenOdd: false, antialiased: false, source: source, opacity: opacity, mode: mode, clip: clip)
        } covering: { column, row in
            let centre = CGPoint(x: (CGFloat(column) + 0.5) * across, y: (CGFloat(row) + 0.5) * down)
            return rect.contains(centre.applying(inverse)) ? 1.0 : 0.0
        }
    }

    /// A bitmap of `width` × `height` `colours` stretched over `rect`, for the
    /// pixels `x` × `y`: each shows the one its middle falls in, or the nearest.
    ///
    /// - Parameter device: What takes `rect` to pixels. It can be undone.
    static func source(
        of colours: [CanvasRGBA], width: Int, height: Int, in rect: CGRect, device: CGAffineTransform,
        x: Range<Int>, y: Range<Int>
    ) -> CanvasSource {
        let inverse = device.inverted()
        func place(_ x: Int, _ y: Int) -> (column: Int, row: Int) {
            let point = CGPoint(x: CGFloat(x) + 0.5, y: CGFloat(y) + 0.5).applying(inverse)
            let column: Double = Double((point.x - rect.minX) / rect.width) * Double(width)
            let row: Double = Double((point.y - rect.minY) / rect.height) * Double(height)
            return (
                max(0, min(width - 1, Int(clamping: column.rounded(.down)))),
                max(0, min(height - 1, Int(clamping: row.rounded(.down))))
            )
        }
        // Measured (Stress app-shapes/picture-scroll, sprites two cells by one, release): over so few pixels, working out
        // the columns and rows first cost more than it saved, 5.7% of a frame.
        if x.count * y.count >= 128,
            let blocks = CanvasBlocks(colours, width: width, x: x, y: y, device: device, place: place)
        {
            return .blocks(blocks)
        }
        return .sampled { x, y in
            let (column, row) = place(x, y)
            return colours[row * width + column]
        }
    }

    // Profiled (Stress app-shapes/pixel-timeline-hover, 200 × 50, release):
    // converting each of a bitmap's 40,000 pixels was 17.7% of a frame, most of
    // it handing the palette to `Color.resolve(with:)` once a pixel.
    /// `pixels`' colours as `surface`'s pixels. Channels are copied; any other
    /// colour is converted once per run of it: a pixel the same colour as the one
    /// before it, or the one above it, takes that one's pixel.
    ///
    /// The same pixels as converting every one: ``Surface/pixel(of:)`` gives
    /// one colour one pixel every time it is asked. Its only other effect, the
    /// stand-in a colour with no channels is given, is made at the first asking.
    private static func surfacePixels(of pixels: [Color], width: Int, on surface: Surface) -> [CanvasRGBA] {
        var converted: [CanvasRGBA] = []
        converted.reserveCapacity(pixels.count)
        for index in pixels.indices {
            let colour = pixels[index]
            // Read here, which costs less than comparing it with a neighbour or
            // asking for it.
            // swiftlint:disable:next framework_colour_literal - content's channels read, no ink stated
            if case .rgb(let red, let green, let blue) = colour.value {
                converted.append(CanvasRGBA(red: red, green: green, blue: blue, alpha: colour.alpha))
            } else if !index.isMultiple(of: width), pixels[index - 1] == colour {
                converted.append(converted[index - 1])
            } else if index >= width, pixels[index - width] == colour {
                converted.append(converted[index - width])
            } else {
                converted.append(surface.pixel(of: colour))
            }
        }
        return converted
    }

    /// Writes a character into a whole cell — a TUI addition, for what only a
    /// terminal has: a line-drawing corner, a glyph at an exact cell. In cells,
    /// past the transform; under the opacity, colour filters, clip and
    /// ``textAttributes``. A character wider than a cell takes the next too.
    ///
    /// - Parameters:
    ///   - column: The cell's column.
    ///   - row: The cell's row.
    ///   - character: What to write.
    ///   - foreground: The character's colour; the terminal's own if `nil`.
    ///   - background: The colour behind it; what is drawn beneath it if `nil`.
    public func setCell(column: Int, row: Int, to character: Character, foreground: Color? = nil, background: Color? = nil) {
        guard surface.reaches(CGPoint(x: CGFloat(column), y: CGFloat(row))) else { return }
        let style = surface.cellStyle(foreground: foreground, background: background)
        writeGlyph(String(character), width: max(1, character.terminalWidth), style: style, column: column, row: row)
    }
}

extension GraphicsContext.Surface {
    // Profiled (fun's Lightfoot, release): each colour spelled as an
    // escape sequence and parsed back, and the palette and depth read from the
    // environment, a cell at a time, were most of `setCell`.
    /// The style ``GraphicsContext/setCell(column:row:to:foreground:background:)``
    /// writes a cell in: its colours resolved against the surface's palette and
    /// quantised to its depth, stated on a style with nothing else, exactly as
    /// parsing their escape sequences states them.
    ///
    /// Which is not quite ``SGRState/settingForeground(_:depth:)``: that keeps
    /// the terminal's own colours as stated codes, 39 and 49, where a parse of
    /// `ESC[39m` or `ESC[49m` leaves the slot empty, and the cell said nothing
    /// else, so the two draw different bytes. A colour at ``ColorDepth/noColor``
    /// states nothing, as its empty sequence did.
    func cellStyle(foreground: Color?, background: Color?) -> SGRState {
        var style = SGRState()
        guard colorDepth != .noColor else { return style }
        if let foreground {
            let ink = foreground.resolve(with: palette).opaqueSpelling.sgrForeground(depth: colorDepth)
            style.setForeground(ink == .statedTerminalInk ? nil : ink)
        }
        if let background {
            let field = background.resolve(with: palette).opaqueSpelling.sgrBackground(depth: colorDepth)
            style.setBackground(field == .statedTerminalField ? nil : field)
        }
        return style
    }
}
