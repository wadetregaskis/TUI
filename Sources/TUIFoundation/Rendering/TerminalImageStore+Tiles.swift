//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalImageStore+Tiles.swift
//
//  A picture sent as tiles of whole cells, each an image of its own named by
//  its pixels: a picture that changes in one place sends that place again and
//  no more, and a tile that is the same as another, here or in another view,
//  is sent once and drawn wherever it is.
//
//  Created by Wade Tregaskis
//  License: MIT

// Owner's ruling, 2026-12-15: content-addressed tiles in the picture store,
// for every picture source; a tile-map API stays in fun.
// See Documentation/Images and terminal graphics/Terminal graphics protocols.md.

import Foundation

extension TerminalImageStore {
    // Profiled (remora's flame graph as a picture): `AnyImageSignature.==`, a
    // canvas's pixels compared with the last frame's, was 299 ms.
    /// Whether two pictures' pixels are the same bytes: compared as memory,
    /// where `==` on the arrays compares them a byte at a time. A canvas asks
    /// it of every pixel it drew, every frame, to learn the terminal already
    /// has the picture.
    static func samePixels(_ lhs: [UInt8], _ rhs: [UInt8]) -> Bool {
        guard lhs.count == rhs.count else { return false }
        return lhs.withUnsafeBytes { left in
            rhs.withUnsafeBytes { right in
                guard let leftStart = left.baseAddress, let rightStart = right.baseAddress,
                    unsafe leftStart != rightStart
                else { return true }
                return unsafe memcmp(leftStart, rightStart, left.count) == 0
            }
        }
    }

    /// How big a tile is, in cells. The last column and row of tiles take
    /// what is left.
    static let tileCells = (columns: 8, rows: 4)

    /// A picture's pixels: RGBA or RGB bytes, a row at a time.
    typealias TilePixels = (bytes: [UInt8], format: KittyGraphics.PixelFormat, width: Int, height: Int)

    /// A picture this store sent as tiles: what it was asked for, and the
    /// tokens its tiles are held under, in reading order.
    struct TiledPicture {
        let signature: AnyImageSignature
        let columns: Int
        let rows: Int
        let tileTokens: [String]
        let cells: [String]
        /// The pixels it was sent from, and each tile's rows of cells: a tile
        /// whose pixels are the same next time is its rows again, not sliced,
        /// hashed or looked up.
        let payload: TilePixels
        let tileCells: [[String]]
        /// Each cell's pixels, hashed, and the image cell that draws it: where a changed tile finds the cells the
        /// terminal already holds (TerminalImageStore+TileCells.swift).
        let drawn: PictureCells
    }

    /// A tile, named by its pixels: two tiles with the same pixels are one
    /// picture, wherever they are drawn.
    struct TileSignature: ImageStoreSignature {
        let width: Int
        let height: Int
        let format: KittyGraphics.PixelFormat
        let bytes: [UInt8]
        /// A hash of the pixels, which the store files the tile under, and
        /// which `==` checks before comparing them.
        let hash: Int

        init(width: Int, height: Int, format: KittyGraphics.PixelFormat, bytes: [UInt8]) {
            self.width = width
            self.height = height
            self.format = format
            self.bytes = bytes
            var hasher = Hasher()
            hasher.combine(width)
            hasher.combine(height)
            bytes.withUnsafeBytes { unsafe hasher.combine(bytes: $0) }
            hash = hasher.finalize()
        }

        var storeBucket: Int { hash }

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.hash == rhs.hash && lhs.width == rhs.width && lhs.height == rhs.height
                && lhs.format == rhs.format && TerminalImageStore.samePixels(lhs.bytes, rhs.bytes)
        }
    }

    /// The cells of the picture `wanted` as tiles, or `nil` where it can't
    /// be tiled: it fits in one tile, or its pixels don't divide into its
    /// cells. `payload` is the picture's pixels, made at most once.
    func tiledRows(
        token: String, signature wanted: AnyImageSignature, columns: Int, rows: Int, keepsOwnPixels: Bool,
        payload: () -> TilePixels
    ) -> [String]? {
        if let picture = tiled[token], picture.signature == wanted, picture.columns == columns, picture.rows == rows {
            return picture.cells
        }
        let tile = Self.tileCells
        guard columns > tile.columns || rows > tile.rows else { return nil }
        let pixels = payload()
        let bytesPerPixel = pixels.format.stride
        // Pixels that don't divide into the cells, or fewer bytes than they say: drawn whole, where the
        // transmission's own check turns a short buffer into glyphs rather than a read past its end.
        guard pixels.width > 0, pixels.height > 0,
            pixels.width.isMultiple(of: columns), pixels.height.isMultiple(of: rows),
            pixels.bytes.count >= pixels.width * pixels.height * bytesPerPixel
        else { return nil }
        let across = pixels.width / columns
        let down = pixels.height / rows
        // The last frame's picture, if it was this one's size: a tile whose pixels it shares is that tile again,
        // neither sliced, hashed nor looked up. Profiled (fun's Toadie in pixels, 160 x 48 at 16 x 34-pixel cells):
        // doing that for every tile of every changed frame, unchanged tiles and all, was 40% of the app's time.
        let before = tiled[token].flatMap { picture in
            picture.columns == columns && picture.rows == rows && picture.payload.width == pixels.width
                && picture.payload.height == pixels.height && picture.payload.format == pixels.format
                ? picture : nil
        }

        // The tiles that changed lose their images as they are sent again. Pinned while the picture is sliced: a
        // sprite moving right or down puts those pixels in a LATER tile of this same picture, which should find and
        // share them rather than send them again. A tile that hasn't changed keeps its image, and needs no pin.
        var pin: String?
        defer { if let pin { release(token: pin) } }
        // Each cell's hash and image cell: the last frame's, where a tile hasn't changed.
        let cellCount = columns * rows
        var drawn =
            before?.drawn
            ?? PictureCells(
                hashes: Array(repeating: 0, count: cellCount),
                places: Array(repeating: KittyGraphics.PlaceholderCell(id: 0, row: 0, column: 0), count: cellCount))
        var finder = before.map { picture in
            CellFinder(
                pixels: pixels, before: picture, columns: columns, across: across, down: down,
                heldTiles: picture.tileTokens.map(isHeld))
        }

        var lines = Array(repeating: "", count: rows)
        var tokens: [String] = []
        var tileCells: [[String]] = []
        var top = 0
        while top < rows {
            let height = min(tile.rows, rows - top)
            var left = 0
            while left < columns {
                let width = min(tile.columns, columns - left)
                let index = tokens.count
                let tileToken = before.map { $0.tileTokens[index] } ?? "\(token)#\(index)"
                tokens.append(tileToken)
                let box = TileBox(left: left, top: top, width: width, height: height, across: across, down: down)
                if let before, Self.samePixels(in: box, of: pixels, and: before.payload), isHeld(tileToken) {
                    tileCells.append(before.tileCells[index])
                    for (offset, cellRow) in before.tileCells[index].enumerated() { lines[top + offset] += cellRow }
                    left += width
                    continue
                }
                if pin == nil {
                    // The first change: pin every image the picture's cells named, so none is deleted while a later
                    // tile may still share it or name a cell of it.
                    pin = pinTiles(of: token)
                }
                guard
                    let cells = changedTileRows(
                        tileToken, box, of: pixels, columns: columns, finder: &finder, drawn: &drawn,
                        keepsOwnPixels: keepsOwnPixels)
                else {
                    for made in tokens { release(token: made) }
                    releaseTiles(of: token)
                    return nil
                }
                tileCells.append(cells)
                for (offset, cellRow) in cells.enumerated() { lines[top + offset] += cellRow }
                left += width
            }
            top += height
        }
        // A picture drawn whole before is drawn in tiles now: let go of the whole image only now that every
        // tile is held, so a tile that failed above left it in place for the whole path to find.
        if let id = entries.removeValue(forKey: token) { letGo(of: id, by: token) }
        // Tiles the picture had and has no more: it shrank.
        if let previous = tiled[token] {
            for old in previous.tileTokens.dropFirst(tokens.count) { release(token: old) }
        }
        tiled[token] = TiledPicture(
            signature: wanted, columns: columns, rows: rows, tileTokens: tokens, cells: lines,
            payload: pixels, tileCells: tileCells, drawn: drawn)
        return lines
    }

    /// One tile's cells, and its pixels' place in the picture's: `across` x `down` pixels a cell.
    struct TileBox {
        let left: Int
        let top: Int
        let width: Int
        let height: Int
        let across: Int
        let down: Int

        /// The tile's cells, in reading order, as indices into a picture `columns` cells across.
        func cellIndices(columns: Int) -> [Int] {
            // Loops, not a `flatMap` over the rows: the compiler took too long to type-check that.
            var indices: [Int] = []
            indices.reserveCapacity(width * height)
            for row in top..<(top + height) {
                let start = row * columns + left
                indices.append(contentsOf: start..<(start + width))
            }
            return indices
        }

        /// The tile's rows of pixels, and the bytes each starts at in a picture of `pixels` and `stride` bytes a row.
        func rows(stride: Int, bytesPerPixel: Int) -> (lines: Range<Int>, start: (Int) -> Int, bytes: Int) {
            let offset = left * across * bytesPerPixel
            return ((top * down)..<((top + height) * down), { $0 * stride + offset }, width * across * bytesPerPixel)
        }
    }

    /// Whether `box`'s pixels are the same in `new` as in `old`, two pictures of the same size and format.
    static func samePixels(in box: TileBox, of new: TilePixels, and old: TilePixels) -> Bool {
        let bytesPerPixel = new.format.stride
        let rows = box.rows(stride: new.width * bytesPerPixel, bytesPerPixel: bytesPerPixel)
        return new.bytes.withUnsafeBytes { newBytes in
            old.bytes.withUnsafeBytes { oldBytes in
                guard let newStart = newBytes.baseAddress, let oldStart = oldBytes.baseAddress else { return false }
                return rows.lines.allSatisfy { line in
                    unsafe memcmp(newStart + rows.start(line), oldStart + rows.start(line), rows.bytes) == 0
                }
            }
        }
    }

    /// Sends `box` of `pixels` as the tile `tileToken`, unless the terminal holds those pixels already, and
    /// gives its cells, or `nil` where it can't be sent.
    func sendTile(_ tileToken: String, _ box: TileBox, of pixels: TilePixels, keepsOwnPixels: Bool) -> [String]? {
        let bytesPerPixel = pixels.format.stride
        let rows = box.rows(stride: pixels.width * bytesPerPixel, bytesPerPixel: bytesPerPixel)
        var bytes: [UInt8] = []
        bytes.reserveCapacity(rows.lines.count * rows.bytes)
        for line in rows.lines {
            let start = rows.start(line)
            bytes += pixels.bytes[start..<(start + rows.bytes)]
        }
        let signature = TileSignature(
            width: box.width * box.across, height: box.height * box.down, format: pixels.format, bytes: bytes)
        return placeholderRows(
            token: tileToken, signature: AnyImageSignature(signature),
            bucket: { AnyHashable(signature.storeBucket) },
            columns: box.width, rows: box.height, keepsOwnPixels: keepsOwnPixels,
            pixels: { (signature.bytes, signature.format, signature.width, signature.height) })
    }

    /// Holds every image the cells of `token`'s picture name a second time, under the token given back, so none
    /// goes while it is held.
    private func pinTiles(of token: String) -> String {
        let pin = "\(token)#pin"
        var named = Set<KittyGraphics.ImageID>()
        for tile in tiled[token]?.tileTokens ?? [] {
            if let id = entries[tile] { named.insert(id) }
            named.formUnion(holds[tile] ?? [])
        }
        holdImages(named, for: pin)
        return pin
    }

    /// Whether `tileToken` still holds the images its cells name: not given back on its own.
    private func isHeld(_ tileToken: String) -> Bool {
        entries[tileToken] != nil || holds[tileToken] != nil
    }

    /// Gives back the tiles of `token`'s picture, if it was drawn in tiles.
    func releaseTiles(of token: String) {
        guard let picture = tiled.removeValue(forKey: token) else { return }
        for tile in picture.tileTokens { release(token: tile) }
    }
}
