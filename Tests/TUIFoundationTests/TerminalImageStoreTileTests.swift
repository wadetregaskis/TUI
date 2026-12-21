//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalImageStoreTileTests.swift
//
//  A picture bigger than a tile goes to the terminal as tiles of whole cells,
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
        // 16 × 8 cells: two tiles across, two down. Every tile is grey, and
        // one is marked, so three are one picture.
        let rows = draw(Picture(columns: 16, rows: 8, marked: [0]), in: store)
        #expect(rows?.count == 8)
        #expect(rows?.allSatisfy { $0.strippedLength == 16 } == true)
        let pending = store.takePending()
        #expect(count("a=t,", in: pending) == 2, "the marked tile, and one for the three the same")
        #expect(store.imageCount == 2)
    }

    @Test("A change sends only the tile it touched, and deletes the one it replaced")
    func changeSendsOneTile() {
        let store = TerminalImageStore()
        draw(Picture(columns: 16, rows: 8, marked: [0]), in: store)
        _ = store.takePending()
        // A pixel in the bottom-right tile, the second of its top row: not
        // where the first tile's mark is, or the two would be one picture.
        let lastTile = 8 * 32 + 17
        draw(Picture(columns: 16, rows: 8, marked: [0, lastTile]), in: store)
        let pending = store.takePending()
        #expect(count("a=t,", in: pending) == 1)
        #expect(store.takeDeletes().isEmpty, "the grey tile is still drawn by the two others")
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
        draw(Picture(columns: 16, rows: 8, marked: [0]), in: store)
        _ = store.takePending()
        draw(Picture(columns: 16, rows: 4, marked: [0]), in: store)
        _ = store.takePending()
        #expect(store.imageCount == 2)
        store.release(token: "a")
        #expect(store.imageCount == 0)
    }

    @Test("A picture in one tile, one whose pixels don't divide into cells, or one asked whole, is sent whole")
    func sentWhole() {
        let small = TerminalImageStore()
        draw(Picture(columns: 8, rows: 4), in: small)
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

    @Test("What moves right into the next tile is shared from the tile it left, not sent again")
    func movingRightShares() {
        let store = TerminalImageStore()
        // 16 × 4 cells, 32 × 8 pixels: two tiles across. A mark at (3, 1) in the first, then at (19, 1), the same
        // place in the second: the second tile's new pixels are the first tile's old ones.
        draw(Picture(columns: 16, rows: 4, marked: [1 * 32 + 3]), in: store)
        _ = store.takePending()
        draw(Picture(columns: 16, rows: 4, marked: [1 * 32 + 19]), in: store)
        let pending = store.takePending()
        #expect(count("a=t,", in: pending) == 0, "both tiles' new pixels were already in the terminal")
        #expect(store.imageCount == 2, "the marked tile and the plain one, nothing more")
    }

    @Test("A tile whose pixels didn't change keeps its image while the tile beside it is sent again")
    func unchangedTileKept() {
        let store = TerminalImageStore()
        // Two tiles across, both marked differently, so each is an image of its own.
        let rowsBefore = draw(Picture(columns: 16, rows: 4, marked: [3, 19 + 32]), in: store)
        _ = store.takePending()
        let rowsAfter = draw(Picture(columns: 16, rows: 4, marked: [3, 20 + 32]), in: store)
        #expect(count("a=t,", in: store.takePending()) == 1, "the second tile alone")
        #expect(count("a=d", in: store.takeDeletes()) == 1)
        // Each row opens with the first tile's image, named in its foreground: the same image.
        let firstImage = { (rows: [String]?) in rows?.map { String($0.prefix { $0 != "m" }) } }
        #expect(firstImage(rowsAfter) == firstImage(rowsBefore))
        #expect(rowsAfter != rowsBefore)
        #expect(store.imageCount == 2)
    }

    @Test("A tile given back on its own is sent again, though its pixels are the same")
    func releasedTileResent() {
        let store = TerminalImageStore()
        draw(Picture(columns: 16, rows: 4, marked: [3, 19 + 32]), in: store)
        _ = store.takePending()
        store.release(token: "a#0")
        draw(Picture(columns: 16, rows: 4, marked: [3, 20 + 32]), in: store)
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
}
