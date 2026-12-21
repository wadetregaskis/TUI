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
// for every picture source; a tile-map API stays in fun (née tuiarcade).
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

    /// A picture this store sent as tiles: what it was asked for, and the
    /// tokens its tiles are held under, in reading order.
    struct TiledPicture {
        let signature: AnyImageSignature
        let columns: Int
        let rows: Int
        let tileTokens: [String]
        let cells: [String]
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
        payload: () -> (bytes: [UInt8], format: KittyGraphics.PixelFormat, width: Int, height: Int)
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
        let stride = pixels.width * bytesPerPixel

        // The tiles this picture had, pinned while it is sliced: a tile that changes lets go of its old image
        // at once, and a sprite moving right or down puts those pixels in a LATER tile of this same picture,
        // which should find and share them rather than send them again.
        var pins: [String] = []
        for old in tiled[token]?.tileTokens ?? [] where hold(imageOf: old, for: "\(old)#pin") {
            pins.append("\(old)#pin")
        }
        defer { for pin in pins { release(token: pin) } }

        var lines = Array(repeating: "", count: rows)
        var tokens: [String] = []
        var top = 0
        while top < rows {
            let height = min(tile.rows, rows - top)
            var left = 0
            while left < columns {
                let width = min(tile.columns, columns - left)
                var bytes: [UInt8] = []
                bytes.reserveCapacity(width * across * height * down * bytesPerPixel)
                for line in (top * down)..<((top + height) * down) {
                    let start = line * stride + left * across * bytesPerPixel
                    bytes += pixels.bytes[start..<(start + width * across * bytesPerPixel)]
                }
                let signature = TileSignature(
                    width: width * across, height: height * down, format: pixels.format, bytes: bytes)
                let tileToken = "\(token)#\(tokens.count)"
                tokens.append(tileToken)
                guard
                    let cells = placeholderRows(
                        token: tileToken, signature: AnyImageSignature(signature),
                        bucket: { AnyHashable(signature.storeBucket) },
                        columns: width, rows: height, keepsOwnPixels: keepsOwnPixels,
                        pixels: { (signature.bytes, signature.format, signature.width, signature.height) })
                else {
                    for made in tokens { release(token: made) }
                    releaseTiles(of: token)
                    return nil
                }
                for (offset, cellRow) in cells.enumerated() { lines[top + offset] += cellRow }
                left += width
            }
            top += height
        }
        // A picture drawn whole before is drawn in tiles now: let go of the whole image only now that every
        // tile is held, so a tile that failed above left it in place for the whole path to find.
        if let id = entries.removeValue(forKey: token) { letGo(of: id, by: token) }
        // Tiles the picture had and has no more: it shrank.
        if let before = tiled[token] {
            for old in before.tileTokens.dropFirst(tokens.count) { release(token: old) }
        }
        tiled[token] = TiledPicture(
            signature: wanted, columns: columns, rows: rows, tileTokens: tokens, cells: lines)
        return lines
    }

    /// Gives back the tiles of `token`'s picture, if it was drawn in tiles.
    func releaseTiles(of token: String) {
        guard let picture = tiled.removeValue(forKey: token) else { return }
        for tile in picture.tileTokens { release(token: tile) }
    }
}
