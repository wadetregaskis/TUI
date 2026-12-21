//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalImageStore+TileCells.swift
//
//  A changed tile drawn from the cells the terminal already holds: a picture
//  that scrolls, or a sprite that moves over a still scene, changes a tile's
//  cells mostly into cells it had a frame ago somewhere else. A placeholder
//  cell can name any cell of any image, so those cells name where their
//  pixels already are, and only the cells the terminal has never seen are
//  sent, packed into one small image.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

extension TerminalImageStore {
    /// A picture's cells as one frame drew them: each cell's pixels, hashed,
    /// and the image cell that draws it, in reading order.
    struct PictureCells {
        var hashes: [Int]
        var places: [KittyGraphics.PlaceholderCell]
    }

    /// Finds, for a changed tile, a cell the terminal already holds with each of its cells' pixels.
    ///
    /// Looks first where the cell was (nothing moved there), then one cell on from where its left-hand neighbour
    /// was found (a run that moved together), then anywhere in the last frame's picture or among the cells this
    /// frame has already placed.
    struct CellFinder {
        let pixels: TilePixels
        let before: TiledPicture
        let columns: Int
        let across: Int
        let down: Int
        /// Whether each of the last frame's tiles still holds the images its cells name: a tile given back on its
        /// own has let them go, and its cells name nothing any more.
        let heldTiles: [Bool]
        /// The last frame's cells, by hash: made the first time a cell is not found where it was.
        private var earlier: [Int: [Int]]?
        /// This frame's cells already placed, by hash.
        private var placed: [Int: [Int]] = [:]

        init(pixels: TilePixels, before: TiledPicture, columns: Int, across: Int, down: Int, heldTiles: [Bool]) {
            self.pixels = pixels
            self.before = before
            self.columns = columns
            self.across = across
            self.down = down
            self.heldTiles = heldTiles
        }

        /// Where the last frame's cell `index` was found, if it came from the last frame.
        enum Source: Equatable {
            case earlier(Int)
            case placed(Int)
        }

        /// The image cell already holding the pixels of this frame's cell `index`, whose hash is `hash`, and where
        /// it was found; `after` is where the cell to its left was found, if it was.
        mutating func find(
            _ index: Int, hash: Int, after left: Source?, cells: PictureCells
        ) -> (place: KittyGraphics.PlaceholderCell, source: Source)? {
            let old = before.drawn
            if old.hashes[index] == hash, same(index, earlierCell: index), isHeld(index) {
                return (old.places[index], .earlier(index))
            }
            if case .earlier(let leftSource)? = left, !(leftSource + 1).isMultiple(of: columns),
                leftSource + 1 < old.hashes.count
            {
                let next = leftSource + 1
                if old.hashes[next] == hash, same(index, earlierCell: next), isHeld(next) {
                    return (old.places[next], .earlier(next))
                }
            }
            if earlier == nil {
                var made: [Int: [Int]] = [:]
                made.reserveCapacity(before.drawn.hashes.count)
                for (cell, cellHash) in before.drawn.hashes.enumerated() { made[cellHash, default: []].append(cell) }
                earlier = made
            }
            for candidate in earlier?[hash] ?? [] where isHeld(candidate) && same(index, earlierCell: candidate) {
                return (old.places[candidate], .earlier(candidate))
            }
            for candidate in placed[hash] ?? [] where same(index, placedCell: candidate) {
                return (cells.places[candidate], .placed(candidate))
            }
            return nil
        }

        /// Notes that this frame's cell `index` is placed, for a later cell with its pixels to name it too.
        mutating func didPlace(_ index: Int, hash: Int) {
            placed[hash, default: []].append(index)
        }

        /// Whether the last frame's cell `index` is in a tile that still holds its images.
        private func isHeld(_ index: Int) -> Bool {
            let tile = TerminalImageStore.tileCells
            let tilesAcross = (columns + tile.columns - 1) / tile.columns
            return heldTiles[index / columns / tile.rows * tilesAcross + index % columns / tile.columns]
        }

        private func same(_ index: Int, earlierCell other: Int) -> Bool {
            TerminalImageStore.samePixels(
                cell: index, of: pixels, andCell: other, of: before.payload, columns: columns, across: across,
                down: down)
        }

        private func same(_ index: Int, placedCell other: Int) -> Bool {
            TerminalImageStore.samePixels(
                cell: index, of: pixels, andCell: other, of: pixels, columns: columns, across: across, down: down)
        }
    }

    /// The rows of tile `box` of `pixels`, a picture `columns` cells across, whose pixels changed: drawn from the
    /// cells the terminal holds where it holds some (`finder`, from the last frame), and otherwise sent as an image
    /// of its own under `tileToken`. Notes its cells' hashes and image cells in `drawn`; `nil` where it can't be sent.
    func changedTileRows(
        _ tileToken: String, _ box: TileBox, of pixels: TilePixels, columns: Int, finder: inout CellFinder?,
        drawn: inout PictureCells, keepsOwnPixels: Bool
    ) -> [String]? {
        let indices = box.cellIndices(columns: columns)
        for index in indices {
            drawn.hashes[index] = Self.cellHash(index, of: pixels, columns: columns, across: box.across, down: box.down)
        }
        var resolved: TileReuse = .nothingFound
        if finder != nil {
            resolved = reuseCells(
                tileToken, box, of: pixels, columns: columns, finder: &finder!, drawn: &drawn,
                keepsOwnPixels: keepsOwnPixels)
        }
        let rows: [String]?
        switch resolved {
        case .rows(let reused): rows = reused
        case .failed: rows = nil
        case .nothingFound:
            // No cell of it is in the terminal: the tile as an image of its own, as it is.
            rows = sendTile(tileToken, box, of: pixels, keepsOwnPixels: keepsOwnPixels)
            if rows != nil, let id = entries[tileToken] {
                holdImages([], for: tileToken)
                for index in indices {
                    drawn.places[index] = KittyGraphics.PlaceholderCell(
                        id: id, row: index / columns - box.top, column: index % columns - box.left)
                }
            }
        }
        if rows != nil { for index in indices { finder?.didPlace(index, hash: drawn.hashes[index]) } }
        return rows
    }

    /// What became of a changed tile drawn from the cells the terminal holds.
    enum TileReuse {
        /// None of its cells is in the terminal: it goes as an image of its own.
        case nothingFound
        /// Its cells couldn't be sent.
        case failed
        /// Its rows: cells the terminal held, and the rest sent as one image of just them.
        case rows([String])
    }

    /// The rows of changed tile `box` of `pixels`, a picture `columns` cells across, naming the cells the terminal
    /// already holds wherever it holds them and sending only the rest, packed side by side into one image under
    /// `tileToken`. `drawn` has the tile's cells' hashes, and is given their image cells.
    func reuseCells(
        _ tileToken: String, _ box: TileBox, of pixels: TilePixels, columns: Int, finder: inout CellFinder,
        drawn: inout PictureCells, keepsOwnPixels: Bool
    ) -> TileReuse {
        var missing: [Int] = []
        var foundAny = false
        for row in box.top..<(box.top + box.height) {
            var left: CellFinder.Source?
            for index in (row * columns + box.left)..<(row * columns + box.left + box.width) {
                if let hit = finder.find(index, hash: drawn.hashes[index], after: left, cells: drawn) {
                    drawn.places[index] = hit.place
                    left = hit.source
                    foundAny = true
                } else {
                    missing.append(index)
                    left = nil
                }
            }
        }
        guard foundAny else { return .nothingFound }
        if missing.isEmpty {
            if let own = entries.removeValue(forKey: tileToken) { letGo(of: own, by: tileToken) }
        } else {
            // The cells the terminal has never seen, each once, however many times the tile has it.
            var packed: [Int] = []
            var column: [Int: Int] = [:]
            for index in missing {
                let hash = drawn.hashes[index]
                if let same = packed.firstIndex(where: { other in
                    drawn.hashes[other] == hash
                        && Self.samePixels(
                            cell: other, of: pixels, andCell: index, of: pixels, columns: columns, across: box.across,
                            down: box.down)
                }) {
                    column[index] = same
                } else {
                    column[index] = packed.count
                    packed.append(index)
                }
            }
            guard let id = sendCells(packed, as: tileToken, of: pixels, columns: columns, box: box, keepsOwnPixels: keepsOwnPixels)
            else { return .failed }
            for index in missing {
                drawn.places[index] = KittyGraphics.PlaceholderCell(id: id, row: 0, column: column[index] ?? 0)
            }
        }
        var rows: [String] = []
        var named = Set<KittyGraphics.ImageID>()
        for row in box.top..<(box.top + box.height) {
            let start = row * columns + box.left
            let places = drawn.places[start..<(start + box.width)]
            for place in places { named.insert(place.id) }
            rows.append(KittyGraphics.placeholderRow(places))
        }
        holdImages(named, for: tileToken)
        return .rows(rows)
    }

    /// Sends cells `packed` of `pixels`, a picture `columns` cells across, side by side as one image under
    /// `tileToken`, unless the terminal holds those pixels already, and gives its id, or `nil` where it can't be sent.
    private func sendCells(
        _ packed: [Int], as tileToken: String, of pixels: TilePixels, columns: Int, box: TileBox, keepsOwnPixels: Bool
    ) -> KittyGraphics.ImageID? {
        let cells = packed.map { Self.cellBytes($0, columns: columns, across: box.across, down: box.down, of: pixels) }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(packed.count * (cells.first?.rowBytes ?? 0) * box.down)
        for line in 0..<box.down {
            for cell in cells {
                let start = cell.start + line * cell.stride
                bytes += pixels.bytes[start..<(start + cell.rowBytes)]
            }
        }
        let signature = TileSignature(
            width: packed.count * box.across, height: box.down, format: pixels.format, bytes: bytes)
        guard
            placeholderRows(
                token: tileToken, signature: AnyImageSignature(signature),
                bucket: { AnyHashable(signature.storeBucket) },
                columns: packed.count, rows: 1, keepsOwnPixels: keepsOwnPixels,
                pixels: { (signature.bytes, signature.format, signature.width, signature.height) }) != nil
        else { return nil }
        return entries[tileToken]
    }

    /// The bytes cell `index` of a picture `columns` cells across starts at, and how many it has a pixel row.
    static func cellBytes(_ index: Int, columns: Int, across: Int, down: Int, of pixels: TilePixels) -> (
        start: Int, rowBytes: Int, stride: Int
    ) {
        let bytesPerPixel = pixels.format.stride
        let stride = pixels.width * bytesPerPixel
        let row = index / columns
        let column = index % columns
        return (row * down * stride + column * across * bytesPerPixel, across * bytesPerPixel, stride)
    }

    /// A hash of cell `index`'s pixels.
    static func cellHash(_ index: Int, of pixels: TilePixels, columns: Int, across: Int, down: Int) -> Int {
        let cell = cellBytes(index, columns: columns, across: across, down: down, of: pixels)
        var hasher = Hasher()
        pixels.bytes.withUnsafeBytes { bytes in
            for line in 0..<down {
                let start = cell.start + line * cell.stride
                unsafe hasher.combine(bytes: UnsafeRawBufferPointer(rebasing: bytes[start..<(start + cell.rowBytes)]))
            }
        }
        return hasher.finalize()
    }

    /// Whether cell `index` of `pixels` and cell `other` of `others`, two pictures of the same size and format,
    /// are the same pixels.
    static func samePixels(
        cell index: Int, of pixels: TilePixels, andCell other: Int, of others: TilePixels, columns: Int, across: Int,
        down: Int
    ) -> Bool {
        let mine = cellBytes(index, columns: columns, across: across, down: down, of: pixels)
        let theirs = cellBytes(other, columns: columns, across: across, down: down, of: others)
        return pixels.bytes.withUnsafeBytes { left in
            others.bytes.withUnsafeBytes { right in
                guard let leftStart = left.baseAddress, let rightStart = right.baseAddress else { return false }
                for line in 0..<down
                where unsafe memcmp(
                    leftStart + mine.start + line * mine.stride, rightStart + theirs.start + line * theirs.stride,
                    mine.rowBytes) != 0
                {
                    return false
                }
                return true
            }
        }
    }
}
