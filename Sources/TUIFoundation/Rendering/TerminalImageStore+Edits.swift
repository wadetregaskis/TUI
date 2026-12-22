//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalImageStore+Edits.swift
//
//  A tile that changes, changed in the terminal where it stands: only the pixels that
//  differ are sent, and its cells, which name the same image, are not written again.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

// See `Documentation/Images and terminal graphics/Pictures sent as tiles.md`.
extension TerminalImageStore {
    /// The cells of `token`'s image, changed in the terminal to show `wanted`, or `nil`
    /// where it has to be sent as a new image.
    ///
    /// Everything that names an image shows the change, and everything made from it doesn't,
    /// so the image has to be one that nothing but `token`'s own cells has to do with
    /// (``isDrawnOnly(by:_:)``). It is filed under its new pixels here, in the same step: the
    /// next to ask for them shares it, and the next to ask for the old ones doesn't.
    ///
    /// Ask ``sharedImage(of:in:)`` first: an image of `wanted` the terminal already has costs
    /// nothing at all.
    func editedRows(
        token: String, as wanted: AnyImageSignature, in slot: Slot, keepsOwnPixels: Bool
    ) -> [String]? {
        guard KittyGraphics.editsPictures, !KittyGraphics.drawsPicturesByClassicPlacement,
            let id = entries[token], let image = images[id], isDrawnOnly(by: token, id),
            image.slot.columns == slot.columns, image.slot.rows == slot.rows,
            // Only a tile says what its image's pixels are.
            let old = image.signature.value as? TileSignature, let new = wanted.value as? TileSignature,
            let change = Self.change(from: old, to: new)
        else { return nil }
        let escapes = KittyGraphics.edit(
            pixels: change.pixels, format: new.format, x: change.x, y: change.y, width: change.width,
            height: change.height, id: id, compressed: KittyGraphics.isCompressionSupported)
        guard !escapes.isEmpty else { return nil }
        edits += escapes
        // What its copies will be made from, should it have any.
        derivedImages.remember(
            id, columns: slot.columns, rows: slot.rows, pixels: (new.bytes, new.format, new.width, new.height),
            keepsOwnPixels: keepsOwnPixels)
        refile(id, as: wanted, in: slot)
        return image.cells
    }

    /// Whether the cells `token` draws are all that image `id` has to do with, on screen or
    /// in the store. Not so of one that:
    ///
    /// - another view or tile draws, or that is held or pinned for one;
    /// - has copies (a tint, a frost), or was drawn from in another way: what was made of it
    ///   is of its old pixels, and rows kept from an earlier frame may name that. A new image
    ///   changes the cells, so nothing kept by them is used again;
    /// - is placed a second time, scaled;
    /// - the terminal plays;
    /// - the terminal hasn't been sent yet.
    private func isDrawnOnly(by token: String, _ id: KittyGraphics.ImageID) -> Bool {
        images[id]?.holders == [token] && !drawnFrom.contains(id) && derivedImages.copyIDs(of: id).isEmpty
            && scaledBoxes[id] == nil && played[id] == nil && !unsent.contains(id)
    }

    /// The smallest box of pixels that holds every difference between two tiles, and `new`'s
    /// pixels in it; `nil` for tiles of different sizes or formats, or with no difference.
    static func change(
        from old: TileSignature, to new: TileSignature
    ) -> (x: Int, y: Int, width: Int, height: Int, pixels: [UInt8])? {
        let stride = new.format.stride
        let row = new.width * stride
        guard old.width == new.width, old.height == new.height, old.format == new.format, row > 0,
            new.bytes.count == row * new.height, old.bytes.count == new.bytes.count
        else { return nil }
        // Bytes from a row's start, until the pixels are cut.
        var left = row
        var right = 0
        var top = new.height
        var bottom = 0
        old.bytes.withUnsafeBytes { before in
            new.bytes.withUnsafeBytes { after in
                for y in 0..<new.height {
                    let range = (y * row)..<((y + 1) * row)
                    let was = unsafe UnsafeRawBufferPointer(rebasing: before[range])
                    let now = unsafe UnsafeRawBufferPointer(rebasing: after[range])
                    guard let first = unsafe firstDifference(was, now) else { continue }
                    top = min(top, y)
                    bottom = y + 1
                    left = min(left, first)
                    // Only what is right of the box so far can widen it.
                    var last = row
                    while last > right, unsafe was[last - 1] == now[last - 1] { last -= 1 }
                    right = max(right, last)
                }
            }
        }
        guard bottom > top else { return nil }
        let x = left / stride
        let width = (right + stride - 1) / stride - x
        var pixels: [UInt8] = []
        pixels.reserveCapacity(width * stride * (bottom - top))
        for y in top..<bottom {
            let start = y * row + x * stride
            pixels += new.bytes[start..<(start + width * stride)]
        }
        return (x, top, width, bottom - top, pixels)
    }

    /// Where two rows of the same length first differ, eight bytes at a time.
    private static func firstDifference(_ lhs: UnsafeRawBufferPointer, _ rhs: UnsafeRawBufferPointer) -> Int? {
        var index = 0
        while index + 8 <= lhs.count {
            let left = unsafe lhs.loadUnaligned(fromByteOffset: index, as: UInt64.self)
            let right = unsafe rhs.loadUnaligned(fromByteOffset: index, as: UInt64.self)
            if left != right { break }
            index += 8
        }
        while index < lhs.count {
            if unsafe lhs[index] != rhs[index] { return index }
            index += 1
        }
        return nil
    }

    /// The edits owed to the terminal, and clears them.
    ///
    /// Written WITH the frame's cells, inside its synchronized-update hold
    /// (`RenderLoop.writeFrame`), after ``takePending()`` and before ``takeDeletes()``. An edit
    /// shows as the terminal reads it, where a new image waits for the cells that name it:
    /// ahead of the hold, a picture would change before the text around it, and one tile of it
    /// before the next.
    package func takeEdits() -> String {
        defer { edits = "" }
        return edits
    }
}
