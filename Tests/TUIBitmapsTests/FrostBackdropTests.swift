//  🖥️ TUI — A Terminal UI framework for Swift
//  FrostBackdropTests.swift
//
//  A material over pictures the terminal draws frosts one picture of
//  everything behind it — the pictures and the cells between them — blurred
//  as one, so the frost runs across a picture's edge instead of stopping at
//  it in a hard rectangle (`Terminal graphics protocols.md` §14.6).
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

@MainActor
@Suite("Frost backdrops")
struct FrostBackdropTests {
    private func signature(_ label: String) -> TerminalImageSignature {
        TerminalImageSignature(
            source: .file(label), rawWidth: 8, rawHeight: 8, pixelWidth: 8, pixelHeight: 8,
            colorMode: .trueColor, toneCurve: nil, edgeContrast: 0, dithering: .none,
            monoInk: RGBA(r: 255, g: 255, b: 255), monoPaper: RGBA(r: 0, g: 0, b: 0),
            terminalColors: .unknown)
    }

    /// A page of two 3 × 2 pictures with a one-cell gutter between them.
    private func page(_ store: TerminalImageStore) -> FrameBuffer {
        func picture(_ label: String, _ byte: UInt8) -> [String] {
            store.placeholderRows(
                token: label, signature: signature(label), columns: 3, rows: 2,
                pixels: { ([UInt8](repeating: byte, count: 8 * 8 * 4), .rgba, 8, 8) }) ?? []
        }
        let left = picture("left", 0x20)
        let right = picture("right", 0xE0)
        _ = store.takePending()
        return FrameBuffer(lines: zip(left, right).map { $0 + " " + $1 })
    }

    @Test("Both columns of a two-cell character beside a picture are the character's")
    func wideGlyphBesideAPicture() throws {
        func pixels(beside text: String) throws -> [[UInt8]] {
            let store = TerminalImageStore()
            let picture = try #require(
                store.placeholderRows(
                    token: "a", signature: signature("a"), columns: 3, rows: 1,
                    pixels: { ([UInt8](repeating: 0x40, count: 8 * 8 * 4), .rgba, 8, 8) }))
            let (ink, surface) = (Color.rgb(255, 255, 255), Color.rgb(0, 0, 0))
            let cells = FrameBuffer.cells(
                in: picture[0] + "\u{1B}[48;2;255;255;255m" + text + "\u{1B}[0m", through: 5, defaultForeground: ink,
                surface: surface)
            let area = (columns: 0..<5, rows: 0..<1)
            let rows = FrameBuffer.frostBackdrop(
                parsed: [0: cells], boxes: [area], covered: area, read: area, reach: (1, 1), surface: surface,
                defaultForeground: ink, images: store)
            return try [3, 4].map { column in
                let cell = try #require(rows[0]?[column])
                let ink = try #require(cell.foreground?.rgbComponents)
                let picture = try #require(KittyGraphics.placeholderCell(cell.character, foreground: ink))
                return try #require(store.cellPixels(of: picture, across: 2, down: 2))
            }
        }
        #expect(try pixels(beside: "漢") == pixels(beside: "  "))
    }

    /// A page as ``page(_:)``'s, of two pictures of its own: no other `number`'s
    /// pixels, so what a glass makes of it is no other page's either.
    private func page(_ store: TerminalImageStore, number: Int) -> FrameBuffer {
        func picture(_ label: String, _ byte: UInt8) -> [String] {
            store.placeholderRows(
                token: label, signature: signature(label), columns: 3, rows: 2,
                pixels: { ([UInt8](repeating: byte, count: 8 * 8 * 4), .rgba, 8, 8) }) ?? []
        }
        let left = picture("left \(number)", UInt8(0x10 + 8 * number))
        let right = picture("right \(number)", UInt8(0xF0 - 8 * number))
        _ = store.takePending()
        return FrameBuffer(lines: zip(left, right).map { $0 + " " + $1 })
    }

    /// Whether `escapes` name image `id` — exactly, not as the start of a longer id.
    private func names(_ escapes: String, _ id: KittyGraphics.ImageID) -> Bool {
        [",", ";", "\u{1B}"].contains { escapes.contains("i=\(id)\($0)") }
    }

    /// The one image the cells of page `number` draw under a glass over all of it.
    private func imageUnderGlass(over number: Int, in store: TerminalImageStore) throws -> KittyGraphics.ImageID {
        let lines = frosted(page(store, number: number), store: store).lines
        let ids = Set(lines.flatMap(pictureCells).compactMap { $0?.id })
        return try #require(ids.count == 1 ? ids.first : nil, "glass \(number) draws one picture of what is behind it: \(ids)")
    }

    /// The image cells of `line`, read back.
    private func pictureCells(_ line: String) -> [KittyGraphics.PlaceholderCell?] {
        FrameBuffer.cells(in: line, through: line.strippedLength, defaultForeground: .white, surface: .black).map { cell in
            guard let cell, let ink = cell.foreground?.rgbComponents else { return nil }
            return KittyGraphics.placeholderCell(cell.character, foreground: ink)
        }
    }

    private func frosted(
        _ base: FrameBuffer, store: TerminalImageStore?, resolution: MaterialFrostResolution = .automatic
    ) -> FrameBuffer {
        let context = makeRenderContext(width: 7, height: 2)
        let glass = renderToBuffer(
            Color.clear.frame(width: 7, height: 2).background(.thinMaterial).materialFrostResolution(resolution),
            context: context)
        // As a floating layer is spent over the finished page, at the root.
        return base.compositedResolvingOpacity(
            with: glass, at: (x: 0, y: 0), palette: context.environment.palette, images: store)
    }

    @Test("Glass over two pictures and the gutter between draws one image across all three")
    func oneImageAcross() throws {
        let store = TerminalImageStore()
        let line = frosted(page(store), store: store).lines[0]
        let cells = pictureCells(line)
        let drawn = try cells.map { try #require($0, "every cell under the glass draws a picture") }
        #expect(Set(drawn.map(\.id)).count == 1, "one image, the gutter included")
        #expect(drawn.map(\.column) == Array(0..<7), "each cell its own column of it")
        #expect(store.takePending().contains("a=t"), "its tinted copy reaches the terminal")
    }

    /// With only a glyph's cell laid, a seam showed around each word where a
    /// placeholder cell met a laid one.
    @Test("Where the terminal lays pictures under text, the whole glass is laid, as one block")
    func wholeGlassLaid() throws {
        let store = TerminalImageStore()
        let base = page(store)
        let rows = KittyGraphics.withPictureUnderTextSupport(true) {
            let context = makeRenderContext(width: 7, height: 2)
            let glass = renderToBuffer(
                Text(verbatim: "ab").frame(width: 7, height: 2).background(.thinMaterial), context: context)
            return base.compositedResolvingOpacity(
                with: glass, at: (x: 0, y: 0), palette: context.environment.palette, images: store
            ).lines.map { PictureUnderTextMarker.extracting($0) }
        }
        for row in rows {
            #expect(pictureCells(row.line).allSatisfy { $0 == nil }, "no cell draws the backdrop itself")
            #expect(row.runs.map(\.column) == [0] && row.runs.map(\.columns) == [7], "every cell marked, glyph or none")
        }
        let blocks = PicturePlacementLayer.blocks(of: rows.map(\.runs))
        let block = try #require(blocks.values.first)
        #expect(blocks.count == 1 && block.row == 0 && block.rows == 2, "one placement for the glass")
    }

    /// The context's cell is the default 8 × 16 pixels a terminal that reports
    /// none is taken to have.
    @Test("A finer resolution sends the glass's picture at that many pixels a cell", arguments: [
        (MaterialFrostResolution.automatic, "s=14,v=8,"), (.downsampled(by: 2), "s=28,v=16,"), (.native, "s=56,v=32,"),
    ])
    func resolution(resolution: MaterialFrostResolution, size: String) throws {
        let store = TerminalImageStore()
        let line = frosted(page(store), store: store, resolution: resolution).lines[0]
        #expect(pictureCells(line).allSatisfy { $0 != nil }, "the glass still draws one picture")
        let sent = store.takePending()
        #expect(sent.contains(size), "7 x 2 cells at the resolution's pixels: \(sent.prefix(200))")
    }

    /// A photo grid with a caption on a material over each tile: a backdrop for
    /// each caption. The store kept six, and making the seventh let the first go
    /// in the frame whose cells had just been pointed at its copy, so the first
    /// caption's glass was blank, and the next frame made every one of them again.
    @Test("More panes of glass than the store keeps backdrops all keep theirs for the frame that drew them")
    func moreGlassThanBackdropsKept() throws {
        let store = TerminalImageStore()
        let panes = TerminalImageStore.backdropLimit + 1
        let drawn = try (0..<panes).map { try imageUnderGlass(over: $0, in: store) }
        #expect(Set(drawn).count == panes, "each pane its own picture of what is behind it")
        #expect(store.takePending().contains("a=t"), "which reach the terminal")
        let deletes = store.takeDeletes()
        for (pane, id) in drawn.enumerated() {
            #expect(!names(deletes, id), "pane \(pane)'s picture, image \(id), was deleted after the cells that draw it")
        }
        // The next frame, the same grid: each pane is given the picture it has.
        let again = try (0..<panes).map { try imageUnderGlass(over: $0, in: store) }
        #expect(again == drawn, "the same pictures")
        #expect(!store.takePending().contains("a=t"), "none sent again")
        #expect(store.takeDeletes().isEmpty)
    }

    /// The limit still holds from one frame to another: a backdrop no frame has
    /// asked for since the one before last makes way for a new one.
    @Test("A backdrop two frames have not asked for goes when another is made past the limit")
    func staleBackdropGoes() throws {
        let store = TerminalImageStore()
        let first = try imageUnderGlass(over: 0, in: store)
        for number in 1..<TerminalImageStore.backdropLimit { _ = try imageUnderGlass(over: number, in: store) }
        _ = store.takePending()
        #expect(store.takeDeletes().isEmpty, "the frame that drew them ends")
        #expect(store.takeDeletes().isEmpty, "and one that drew none of them")
        _ = try imageUnderGlass(over: TerminalImageStore.backdropLimit, in: store)
        #expect(names(store.takeDeletes(), first), "the oldest pane's picture is deleted, after the frame's cells")
    }

    @Test("With no picture behind, the frost is the averages, as before")
    func noPicturesNoBackdrop() {
        let store = TerminalImageStore()
        let plain = FrameBuffer(lines: ["abc def", "ghi jkl"])
        let line = frosted(plain, store: store).lines[0]
        #expect(pictureCells(line).allSatisfy { $0 == nil })
        #expect(store.takePending().isEmpty)
    }

    /// A picture's cell spells the image's id as its ink; read as a colour it
    /// darkened every box beside a photograph.
    @Test("A picture's cell lends no colour to a frost's average")
    func placeholdersLendNoColour() {
        let picture = KittyGraphics.PlaceholderCell(id: 7, row: 0, column: 0)
        let cell = FrameBuffer.RowCell(
            character: picture.character, style: SGRState(), foreground: .rgb(0, 0, 7), background: nil)
        #expect(FrameBuffer.effectiveRGB(of: cell, surface: .rgb(200, 200, 200), defaultForeground: .white) == nil)
    }
}
