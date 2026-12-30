//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalImageStoreTileTests.swift
//
//  A picture taller than a tile goes to the terminal as tiles as wide as it is,
//  each named by its pixels: a change sends only the tiles it touched, a tile
//  the same as another is sent once, and giving the picture back gives back
//  every tile.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation

/// A picture of `columns` × `rows` cells at 2 × 2 pixels a cell, every pixel
/// grey but those `marked` says, which are white.
private struct Picture: ImageStoreSignature {
    let columns: Int
    let rows: Int
    var marked: Set<Int> = []
    var storeBucket: Int { columns }

    var width: Int { columns * 2 }
    var height: Int { rows * 2 }

    /// RGBA, the pixel at `index` (counted across, then down) white when marked.
    var bytes: [UInt8] {
        var bytes = [UInt8](repeating: 0x80, count: width * height * 4)
        for index in marked { for channel in 0..<4 { bytes[index * 4 + channel] = 0xFF } }
        return bytes
    }
}

/// How many times `escape` occurs in `text`.
private func count(_ escape: String, in text: String) -> Int {
    text.components(separatedBy: escape).count - 1
}

@MainActor
@Suite("Terminal image store tiles")
struct TerminalImageStoreTileTests {
    /// Draws `picture` for `token`, returning its rows.
    @discardableResult
    private func draw(_ picture: Picture, in store: TerminalImageStore, token: String = "a", tiles: Bool = true)
        -> [String]?
    {
        store.placeholderRows(
            token: token, signature: picture, columns: picture.columns, rows: picture.rows, tiles: tiles,
            pixels: { (picture.bytes, .rgba, picture.width, picture.height) })
    }

    @Test("A picture bigger than a tile is sent as tiles, and its rows are whole")
    func sentAsTiles() {
        let store = TerminalImageStore()
        // 16 × 12 cells: three tiles, one below another. Every tile is grey, and
        // one is marked, so two are one picture.
        let rows = draw(Picture(columns: 16, rows: 12, marked: [0]), in: store)
        #expect(rows?.count == 12)
        #expect(rows?.allSatisfy { $0.strippedLength == 16 } == true)
        let pending = store.takePending()
        #expect(count("a=t,", in: pending) == 2, "the marked tile, and one for the two the same")
        #expect(store.imageCount == 2)
    }

    @Test("Every row of a picture names one image, its cells in order, however wide it is")
    func eachRowIsOneRun() throws {
        let store = TerminalImageStore()
        // Marked all over, so no two tiles are the same; then changed here and there, frame after frame.
        let marks = Set(stride(from: 0, to: 120 * 48, by: 7))
        draw(Picture(columns: 60, rows: 24, marked: marks), in: store)
        var rows: [String]?
        for step in 1...3 {
            rows = draw(Picture(columns: 60, rows: 24, marked: marks.union([step * 500, step * 1300])), in: store)
        }
        // Ghostty charges for each run of cells, every frame it draws: a run is consecutive cells of one row, of one
        // image. So a row is that image's own row, whole.
        for (index, row) in try #require(rows).enumerated() {
            let ink = try #require(row.firstMatch(of: /38;2;(\d+);(\d+);(\d+)m/)).output
            let bytes = try [ink.1, ink.2, ink.3].map { try #require(KittyGraphics.ImageID($0)) }
            let image = KittyGraphics.placeholderRows(
                id: bytes[0] << 16 | bytes[1] << 8 | bytes[2], columns: 60, rows: TerminalImageStore.tileRows)
            #expect(row == image[index % TerminalImageStore.tileRows], "row \(index)")
        }
    }

    @Test("A change sends only the tile it touched, and deletes the one it replaced")
    func changeSendsOneTile() {
        let store = TerminalImageStore()
        draw(Picture(columns: 16, rows: 12, marked: [0]), in: store)
        _ = store.takePending()
        // The second pixel of the last tile: not where the first tile's mark is, or the two would be one picture.
        let lastTile = 16 * 32 + 1
        draw(Picture(columns: 16, rows: 12, marked: [0, lastTile]), in: store)
        let pending = store.takePending()
        #expect(count("a=t,", in: pending) == 1)
        #expect(store.takeDeletes().isEmpty, "the grey tile is still drawn by the other")
        #expect(store.imageCount == 3)
        // Another place in the last tile: the image it had is no one's now.
        draw(Picture(columns: 16, rows: 12, marked: [0, lastTile + 1]), in: store)
        #expect(count("a=t,", in: store.takePending()) == 1)
        #expect(count("a=d", in: store.takeDeletes()) == 1)
        #expect(store.imageCount == 3)
    }

    @Test("Drawing the same picture again sends nothing, nor slices it")
    func unchangedIsFree() {
        let store = TerminalImageStore()
        let picture = Picture(columns: 16, rows: 8)
        let first = draw(picture, in: store)
        _ = store.takePending()
        let second = draw(picture, in: store)
        #expect(second == first)
        #expect(store.takePending().isEmpty)
    }

    @Test("Two views of the same picture share its tiles")
    func sharedAcrossTokens() {
        let store = TerminalImageStore()
        draw(Picture(columns: 16, rows: 8, marked: [0]), in: store, token: "a")
        _ = store.takePending()
        draw(Picture(columns: 16, rows: 8, marked: [0]), in: store, token: "b")
        #expect(count("a=t,", in: store.takePending()) == 0)
        #expect(store.imageCount == 2)
    }

    @Test("Giving the picture back gives back every tile")
    func releaseDeletesTiles() {
        let store = TerminalImageStore()
        draw(Picture(columns: 16, rows: 8, marked: [0]), in: store)
        _ = store.takePending()
        store.release(token: "a")
        #expect(count("a=d", in: store.takeDeletes()) == 2)
        #expect(store.imageCount == 0)
    }

    @Test("A picture that shrinks gives back the tiles it no longer has")
    func shrinkReleases() {
        let store = TerminalImageStore()
        // Three tiles, no two the same; then the first two of them.
        draw(Picture(columns: 16, rows: 12, marked: [0, 16 * 32 + 1]), in: store)
        _ = store.takePending()
        #expect(store.imageCount == 3)
        draw(Picture(columns: 16, rows: 8, marked: [0]), in: store)
        _ = store.takePending()
        #expect(store.imageCount == 2)
        store.release(token: "a")
        #expect(store.imageCount == 0)
    }

    @Test("A picture in one tile, one whose pixels don't divide into cells, or one asked whole, is sent whole")
    func sentWhole() {
        let small = TerminalImageStore()
        draw(Picture(columns: 60, rows: 4), in: small)
        #expect(count("a=t,", in: small.takePending()) == 1)

        let asked = TerminalImageStore()
        draw(Picture(columns: 16, rows: 8, marked: [0]), in: asked, tiles: false)
        #expect(count("a=t,", in: asked.takePending()) == 1)

        let uneven = TerminalImageStore()
        let picture = Picture(columns: 16, rows: 8)
        _ = uneven.placeholderRows(
            token: "a", signature: picture, columns: 16, rows: 8, tiles: true,
            pixels: { ([UInt8](repeating: 0x80, count: 33 * 15 * 4), .rgba, 33, 15) })
        #expect(count("a=t,", in: uneven.takePending()) == 1)
    }

    @Test("A picture drawn whole, then in tiles, then whole again, leaves nothing behind")
    func switchingForms() {
        let store = TerminalImageStore()
        let picture = Picture(columns: 16, rows: 8, marked: [0])
        draw(picture, in: store, tiles: false)
        draw(picture, in: store)
        draw(picture, in: store, tiles: false)
        store.release(token: "a")
        #expect(store.imageCount == 0)
    }

    @Test("What moves down into the next tile is shared from the tile it left, not sent again")
    func movingDownShares() {
        let store = TerminalImageStore()
        // 16 × 8 cells, 32 × 16 pixels: two tiles. A mark at (3, 1) in the first, then at (3, 9), the same place in
        // the second: the second tile's new pixels are the first tile's old ones.
        draw(Picture(columns: 16, rows: 8, marked: [1 * 32 + 3]), in: store)
        _ = store.takePending()
        draw(Picture(columns: 16, rows: 8, marked: [9 * 32 + 3]), in: store)
        let pending = store.takePending()
        #expect(count("a=t,", in: pending) == 0, "both tiles' new pixels were already in the terminal")
        #expect(store.imageCount == 2, "the marked tile and the plain one, nothing more")
    }

    @Test("A tile whose pixels didn't change keeps its image while the tile below it is sent again")
    func unchangedTileKept() {
        let store = TerminalImageStore()
        // Two tiles, both marked differently, so each is an image of its own.
        let rowsBefore = draw(Picture(columns: 16, rows: 8, marked: [3, 8 * 32 + 5]), in: store)
        _ = store.takePending()
        let rowsAfter = draw(Picture(columns: 16, rows: 8, marked: [3, 8 * 32 + 6]), in: store)
        #expect(count("a=t,", in: store.takePending()) == 1, "the second tile alone")
        #expect(count("a=d", in: store.takeDeletes()) == 1)
        #expect(rowsAfter?.prefix(4) == rowsBefore?.prefix(4), "the first tile's cells name the same image")
        #expect(rowsAfter?.suffix(4) != rowsBefore?.suffix(4))
        #expect(store.imageCount == 2)
    }

    @Test("A tile given back on its own is sent again, though its pixels are the same")
    func releasedTileResent() {
        let store = TerminalImageStore()
        draw(Picture(columns: 16, rows: 8, marked: [3, 8 * 32 + 5]), in: store)
        _ = store.takePending()
        store.release(token: "a#0")
        draw(Picture(columns: 16, rows: 8, marked: [3, 8 * 32 + 6]), in: store)
        #expect(count("a=t,", in: store.takePending()) == 2)
        store.release(token: "a")
        #expect(store.imageCount == 0)
    }

    @Test("Fewer bytes than the picture says are drawn whole, not read past their end")
    func shortBufferNotSliced() {
        let store = TerminalImageStore()
        let picture = Picture(columns: 16, rows: 8)
        // Half the bytes 32 × 16 RGBA pixels need: slicing them read past the end and trapped. The whole path's
        // transmission check refuses them instead.
        _ = store.placeholderRows(
            token: "a", signature: picture, columns: 16, rows: 8, tiles: true,
            pixels: { ([UInt8](repeating: 0x80, count: 32 * 16 * 2), .rgba, 32, 16) })
        #expect(count("a=t,", in: store.takePending()) <= 1, "no tiles")
    }

    @Test("Opaque tiled RGBA input transmits RGB tiles, shares RGBA storage, and reuses unchanged strips")
    func opaqueTiledConvertsOnlyChangedStrips() throws {
        let store = TerminalImageStore()
        let firstPicture = Picture(columns: 16, rows: 12, marked: [0, 16 * 32 + 1])
        let firstBytes = firstPicture.bytes
        _ = store.placeholderRows(
            token: "a", signature: firstPicture, columns: firstPicture.columns, rows: firstPicture.rows,
            tiles: true, convertsOpaqueToRGB: true,
            pixels: { (firstBytes, .rgba, firstPicture.width, firstPicture.height) })
        let initialPending = store.takePending()
        #expect(count("f=24,", in: initialPending) == 3, "all three tiles transmitted as 24-bit RGB")
        #expect(count("f=32,", in: initialPending) == 0)

        let keptAddress = try #require(store.tiled["a"]).payload.bytes.withUnsafeBufferPointer { $0.baseAddress }
        let inputAddress = firstBytes.withUnsafeBufferPointer { $0.baseAddress }
        #expect(unsafe keptAddress == inputAddress, "tiled payload shares the RGBA buffer without copying")

        // Mutate one pixel in the bottom tile only: only that tile is converted and transmitted as RGB.
        let secondPicture = Picture(columns: 16, rows: 12, marked: [0, 16 * 32 + 2])
        _ = store.placeholderRows(
            token: "a", signature: secondPicture, columns: secondPicture.columns, rows: secondPicture.rows,
            tiles: true, convertsOpaqueToRGB: true,
            pixels: { (secondPicture.bytes, .rgba, secondPicture.width, secondPicture.height) })
        let updatePending = store.takePending()
        #expect(count("a=t,", in: updatePending) == 1)
        #expect(count("f=24,", in: updatePending) == 1)
        #expect(count("a=d", in: store.takeDeletes()) == 1)

        // Flipping opacity to translucent at the same dimensions replaces all tiles cleanly as RGBA.
        let translucent = Picture(columns: 16, rows: 12, marked: [0, 16 * 32 + 2])
        _ = store.placeholderRows(
            token: "a", signature: translucent, columns: translucent.columns, rows: translucent.rows,
            tiles: true, convertsOpaqueToRGB: false,
            pixels: { (translucent.bytes, .rgba, translucent.width, translucent.height) })
        let flipPending = store.takePending()
        #expect(count("f=32,", in: flipPending) == 3, "opacity change replaces every tile with RGBA")
        #expect(count("f=24,", in: flipPending) == 0)
    }

    @Test("Untiled small opaque RGBA input still transmits as RGB")
    func opaqueUntiledConvertsWholeToRGB() {
        let store = TerminalImageStore()
        let small = Picture(columns: 16, rows: 4, marked: [0])
        _ = store.placeholderRows(
            token: "a", signature: small, columns: small.columns, rows: small.rows,
            tiles: true, convertsOpaqueToRGB: true,
            pixels: { (small.bytes, .rgba, small.width, small.height) })
        let pending = store.takePending()
        #expect(count("f=24,", in: pending) == 1)
        #expect(count("f=32,", in: pending) == 0)
    }

    @Test("Dropping alpha copies the slice's pixels, three bytes of each")
    func rgbBytesOfASlice() {
        let rgba: [UInt8] = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]
        #expect(TerminalImageStore.rgbBytes(droppingAlphaFrom: rgba) == [1, 2, 3, 5, 6, 7, 9, 10, 11])
        #expect(TerminalImageStore.rgbBytes(droppingAlphaFrom: rgba, in: 4..<12) == [5, 6, 7, 9, 10, 11])
        #expect(TerminalImageStore.rgbBytes(droppingAlphaFrom: rgba, in: 4..<4).isEmpty)
        #expect(TerminalImageStore.rgbBytes(droppingAlphaFrom: []).isEmpty)
    }

    #if !os(WASI)  // Exit tests need a child process, which WASI cannot start.
        /// The copy reads unchecked, so the slice is checked once before it: in a child process, because the
        /// stop would end the whole test run.
        @Test("Dropping alpha from a slice past the picture's bytes stops, and does not read past them")
        func rgbBytesPastTheEndStops() async {
            await #expect(processExitsWith: .failure) {
                _ = TerminalImageStore.rgbBytes(droppingAlphaFrom: [1, 2, 3, 4, 5, 6, 7, 8], in: 4..<12)
            }
        }
    #endif

    @Test("Tiled pictures taller than 297 rows render every strip with strip-local row marks")
    func tiledPictureTallerThan297Rows() {
        let store = TerminalImageStore()
        // 304 rows = 76 strips of 4 rows (> KittyGraphics.maximumCellExtent = 297).
        let tall = Picture(columns: 4, rows: 304, marked: [0, 303 * 4])
        let rows = store.placeholderRows(
            token: "tall", signature: tall, columns: tall.columns, rows: tall.rows,
            tiles: true, convertsOpaqueToRGB: true,
            pixels: { (tall.bytes, .rgba, tall.width, tall.height) })
        #expect(rows?.count == 304)
        let pending = store.takePending()
        #expect(count("a=t,", in: pending) >= 2, "distinct strips transmitted")
        #expect(rows?.allSatisfy { $0.unicodeScalars.contains("\u{10EEEE}") } == true)
        store.release(token: "tall")
        #expect(store.imageCount == 0)
    }

    @Test("Tiled pictures wider than 297 columns split into side-by-side bands and update per band")
    func tiledPictureWiderThan297Columns() {
        let store = TerminalImageStore()
        // 310 columns = band 0 (297 cols) + band 1 (13 cols), 4 rows -> 2 tiles.
        let wide1 = Picture(columns: 310, rows: 4, marked: [0, 305])
        let rows1 = store.placeholderRows(
            token: "wide", signature: wide1, columns: wide1.columns, rows: wide1.rows,
            tiles: true, convertsOpaqueToRGB: true,
            pixels: { (wide1.bytes, .rgba, wide1.width, wide1.height) })
        #expect(rows1?.count == 4)
        let pending1 = store.takePending()
        #expect(count("a=t,", in: pending1) == 2, "297-col band + 13-col band")
        #expect(count("c=297,r=4", in: pending1) == 1)
        #expect(count("c=13,r=4", in: pending1) == 1)
        #expect(rows1?.allSatisfy { $0.stripped.count == 310 } == true)

        // Mutate only a pixel in band 1 (column 305 -> 306): only band 1 re-transmits or edits.
        let wide2 = Picture(columns: 310, rows: 4, marked: [0, 306])
        let rows2 = store.placeholderRows(
            token: "wide", signature: wide2, columns: wide2.columns, rows: wide2.rows,
            tiles: true, convertsOpaqueToRGB: true,
            pixels: { (wide2.bytes, .rgba, wide2.width, wide2.height) })
        #expect(rows2?.count == 4)
        let pending2 = store.takePending()
        let edits2 = store.takeEdits()
        #expect(count("a=t,", in: pending2) + count("a=f,", in: edits2) == 1, "unchanged band 0 is reused")

        store.release(token: "wide")
        #expect(store.imageCount == 0)
    }
}
