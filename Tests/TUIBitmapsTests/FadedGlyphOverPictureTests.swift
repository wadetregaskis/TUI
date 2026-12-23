//  🖥️ TUI — A Terminal UI framework for Swift
//  FadedGlyphOverPictureTests.swift
//
//  A glyph over a picture the terminal draws is as present as its layer: a
//  caption faded out leaves the picture, and one part faded draws its ink
//  part-way to the picture's colour there (`Terminal graphics protocols.md`
//  §14.2).
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIBitmaps
@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUIView

@MainActor
@Suite("A faded glyph over a terminal picture")
struct FadedGlyphOverPictureTests {
    private func signature(_ label: String) -> TerminalImageSignature {
        TerminalImageSignature(
            source: .file(label), rawWidth: 8, rawHeight: 8, pixelWidth: 8, pixelHeight: 8,
            colorMode: .trueColor, toneCurve: nil, edgeContrast: 0, dithering: .none,
            monoInk: RGBA(r: 255, g: 255, b: 255), monoPaper: RGBA(r: 0, g: 0, b: 0),
            terminalColors: .unknown)
    }

    /// A store holding one 4 × 2 picture, a mid grey, its pending escapes taken.
    private func storeWithPicture() -> (TerminalImageStore, [String]) {
        let store = TerminalImageStore()
        let rows = store.placeholderRows(
            token: "a", signature: signature("one"), columns: 4, rows: 2,
            pixels: { ((0..<(8 * 8)).flatMap { _ -> [UInt8] in [0x80, 0x80, 0x80, 0xFF] }, .rgba, 8, 8) })
        _ = store.takePending()
        return (store, rows ?? [])
    }

    /// The cells of `line`, read back, the marks that lay a picture under text
    /// taken out first.
    private func cells(_ line: String) -> [FrameBuffer.RowCell?] {
        let plain = PictureUnderTextMarker.extracting(line).line
        return FrameBuffer.cells(in: plain, through: plain.strippedLength, defaultForeground: .white, surface: .black)
    }

    /// The image cells of `line`, read back.
    private func pictureCells(_ line: String) -> [KittyGraphics.PlaceholderCell?] {
        cells(line).map { cell in
            guard let cell, let ink = cell.foreground?.rgbComponents else { return nil }
            return KittyGraphics.placeholderCell(cell.character, foreground: ink)
        }
    }

    /// The picture's first row with `caption`, two cells wide, composited over
    /// its second and third cells, as a `ZStack` composites a layer.
    private func row<Caption: View>(
        _ caption: Caption, over rows: [String], in store: TerminalImageStore, underText: Bool
    ) -> String {
        let context = makeRenderContext(width: 2, height: 1)
        return ColorDepth.withCurrent(.truecolor) {
            KittyGraphics.withPictureUnderTextSupport(underText) {
                let pane = renderToBuffer(caption, context: context)
                return FrameBuffer(lines: rows).compositedCarryingClaimsOverNothing(
                    with: pane, at: (x: 1, y: 0),
                    in: CompositeEnvironment(palette: context.environment.palette, linearLight: false, images: store)
                ).lines[0]
            }
        }
    }

    /// The colour the picture shows at its cell `column` of the first row, on
    /// average: what a glyph there stands on.
    private func average(
        of rows: [String], column: Int, in store: TerminalImageStore
    ) throws -> (red: UInt8, green: UInt8, blue: UInt8) {
        let picture = try #require(pictureCells(rows[0])[column])
        let unchanged = ImageTransform(blurs: false, toward: (0, 0, 0), fraction: 0)
        _ = store.derived(picture, by: unchanged)
        let average = try #require(store.average(of: picture, by: unchanged))
        return (average.red, average.green, average.blue)
    }

    /// `Text("Caption").opacity(isHovered ? 1 : 0)` over a photograph: the
    /// caption was always there, at full strength, on a flat block of the
    /// picture's average colour.
    @Test("A caption faded to nothing over a picture leaves the picture", arguments: [true, false])
    func fadedOutCaptionLeavesPicture(underText: Bool) throws {
        let (store, rows) = storeWithPicture()
        let original = pictureCells(rows[0])
        let line = row(Text("ab").opacity(0), over: rows, in: store, underText: underText)
        #expect(!line.stripped.contains("a") && !line.stripped.contains("b"), "no glyph is drawn: \(line.stripped)")
        #expect(pictureCells(line) == original, "every cell is the picture's own")
        #expect(PictureUnderTextMarker.extracting(line).runs.isEmpty, "and none is marked for a copy")
        #expect(store.takePending().isEmpty, "nothing is sent for it")
    }

    /// A glyph on a block of the picture's average colour hides the picture
    /// there, so it is in the contest between two layers' glyphs: under one
    /// half its layer yields, and the photograph shows.
    @Test("A faint caption yields to the picture where its glyph would hide it")
    func faintCaptionYields() throws {
        let (store, rows) = storeWithPicture()
        let line = row(Text("ab").opacity(0.25), over: rows, in: store, underText: false)
        #expect(!line.stripped.contains("a") && !line.stripped.contains("b"), "no glyph is drawn: \(line.stripped)")
        #expect(pictureCells(line) == pictureCells(rows[0]), "every cell is the picture's own")
    }

    /// Where the glyph draws, its ink is mixed toward what the picture shows
    /// there by the layer's alpha. Laid over the picture it hides nothing, so
    /// it draws at any alpha above none; on a block, from one half.
    @Test("A part-faded caption's ink lies between its colour and the picture's", arguments: [(true, 0.25), (false, 0.75)])
    func partFadedCaptionMixesInk(underText: Bool, opacity: Double) throws {
        let (store, rows) = storeWithPicture()
        let ground = try average(of: rows, column: 1, in: store)
        try #require(ground.red < 200, "the picture is darker than the caption")
        let caption = Text("ab").foregroundStyle(Color.rgb(255, 255, 255)).opacity(opacity)
        let line = row(caption, over: rows, in: store, underText: underText)
        let glyph = try #require(cells(line)[1])
        #expect(glyph.character == "a", "the glyph is drawn")
        let ink = try #require(glyph.foreground?.rgbComponents)
        #expect(ink.red > ground.red && ink.red < 255, "ink \(ink) between white and the picture's \(ground)")
        let mixed = opacity * 255 + (1 - opacity) * Double(ground.red)
        #expect(abs(Double(ink.red) - mixed) <= 3, "ink \(ink) at \(opacity) of the way from \(ground) to white")
        #expect(PictureUnderTextMarker.extracting(line).runs.isEmpty != underText, "laid under the text only where it can be")
        if !underText {
            let field = try #require(glyph.background?.rgbComponents)
            #expect(field == ground, "on the picture's average colour there")
        }
    }

    /// A translucent colour is the ink's own alpha, at a layer at full
    /// strength: the glyph draws, fainter.
    @Test("A translucent ink over a picture is mixed toward the picture's colour", arguments: [true, false])
    func translucentInkMixes(underText: Bool) throws {
        let (store, rows) = storeWithPicture()
        let ground = try average(of: rows, column: 1, in: store)
        try #require(ground.red < 200, "the picture is darker than the caption")
        let caption = Text("ab").foregroundStyle(Color.rgb(255, 255, 255).opacity(0.4))
        let line = row(caption, over: rows, in: store, underText: underText)
        let glyph = try #require(cells(line)[1])
        #expect(glyph.character == "a", "the glyph is drawn")
        let ink = try #require(glyph.foreground?.rgbComponents)
        #expect(ink.red > ground.red && ink.red < 255, "ink \(ink) between white and the picture's \(ground)")
    }
}
