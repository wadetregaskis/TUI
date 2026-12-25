//  🖥️ TUI — A Terminal UI framework for Swift
//  CanvasRaster+TouchedTiles.swift
//
//  Which parts of a canvas's pixels anything has written to, so that what
//  reads them for clear cells costs what was drawn, not the canvas.
//
//  Created by Wade Tregaskis
//  License: MIT

extension CanvasRaster {
    /// The tiles of a raster's pixels, ``side`` × ``side`` each, that a write
    /// has reached: a tile never reached holds the clear pixels the raster was
    /// made of.
    ///
    /// Marked for each paint's whole box rather than its every pixel, which a
    /// paint's inner loop would pay for: a tile marked may still be clear, so a
    /// reader checks its pixels, and one not marked never needs to.
    struct TouchedTiles {
        /// A tile's side in pixels: a cell of a terminal's picture is about 9
        /// × 18 of them, and of half blocks 1 × 2.
        static let side = 8

        /// The tiles across and down.
        let across: Int
        let down: Int
        /// The raster's size, which the last tile of a row or column is cut to.
        private let width: Int
        private let height: Int
        /// Whether each tile is marked, row by row.
        private var marked: [Bool]
        /// The tiles marked, by their index, in the order they were.
        private(set) var tiles: [Int] = []
        /// Whether the raster as a whole may have been written to: a fill or
        /// paint of it all, a filter, a transform of every pixel. ``tiles`` is
        /// then not kept.
        private(set) var everywhere = false

        init(width: Int, height: Int) {
            self.width = width
            self.height = height
            across = (width + Self.side - 1) / Self.side
            down = (height + Self.side - 1) / Self.side
            marked = [Bool](repeating: false, count: across * down)
        }

        /// How many tiles the raster has.
        var count: Int { marked.count }

        /// Marks every tile.
        mutating func markAll() {
            guard !everywhere else { return }
            everywhere = true
            marked = []
            tiles = []
        }

        /// Marks the tiles under the pixels `x` × `y`, which lie in the raster.
        mutating func mark(x: Range<Int>, y: Range<Int>) {
            guard !everywhere, !x.isEmpty, !y.isEmpty else { return }
            // A board's ground, laid first, spares every paint on it the marking.
            guard x != 0..<width || y != 0..<height else {
                markAll()
                return
            }
            for row in (y.lowerBound / Self.side)...((y.upperBound - 1) / Self.side) {
                for column in (x.lowerBound / Self.side)...((x.upperBound - 1) / Self.side) {
                    let tile = row * across + column
                    guard !marked[tile] else { continue }
                    marked[tile] = true
                    tiles.append(tile)
                }
            }
        }

        /// Marks what `other`, of a raster of the same size, marks.
        mutating func mark(_ other: Self) {
            guard !everywhere else { return }
            guard !other.everywhere else {
                markAll()
                return
            }
            for tile in other.tiles where !marked[tile] {
                marked[tile] = true
                tiles.append(tile)
            }
        }

        /// The pixels of `tile`, cut to the raster.
        func pixels(of tile: Int) -> (x: Range<Int>, y: Range<Int>) {
            let (column, row) = (tile % across, tile / across)
            return (
                (column * Self.side)..<min(width, (column + 1) * Self.side),
                (row * Self.side)..<min(height, (row + 1) * Self.side)
            )
        }

        /// The tight pixel bounding box covering all touched tiles, or `nil`
        /// when no tile has been touched.
        var pixelBounds: (x: Range<Int>, y: Range<Int>)? {
            if everywhere { return (0..<width, 0..<height) }
            guard !tiles.isEmpty else { return nil }
            var minCol = across
            var maxCol = 0
            var minRow = down
            var maxRow = 0
            for tile in tiles {
                let col = tile % across
                let row = tile / across
                if col < minCol { minCol = col }
                if col > maxCol { maxCol = col }
                if row < minRow { minRow = row }
                if row > maxRow { maxRow = row }
            }
            return (
                (minCol * Self.side)..<min(width, (maxCol + 1) * Self.side),
                (minRow * Self.side)..<min(height, (maxRow + 1) * Self.side)
            )
        }
    }
}
