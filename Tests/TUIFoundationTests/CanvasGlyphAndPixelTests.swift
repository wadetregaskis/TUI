//  🖥️ TUI — A Terminal UI framework for Swift
//  CanvasGlyphAndPixelTests.swift
//
//  A `Canvas`'s text and symbols, which are cells, and TUI's additions that
//  address its grid.
//
//  Created by Wade Tregaskis
//  License: MIT

#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUIStyling
@testable import TUITestSupport

private let red = Color.rgb(255, 0, 0)
private let blue = Color.rgb(0, 0, 255)

@MainActor
@Suite("Canvas: glyphs and the pixel grid")
struct CanvasGlyphAndPixelTests {
    // MARK: Text and symbols

    @Test("Text lands on the cell its anchor says, and over pixels takes them as its field")
    func textOverPixels() {
        let canvas = Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(red))
            context.draw(Text(verbatim: "Hi"), at: CGPoint(x: 1, y: 2), anchor: .topLeading)
        }
        let buffer = canvasDrawn(canvas.canvasGrain(.quadrants), columns: 4, rows: 2)
        #expect(buffer.lines.map(\.stripped) == ["    ", " Hi "] as [String])
        let cell = paintedCells(buffer.lines[1])[1]
        #expect(cell.glyph == "H")
        #expect(cell.state.backgroundColour == .rgb(255, 0, 0))
    }

    @Test("Text centres on its point by default, and measures in units")
    func textMeasure() {
        var measured = CGSize.zero
        let canvas = Canvas { context, size in
            let resolved = context.resolve(Text(verbatim: "abcd"))
            measured = resolved.measure(in: size)
            context.draw(resolved, at: CGPoint(x: size.width / 2, y: size.height / 2))
        }
        let buffer = canvasDrawn(canvas, columns: 8, rows: 3)
        #expect(measured == CGSize(width: 4, height: 2), "a line is a row, two units")
        #expect(buffer.lines[1].stripped == "  abcd  ")
    }

    @Test("Text in a rectangle wraps to it")
    func textInRect() {
        let canvas = Canvas { context, _ in
            context.draw(Text(verbatim: "aa bb"), in: CGRect(x: 0, y: 0, width: 2, height: 4))
        }
        let buffer = canvasDrawn(canvas, columns: 4, rows: 2)
        #expect(buffer.lines.map(\.stripped) == ["aa  ", "bb  "] as [String])
    }

    @Test("A resolved text's shading is the colour it draws in")
    func textShading() {
        let canvas = Canvas { context, _ in
            var resolved = context.resolve(Text(verbatim: "x"))
            resolved.shading = .color(red)
            context.draw(resolved, at: .zero, anchor: .topLeading)
        }
        #expect(paintedCells(canvasDrawn(canvas).lines[0])[0].ink == .rgb(255, 0, 0))
    }

    @Test("A zero-width grapheme in a text takes no cell: it is written with the glyph before it")
    func zeroWidthGrapheme() {
        let surface = canvasSurface(columns: 4, rows: 1) { context, _ in
            context.draw(Text(verbatim: "a\u{200B}b"), at: .zero, anchor: .topLeading)
            context.draw(Text(verbatim: "\u{200F}c"), at: CGPoint(x: 3, y: 0), anchor: .topLeading)
        }
        #expect(surface.rows[0]?[0]?.character == "a\u{200B}")
        #expect(surface.rows[0]?[1]?.character == "b")
        #expect(surface.rows[0]?[3]?.character == "c", "a mark with no glyph before it is dropped")
        #expect(surface.rows[0]?.count == 3)
        let buffer = surface.buffer(covering: surface.extent(including: 4, 1))
        #expect(buffer.lines[0].strippedLength == buffer.lineWidths?[0])
    }

    @Test("A shape over most of a glyph's cell covers the glyph; a glyph drawn after it stays")
    func glyphsAndPixelsTakeTurns() {
        let canvas = Canvas { context, _ in
            context.draw(Text(verbatim: "ab"), at: .zero, anchor: .topLeading)
            context.fill(Path(CGRect(x: 1, y: 0, width: 1, height: 2)), with: .color(red))
            context.draw(Text(verbatim: "c"), at: CGPoint(x: 3, y: 0), anchor: .topLeading)
            context.fill(Path(CGRect(x: 3, y: 0, width: 0.25, height: 0.25)), with: .color(red))
        }
        let buffer = canvasDrawn(canvas.canvasGrain(.cells), columns: 4, rows: 1)
        #expect(buffer.lines[0].stripped == "a  c")
    }

    @Test("setPixel with negative y does not erase glyph in row 0 at half-block grain")
    func setPixelNegativeYDoesNotEraseGlyph() {
        let canvas = Canvas { context, _ in
            context.draw(Text(verbatim: "a"), at: .zero, anchor: .topLeading)
            context.setPixel(x: 0, y: -1, to: red)
        }
        let buffer = canvasDrawn(canvas.canvasGrain(.halfBlocks), columns: 2, rows: 1)
        #expect(buffer.lines[0].stripped.hasPrefix("a"))
    }

    @Test("A clip keeps a glyph whole or not at all")
    func clipKeepsGlyphsWhole() {
        let canvas = Canvas { context, _ in
            context.clip(to: Path(CGRect(x: 0, y: 0, width: 1.75, height: 2)))
            context.draw(Text(verbatim: "abc"), at: .zero, anchor: .topLeading)
        }
        #expect(canvasDrawn(canvas, columns: 3, rows: 1).lines[0].stripped == "ab ")
    }

    @Test("A clip keeps a character two cells wide only where it keeps both")
    func clipAcrossAWideGlyph() {
        func drawn(from start: CGFloat, to end: CGFloat) -> String {
            let canvas = Canvas { context, _ in
                context.clip(to: Path(CGRect(x: start, y: 0, width: end - start, height: 2)))
                context.draw(Text(verbatim: "ab漢c"), at: .zero, anchor: .topLeading)
            }
            return canvasDrawn(canvas, columns: 5, rows: 1).lines[0].stripped
        }
        #expect(drawn(from: 0, to: 5) == "ab漢c")
        #expect(drawn(from: 0, to: 4) == "ab漢 ")
        #expect(drawn(from: 0, to: 3) == "ab   ")
        #expect(drawn(from: 3, to: 5) == "    c")
    }

    @Test("A fill over either half of a character two cells wide takes it")
    func fillAcrossAWideGlyph() {
        for column in 2...3 {
            let canvas = Canvas { context, _ in
                context.draw(Text(verbatim: "ab漢c"), at: .zero, anchor: .topLeading)
                context.fill(Path(CGRect(x: column, y: 0, width: 1, height: 2)), with: .color(red))
            }
            let line = canvasDrawn(canvas, columns: 5, rows: 1).lines[0].stripped
            #expect(!line.contains("漢") && line.hasPrefix("ab") && line.hasSuffix("c"), "\(line)")
        }
    }

    @Test("A glyph drawn in a layer takes the opacity the layer lands at, and stays on top of it")
    func glyphInALayer() {
        var regions: [OpacityRegion] = []
        let canvas = Canvas { context, _ in
            context.opacity = 0.5
            context.drawLayer { layer in
                layer.fill(Path(CGRect(x: 0, y: 0, width: 2, height: 2)), with: .color(red))
                layer.draw(Text(verbatim: "a"), at: .zero, anchor: .topLeading)
            }
        }
        let buffer = canvasDrawn(canvas.canvasGrain(.cells), columns: 2, rows: 1)
        regions = buffer.opacityRegions
        #expect(buffer.lines[0].stripped.hasPrefix("a"))
        #expect(regions.contains { $0.offsetX == 0 && $0.opacity == 0.5 })
    }

    @Test("A layer that masks takes the glyphs outside it, and leaves those it covers")
    func layerMasksGlyphs() {
        func masked(_ mode: GraphicsContext.BlendMode) -> String {
            let canvas = Canvas { context, _ in
                context.draw(Text(verbatim: "abcd"), at: .zero, anchor: .topLeading)
                context.blendMode = mode
                context.drawLayer { $0.fill(Path(CGRect(x: 0, y: 0, width: 2, height: 2)), with: .color(red)) }
            }
            return canvasDrawn(canvas.canvasGrain(.cells), columns: 4, rows: 1).lines[0].stripped
                .replacingOccurrences(of: " ", with: ".").padding(toLength: 4, withPad: ".", startingAt: 0)
        }
        #expect(masked(.destinationIn) == "ab..")
        #expect(masked(.copy) == "....")
        #expect(masked(.normal) == "..cd")
    }

    @Test("A symbol is found by its tag, sized as its view, and drawn where it is asked")
    func symbols() {
        var size = CGSize.zero
        var missing: GraphicsContext.ResolvedSymbol?
        let canvas = Canvas { context, _ in
            missing = context.resolveSymbol(id: "nothing")
            guard let symbol = context.resolveSymbol(id: "dot") else { return }
            size = symbol.size
            context.draw(symbol, at: CGPoint(x: 3, y: 2), anchor: .topLeading)
            context.draw(symbol, at: .zero, anchor: .topLeading)
        } symbols: {
            Text(verbatim: "other").tag("other")
            Text(verbatim: "••").tag("dot")
        }
        let buffer = canvasDrawn(canvas, columns: 6, rows: 2)
        #expect(missing == nil)
        #expect(size == CGSize(width: 2, height: 2))
        #expect(buffer.lines.map(\.stripped) == ["••    ", "   •• "] as [String])
    }

    @Test("A foreach's rows are symbols by their elements' ids")
    func symbolsFromForEach() {
        let canvas = Canvas { context, _ in
            guard let symbol = context.resolveSymbol(id: 2) else { return }
            context.draw(symbol, at: .zero, anchor: .topLeading)
        } symbols: {
            ForEach(1..<4, id: \.self) { Text(verbatim: "\($0)") }
        }
        #expect(canvasDrawn(canvas, columns: 1, rows: 1).lines[0].stripped == "2")
    }

    // MARK: A text renderer's context

    @Test("A text renderer can paint too, in cells' units, beneath its glyphs")
    func textRendererFill() {
        struct Underlay: TextRenderer {
            func draw(layout: Text.Layout, in ctx: inout GraphicsContext) {
                ctx.fill(Path(CGRect(x: 0, y: 0, width: 1, height: 1)), with: .color(.rgb(255, 0, 0)))
                for line in layout { ctx.draw(line) }
            }
        }
        let buffer = canvasDrawn(Text(verbatim: "ab").textRenderer(Underlay()), columns: 2, rows: 1)
        #expect(buffer.lines[0].stripped == "ab")
        #expect(paintedCells(buffer.lines[0])[0].state.backgroundColour == .rgb(255, 0, 0))
        #expect(paintedCells(buffer.lines[0])[1].state.backgroundColour == nil)
    }

    // MARK: TUI's additions

    @Test("The pixel grid is the grain's")
    func pixelGrid() {
        func grid(_ grain: CanvasGrain) -> (Int, Int) {
            var seen = (0, 0)
            _ = canvasSurface(columns: 3, rows: 2, grain: grain) { context, _ in seen = context.pixelGrid }
            return seen
        }
        #expect(grid(.cells) == (3, 2))
        #expect(grid(.halfBlocks) == (3, 4))
        #expect(grid(.quadrants) == (6, 4))
        #expect(grid(.sextants) == (6, 6))
        #expect(grid(.octants) == (6, 8))
        #expect(grid(.braille) == (6, 8))
    }

    @Test("setPixel sets exactly one, past the transform, and off the grid is nothing")
    func setPixel() {
        let drawn = canvasSurface(columns: 2, rows: 1) { context, _ in
            context.translateBy(x: 1, y: 0)
            context.setPixel(x: 2, y: 1, to: red)
            context.setPixel(x: -1, y: 0, to: red)
            context.setPixel(x: 99, y: 0, to: red)
        }
        #expect(canvasLetters(drawn) == ["....", "..R."])
    }

    @Test("setPixel honours the clip")
    func setPixelClipped() {
        let drawn = canvasSurface(columns: 2, rows: 1) { context, _ in
            context.clip(to: Path(CGRect(x: 0, y: 0, width: 1, height: 2)))
            context.setPixel(x: 0, y: 0, to: red)
            context.setPixel(x: 3, y: 0, to: red)
        }
        #expect(canvasLetters(drawn)[0] == "R...")
    }

    @Test("drawLine is one pixel a step, sharp, its end included")
    func drawLine() {
        let drawn = canvasSurface(columns: 2, rows: 2) { context, _ in
            // Pixels are half a unit across and a unit down.
            context.drawLine(from: CGPoint(x: 0.25, y: 0.5), to: CGPoint(x: 1.75, y: 3.5), with: .color(red))
        }
        #expect(canvasLetters(drawn) == ["R...", ".R..", "..R.", "...R"] as [String])
    }

    @Test("drawPixels fills its rectangle with sharp blocks")
    func drawPixels() {
        let drawn = canvasSurface(columns: 2, rows: 1) { context, size in
            context.drawPixels([red, blue], width: 2, height: 1, in: CGRect(origin: .zero, size: size))
            context.drawPixels([red], width: 2, height: 1, in: CGRect(origin: .zero, size: size))
        }
        #expect(canvasLetters(drawn) == ["RRBB", "RRBB"] as [String], "and a count that does not fit draws nothing")
    }

    @Test("drawPixels draws a bitmap of runs as one drawn a pixel at a time, a palette's colours among them")
    func drawPixelsRuns() {
        // Runs across and down, colours met again after others, and two of the
        // palette's, which a pixel cannot hold and the cells spell back.
        let colours: [Color] = [red, blue, .clear, .accentColor, .secondary, red.opacity(0.5)]
        let (width, height) = (8, 4)
        let pixels: [Color] = (0..<(width * height)).map { (index: Int) -> Color in
            let place: Int = index % width / 3 + index / width / 2
            return colours[place % colours.count]
        }
        let whole = canvasDrawn(
            Canvas { context, size in
                context.drawPixels(pixels, width: width, height: height, in: CGRect(origin: .zero, size: size))
            }.canvasGrain(.quadrants), columns: 4, rows: 2)
        let single = canvasDrawn(
            Canvas { context, size in
                let pixel = CGSize(width: size.width / CGFloat(width), height: size.height / CGFloat(height))
                for (index, colour) in pixels.enumerated() {
                    let origin = CGPoint(x: CGFloat(index % width) * pixel.width, y: CGFloat(index / width) * pixel.height)
                    context.drawPixels([colour], width: 1, height: 1, in: CGRect(origin: origin, size: pixel))
                }
            }.canvasGrain(.quadrants), columns: 4, rows: 2)
        #expect(whole.lines == single.lines)
        #expect(whole.opacityRegions == single.opacityRegions)
    }

    @Test("setCell writes a whole cell, with its colours")
    func setCell() {
        let canvas = Canvas { context, _ in
            context.setCell(column: 1, row: 0, to: "┼", foreground: red, background: blue)
            context.setCell(column: 99, row: 0, to: "x")
        }
        let buffer = canvasDrawn(canvas, columns: 3, rows: 1)
        #expect(buffer.lines[0].stripped == " ┼ ")
        let cell = paintedCells(buffer.lines[0])[1]
        #expect(cell.ink == .rgb(255, 0, 0) && cell.state.backgroundColour == .rgb(0, 0, 255))
    }

    // MARK: Whatever it is asked

    @Test("Far-off and non-finite coordinates draw nothing, and do not trap")
    func extremes() {
        let huge = CGFloat.greatestFiniteMagnitude
        let drawn = canvasSurface { context, size in
            context.fill(Path(CGRect(x: huge, y: huge, width: 1, height: 1)), with: .color(red))
            context.stroke(Path { $0.move(to: .zero); $0.addLine(to: CGPoint(x: huge, y: CGFloat.nan)) }, with: .color(red))
            context.drawLine(from: CGPoint(x: CGFloat.nan, y: 0), to: CGPoint(x: huge, y: huge), with: .color(red))
            context.draw(Text(verbatim: "a"), at: CGPoint(x: huge, y: CGFloat.nan))
            context.drawPixels([red], width: 1, height: 1, in: CGRect(x: CGFloat.nan, y: 0, width: 1, height: 1))
            context.scaleBy(x: 0, y: 0)
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(Gradient(colors: [red, blue]), startPoint: .zero, endPoint: .zero))
        }
        let allEmpty = drawn.pixelCells(monochrome: false).cells.allSatisfy(\.isEmpty)
        #expect(allEmpty, "expected empty canvas for degenerate coordinates")
    }

    @Test("A canvas with no room draws nothing")
    func noRoom() {
        var runs = 0
        let buffer = canvasDrawn(Canvas { _, _ in runs += 1 }, columns: 0, rows: 3)
        #expect(runs == 0)
        #expect(buffer.lines.isEmpty)
    }

    @Test("drawPixels guards against width * height integer overflow")
    func drawPixelsOverflowDimensions() {
        let drawn = canvasSurface { context, size in
            context.drawPixels([], width: Int.max, height: 2, in: CGRect(origin: .zero, size: size))
        }
        let allEmpty = drawn.pixelCells(monochrome: false).cells.allSatisfy(\.isEmpty)
        #expect(allEmpty)
    }
}
