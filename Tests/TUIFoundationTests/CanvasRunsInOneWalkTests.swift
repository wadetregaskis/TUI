//  🖥️ TUI — A Terminal UI framework for Swift
//  CanvasRunsInOneWalkTests.swift
//
//  `FrameBuffer.composite(rowOverlays:)` lays a canvas's glyph runs a row at a
//  time, each row's line read once, where `Surface.glyphs(over:)` composited
//  them one in-place composite a run (CANVAS-PERF). These pin that it draws
//  exactly what one composite after another drew — lines, claims in their
//  order, geometry and hints — over canvases of every grain, faded and blended
//  fills, translucent and overlapping text and wide glyphs, and over bases of
//  the shapes a composite treats apart: reversed cells, a stated terminal
//  field, claims across rows, and those it must lay one at a time.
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
private let green = Color.rgb(0, 160, 0)
private let yellow = Color.rgb(250, 220, 10)

/// `overlays` laid one in-place composite each: what `composite(rowOverlays:)`
/// must draw.
private func compositedOneByOne(_ overlays: [FrameBuffer.RowOverlay], over base: FrameBuffer) -> FrameBuffer {
    var result = base
    for overlay in overlays {
        var buffer = FrameBuffer(lines: [overlay.line], width: overlay.width, lineWidths: [overlay.width])
        buffer.opacityRegions = overlay.opacityRegions
        result.composite(with: buffer, at: (x: overlay.column, y: overlay.row))
    }
    return result
}

/// Everything the two ways can differ in.
private func expectSame(_ laid: FrameBuffer, _ oracle: FrameBuffer, _ label: String) {
    #expect(laid.lines == oracle.lines, "\(label): lines")
    #expect(laid.opacityRegions == oracle.opacityRegions, "\(label): claims")
    #expect(laid == oracle, "\(label): buffer")
    #expect(laid.width == oracle.width, "\(label): width")
    #expect(laid.linesAreUniformWidth == oracle.linesAreUniformWidth, "\(label): uniform width")
    #expect(laid.lineWidths == oracle.lineWidths, "\(label): line widths")
    #expect(laid.animatedCells == oracle.animatedCells, "\(label): runs")
    #expect(laid.overlaysAreFreeOfOverflow == oracle.overlaysAreFreeOfOverflow, "\(label): overflow hint")
}

@MainActor
@Suite("Canvas: glyph runs laid a row at a time")
struct CanvasRunsInOneWalkTests {
    /// `surface`'s runs, as `Surface.glyphs(over:)` gathers them.
    private func runs(of surface: GraphicsContext.Surface) -> [FrameBuffer.RowOverlay] {
        var runs: [FrameBuffer.RowOverlay] = []
        for (row, cells) in surface.rows.sorted(by: { $0.key < $1.key }) {
            var column = cells.keys.min() ?? 0
            let last = cells.keys.max() ?? -1
            while column <= last {
                guard cells[column] != nil else {
                    column += 1
                    continue
                }
                var end = column
                while let cell = cells[end] { end += cell.width }
                let run = surface.buffer(covering: (minX: column, minY: row, maxX: end, maxY: row + 1))
                runs.append(
                    FrameBuffer.RowOverlay(
                        row: row, column: column, line: run.lines[0], width: end - column,
                        opacityRegions: run.opacityRegions))
                column = end
            }
        }
        return runs
    }

    /// Tiles of four colours under the context's state, and labels on every
    /// row: one at the left edge, one over two tiles, one written over
    /// another, wide glyphs and an emoji, one cut at the right edge, a
    /// translucent one, and a fill drawn over part of a label.
    private func drawScene(_ context: inout GraphicsContext, opacity: Double, blendMode: GraphicsContext.BlendMode) {
        let colours = [red, blue, green, yellow]
        var tiles = context
        tiles.opacity = opacity
        tiles.blendMode = blendMode
        for index in 0..<24 {
            let rect = CGRect(x: CGFloat(index % 6) * 4, y: CGFloat(index / 6) * 2, width: 4, height: 2)
            tiles.fill(Path(rect.insetBy(dx: 0.25, dy: 0.25)), with: .color(colours[index % 4].opacity(0.4 + 0.15 * Double(index % 4))))
        }
        context.draw(Text(verbatim: "edge"), at: .zero, anchor: .topLeading)
        context.draw(Text(verbatim: "across"), at: CGPoint(x: 6, y: 0), anchor: .topLeading)
        context.draw(Text(verbatim: "WIN"), at: CGPoint(x: 8, y: 0), anchor: .topLeading)
        context.draw(Text(verbatim: "日本x"), at: CGPoint(x: 3, y: 2), anchor: .topLeading)
        context.draw(Text(verbatim: "🙂"), at: CGPoint(x: 11, y: 2), anchor: .topLeading)
        context.draw(Text(verbatim: "past the edge"), at: CGPoint(x: 18, y: 4), anchor: .topLeading)
        context.draw(Text(verbatim: "faint").foregroundStyle(.white.opacity(0.4)), at: CGPoint(x: 1, y: 6), anchor: .topLeading)
        var faded = context
        faded.opacity = 0.6
        faded.draw(Text(verbatim: "faded"), at: CGPoint(x: 13, y: 6), anchor: .topLeading)
        context.draw(Text(verbatim: "a b  c"), at: CGPoint(x: 8, y: 4), anchor: .topLeading)
        context.fill(Path(CGRect(x: 7, y: 0, width: 1, height: 2)), with: .color(blue))
    }

    @Test(
        "Runs over a canvas draw what one composite a run drew, at every grain",
        arguments: [CanvasGrain.cells, .halfBlocks, .quadrants, .sextants, .octants, .braille])
    func everyGrain(grain: CanvasGrain) {
        let surface = canvasSurface(columns: 24, rows: 4, grain: grain) { context, _ in
            drawScene(&context, opacity: 1, blendMode: .normal)
        }
        let base = surface.pixelCells(monochrome: false).buffer()
        let runs = runs(of: surface)
        #expect(runs.count >= 8)
        #expect(base.laysInOneWalk(runs), "the runs are laid a row at a time, not one composite each")
        expectSame(surface.glyphs(over: base), compositedOneByOne(runs, over: base), "\(grain)")
    }

    @Test(
        "Runs over faded and blended fills draw what one composite a run drew",
        arguments: [0.25, 0.5, 0.8, 1], [GraphicsContext.BlendMode.normal, .multiply, .screen, .plusLighter, .copy, .xor])
    func fadedAndBlended(opacity: Double, blendMode: GraphicsContext.BlendMode) {
        let surface = canvasSurface(columns: 24, rows: 4, grain: .octants) { context, _ in
            drawScene(&context, opacity: opacity, blendMode: blendMode)
        }
        let base = surface.pixelCells(monochrome: false).buffer()
        #expect(!base.opacityRegions.isEmpty, "translucent cells claim their alpha")
        #expect(base.laysInOneWalk(runs(of: surface)))
        expectSame(surface.glyphs(over: base), compositedOneByOne(runs(of: surface), over: base), "\(opacity) \(blendMode)")
    }

    @Test("Runs over an opaque canvas, and over a monochrome one, draw what one composite a run drew")
    func opaqueAndMonochrome() {
        let backdrop = CanvasRGBA(red: 20, green: 20, blue: 30, alpha: 255)
        let surface = canvasSurface(columns: 24, rows: 4, grain: .quadrants, opaque: backdrop) { context, _ in
            drawScene(&context, opacity: 0.5, blendMode: .normal)
        }
        for monochrome in [false, true] {
            let base = surface.pixelCells(monochrome: monochrome).buffer()
            expectSame(surface.glyphs(over: base), compositedOneByOne(runs(of: surface), over: base), "\(monochrome)")
        }
    }

    // MARK: Bases a composite treats apart

    /// A base row of `cells` styled pieces, one width.
    private func base(_ lines: [String], width: Int) -> FrameBuffer {
        FrameBuffer(lines: lines, width: width, uniformWidth: true, lineWidths: Array(repeating: width, count: lines.count))
    }

    private func overlay(_ row: Int, _ column: Int, _ text: String, claims: [OpacityRegion] = []) -> FrameBuffer.RowOverlay {
        FrameBuffer.RowOverlay(row: row, column: column, line: text, width: text.strippedLength, opacityRegions: claims)
    }

    @Test("Over reversed cells, a stated terminal field and changing fields, the runs draw what one composite a run drew")
    func fieldsOfEveryKind() {
        let lines = [
            "\u{1B}[7mreversed\u{1B}[0m\u{1B}[49m terminal\u{1B}[0m\u{1B}[48;5;22m  green  \u{1B}[0m",
            "\u{1B}[38;2;1;2;3;48;2;200;0;0mab\u{1B}[48;2;0;0;200mcd\u{1B}[48;2;0;200;0mef\u{1B}[0m\u{1B}[4m underlined  \u{1B}[0m",
            "plain row with nothing styled at all",
        ]
        let width = lines[2].strippedLength
        let buffer = base(lines.map { $0.padToVisibleWidth(width) }, width: width)
        let overlays = [
            overlay(0, 0, "\u{1B}[1mA\u{1B}[0m"), overlay(0, 3, "xyz"), overlay(0, 9, "\u{1B}[31mON49\u{1B}[0m"),
            overlay(0, 19, "\u{1B}[48;2;9;9;9mown\u{1B}[0m"), overlay(1, 1, "SPAN"), overlay(1, 6, "u"),
            overlay(1, 8, "next"), overlay(2, 30, "end!!"),
        ]
        #expect(buffer.laysInOneWalk(overlays))
        expectSame(buffer.composite(laying: overlays), compositedOneByOne(overlays, over: buffer), "fields")
    }

    @Test("Wide glyphs straddling an overlay's edges are dropped as one composite a run drops them")
    func straddlingWideGlyphs() {
        let line = "\u{1B}[48;2;50;50;50m日本語テキスト\u{1B}[0m🙂🙂abc"
        let width = line.strippedLength
        let buffer = base([line], width: width)
        let overlays = [overlay(0, 1, "x"), overlay(0, 4, "yy"), overlay(0, 9, "z"), overlay(0, 15, "Q"), overlay(0, width - 1, "!")]
        #expect(buffer.laysInOneWalk(overlays))
        expectSame(buffer.composite(laying: overlays), compositedOneByOne(overlays, over: buffer), "wide")
    }

    @Test("Claims across rows are punched by the runs on each row in order, and the runs' own claims follow")
    func claimsAcrossRows() {
        let width = 20
        let buffer: FrameBuffer = {
            var buffer = base(Array(repeating: String(repeating: "#", count: width), count: 4), width: width)
            buffer.opacityRegions = [
                OpacityRegion(offsetX: 0, offsetY: 0, width: 20, height: 4, opacity: 0.5),
                OpacityRegion(offsetX: 2, offsetY: 1, width: 10, height: 2, opacity: 1, inkOpacity: 0.3, fieldOpacity: 0),
                OpacityRegion(offsetX: 15, offsetY: 3, width: 3, height: 1, opacity: 0.7),
            ]
            return buffer
        }()
        let own = OpacityRegion(offsetX: 1, offsetY: 0, width: 1, height: 1, opacity: 0.4)
        let overlays = [
            overlay(0, 4, "ab"), overlay(1, 3, "cdef", claims: [own]), overlay(1, 10, "g"), overlay(2, 0, "hi"),
            overlay(3, 16, "jk", claims: [own]),
        ]
        #expect(buffer.laysInOneWalk(overlays))
        let laid = buffer.composite(laying: overlays)
        expectSame(laid, compositedOneByOne(overlays, over: buffer), "claims")
        #expect(laid.opacityRegions.count > buffer.opacityRegions.count, "the runs cut the claims into pieces")
    }

    @Test("Overlays out of order, overlapping, off the buffer, or over a link are laid one composite at a time")
    func layOneAtATime() {
        let width = 12
        let plain = base(Array(repeating: String(repeating: ".", count: width), count: 2), width: width)
        let cases: [(String, FrameBuffer, [FrameBuffer.RowOverlay])] = [
            ("out of order", plain, [overlay(0, 6, "b"), overlay(0, 1, "a")]),
            ("rows out of order", plain, [overlay(1, 1, "b"), overlay(0, 1, "a")]),
            ("overlapping", plain, [overlay(0, 1, "abc"), overlay(0, 2, "X")]),
            (
                "adjacent, after a style the first one's tail restates",
                base(["\u{1B}[4munderlined\u{1B}[0m  "], width: width), [overlay(0, 2, "u"), overlay(0, 3, "next")]
            ),
            ("past the right edge", plain, [overlay(0, 10, "wide"), overlay(1, 0, "a")]),
            ("left of the buffer", plain, [overlay(0, -1, "ab")]),
            ("below the buffer", plain, [overlay(2, 0, "ab")]),
            ("claim past its run", plain, [overlay(0, 1, "ab", claims: [OpacityRegion(offsetX: 1, offsetY: 0, width: 3, height: 1, opacity: 0.5)])]),
            (
                "over a link",
                base(["\u{1B}]8;;https://example.com\u{1B}\\linked text\u{1B}]8;;\u{1B}\\.", String(repeating: ".", count: width)], width: width),
                [overlay(0, 2, "a"), overlay(0, 6, "b")]
            ),
            ("a link in a run", plain, [overlay(0, 2, "\u{1B}]8;;https://example.com\u{1B}\\ln\u{1B}]8;;\u{1B}\\"), overlay(0, 6, "b")]),
        ]
        for (label, buffer, overlays) in cases {
            #expect(!buffer.laysInOneWalk(overlays), "\(label): laid one at a time")
            expectSame(buffer.composite(laying: overlays), compositedOneByOne(overlays, over: buffer), label)
        }
    }
}

extension FrameBuffer {
    /// This buffer with `overlays` laid by ``composite(rowOverlays:)``.
    fileprivate func composite(laying overlays: [RowOverlay]) -> FrameBuffer {
        var laid = self
        laid.composite(rowOverlays: overlays)
        return laid
    }
}
