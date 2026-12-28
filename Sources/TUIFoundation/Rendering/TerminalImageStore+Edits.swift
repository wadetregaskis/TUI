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
            !KittyGraphics.drawsPicturesBySixel,
            let id = entries[token], let image = images[id], isDrawnOnly(by: token, id),
            image.slot.columns == slot.columns, image.slot.rows == slot.rows,
            // Only a tile says what its image's pixels are.
            let old = image.signature.value as? TileSignature, let new = wanted.value as? TileSignature
        else { return nil }
        let boxes = Self.changes(from: old, to: new)
        guard !boxes.isEmpty else { return nil }
        if shouldDeferEditToRecurring(token: token, old: old, new: new, slot: slot, boxes: boxes) { return nil }
        var escapes = ""
        for box in boxes {
            let chunk = KittyGraphics.edit(
                pixels: box.pixels, format: new.format, x: box.x, y: box.y, width: box.width,
                height: box.height, id: id, compressed: KittyGraphics.isCompressionSupported)
            guard !chunk.isEmpty else { return nil }
            escapes += chunk
        }
        guard !escapes.isEmpty else { return nil }
        edits += escapes
        // What its copies will be made from, should it have any.
        derivedImages.remember(
            id, columns: slot.columns, rows: slot.rows, pixels: (new.bytes, new.format, new.width, new.height),
            keepsOwnPixels: keepsOwnPixels, pixelsHeldByCaller: true)
        refile(id, as: wanted, in: slot)
        return image.cells
    }

    /// Plans an in-place tile edit without encoding its pixel boxes yet,
    /// returning the reused placeholder cells and the boxes to encode in
    /// parallel by ``tiledRows`` (or `nil` if the tile must be transmitted fresh).
    func planEditedTileRows(
        token: String, as wanted: AnyImageSignature, in slot: Slot, keepsOwnPixels: Bool
    ) -> (cells: [String], id: KittyGraphics.ImageID, format: KittyGraphics.PixelFormat, boxes: [PixelBox])? {
        guard KittyGraphics.editsPictures, !KittyGraphics.drawsPicturesByClassicPlacement,
            !KittyGraphics.drawsPicturesBySixel,
            let id = entries[token], let image = images[id], isDrawnOnly(by: token, id),
            image.slot.columns == slot.columns, image.slot.rows == slot.rows,
            let old = image.signature.value as? TileSignature, let new = wanted.value as? TileSignature
        else { return nil }
        let boxes = Self.changes(from: old, to: new)
        guard !boxes.isEmpty else { return nil }
        if shouldDeferEditToRecurring(token: token, old: old, new: new, slot: slot, boxes: boxes) { return nil }
        derivedImages.remember(
            id, columns: slot.columns, rows: slot.rows,
            pixels: (new.bytes, new.format, new.width, new.height),
            keepsOwnPixels: keepsOwnPixels, pixelsHeldByCaller: true)
        refile(id, as: wanted, in: slot)
        return (image.cells, id, new.format, boxes)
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

    /// A single rectangular pixel edit extracted from a changed tile.
    typealias PixelBox = (x: Int, y: Int, width: Int, height: Int, pixels: [UInt8])

    /// Minimum unchanged gap (in raw pixel bytes) required before splitting a
    /// wide strip edit into separate Kitty edit boxes, and maximum boxes per
    /// strip before falling back to one bounding box.
    private static let splitGapByteThreshold = 4_096
    private static let splitBlockPixels = 32
    private static let maxSplitBoxes = 4

    /// One to four disjoint boxes covering every difference between `old` and
    /// `new`. When two small changes sit at opposite ends of a wide strip,
    /// splitting avoids cutting, deflating, and transmitting the unchanged
    /// pixels between them; small gaps (< 4 KB raw) are merged into one box.
    static func changes(from old: TileSignature, to new: TileSignature) -> [PixelBox] {
        let stride = new.format.stride
        let rowBytes = new.width * stride
        guard old.width == new.width, old.height == new.height, old.format == new.format, rowBytes > 0,
            new.bytes.count == rowBytes * new.height, old.bytes.count == new.bytes.count
        else { return [] }
        guard let bounds = overallBounds(old: old, new: new, rowBytes: rowBytes) else { return [] }
        let wholeX = bounds.left / stride
        let wholeWidth = (bounds.right + stride - 1) / stride - wholeX
        let wholeHeight = bounds.bottom - bounds.top
        if wholeWidth * stride * wholeHeight <= splitGapByteThreshold * 2 || wholeWidth < splitBlockPixels * 3 {
            return [extractBox(from: new, x: wholeX, y: bounds.top, width: wholeWidth, height: wholeHeight)]
        }
        let intervals = splitColumnIntervals(
            old: old, new: new, rowBytes: rowBytes, stride: stride,
            xRange: wholeX..<(wholeX + wholeWidth), yRange: bounds.top..<bounds.bottom)
        guard intervals.count > 1, intervals.count <= maxSplitBoxes else {
            return [extractBox(from: new, x: wholeX, y: bounds.top, width: wholeWidth, height: wholeHeight)]
        }
        return intervals.compactMap { interval in
            tightBox(
                old: old, new: new, rowBytes: rowBytes, stride: stride,
                xRange: interval, yRange: bounds.top..<bounds.bottom)
        }
    }

    /// The smallest box of pixels that holds every difference between two tiles, and `new`'s
    /// pixels in it; `nil` for tiles of different sizes or formats, or with no difference.
    static func change(from old: TileSignature, to new: TileSignature) -> PixelBox? {
        let stride = new.format.stride
        let rowBytes = new.width * stride
        guard old.width == new.width, old.height == new.height, old.format == new.format, rowBytes > 0,
            new.bytes.count == rowBytes * new.height, old.bytes.count == new.bytes.count,
            let bounds = overallBounds(old: old, new: new, rowBytes: rowBytes)
        else { return nil }
        let x = bounds.left / stride
        let width = (bounds.right + stride - 1) / stride - x
        return extractBox(from: new, x: x, y: bounds.top, width: width, height: bounds.bottom - bounds.top)
    }

    private static func overallBounds(
        old: TileSignature, new: TileSignature, rowBytes: Int
    ) -> (left: Int, right: Int, top: Int, bottom: Int)? {
        var left = rowBytes
        var right = 0
        var top = new.height
        var bottom = 0
        old.bytes.withUnsafeBytes { before in
            new.bytes.withUnsafeBytes { after in
                for y in 0..<new.height {
                    let range = (y * rowBytes)..<((y + 1) * rowBytes)
                    let was = unsafe UnsafeRawBufferPointer(rebasing: before[range])
                    let now = unsafe UnsafeRawBufferPointer(rebasing: after[range])
                    guard let first = unsafe firstDifference(was, now) else { continue }
                    top = min(top, y)
                    bottom = y + 1
                    left = min(left, first)
                    right = max(right, unsafe lastDifference(was, now, stoppingAt: right))
                }
            }
        }
        guard bottom > top else { return nil }
        return (left, right, top, bottom)
    }

    private static func splitColumnIntervals(
        old: TileSignature, new: TileSignature, rowBytes: Int, stride: Int,
        xRange: Range<Int>, yRange: Range<Int>
    ) -> [Range<Int>] {
        let blockCount = (xRange.count + splitBlockPixels - 1) / splitBlockPixels
        var dirty = Array(repeating: false, count: blockCount)
        old.bytes.withUnsafeBytes { before in
            new.bytes.withUnsafeBytes { after in
                for y in yRange {
                    let rowStart = y * rowBytes
                    for block in 0..<blockCount where !dirty[block] {
                        let pxStart = xRange.lowerBound + block * splitBlockPixels
                        let pxEnd = min(xRange.upperBound, pxStart + splitBlockPixels)
                        let byteRange = (rowStart + pxStart * stride)..<(rowStart + pxEnd * stride)
                        let was = unsafe UnsafeRawBufferPointer(rebasing: before[byteRange])
                        let now = unsafe UnsafeRawBufferPointer(rebasing: after[byteRange])
                        if unsafe firstDifference(was, now) != nil { dirty[block] = true }
                    }
                }
            }
        }
        var rawIntervals: [Range<Int>] = []
        var block = 0
        while block < blockCount {
            guard dirty[block] else {
                block += 1
                continue
            }
            let startBlock = block
            while block < blockCount, dirty[block] { block += 1 }
            let lower = xRange.lowerBound + startBlock * splitBlockPixels
            let upper = min(xRange.upperBound, xRange.lowerBound + block * splitBlockPixels)
            rawIntervals.append(lower..<upper)
        }
        // Merge intervals whose unchanged gap costs less than `splitGapByteThreshold` raw bytes.
        let bytesPerColumn = stride * yRange.count
        var merged: [Range<Int>] = []
        for interval in rawIntervals {
            if let last = merged.last, (interval.lowerBound - last.upperBound) * bytesPerColumn < splitGapByteThreshold {
                merged[merged.count - 1] = last.lowerBound..<interval.upperBound
            } else {
                merged.append(interval)
            }
        }
        return merged
    }

    private static func tightBox(
        old: TileSignature, new: TileSignature, rowBytes: Int, stride: Int,
        xRange: Range<Int>, yRange: Range<Int>
    ) -> PixelBox? {
        let sliceBytes = xRange.count * stride
        let baseByteOffset = xRange.lowerBound * stride
        var left = sliceBytes
        var right = 0
        var top = yRange.upperBound
        var bottom = yRange.lowerBound
        old.bytes.withUnsafeBytes { before in
            new.bytes.withUnsafeBytes { after in
                for y in yRange {
                    let start = y * rowBytes + baseByteOffset
                    let was = unsafe UnsafeRawBufferPointer(rebasing: before[start..<(start + sliceBytes)])
                    let now = unsafe UnsafeRawBufferPointer(rebasing: after[start..<(start + sliceBytes)])
                    guard let first = unsafe firstDifference(was, now) else { continue }
                    top = min(top, y)
                    bottom = y + 1
                    left = min(left, first)
                    right = max(right, unsafe lastDifference(was, now, stoppingAt: right))
                }
            }
        }
        guard bottom > top else { return nil }
        let x = xRange.lowerBound + left / stride
        let width = (right + stride - 1) / stride - left / stride
        return extractBox(from: new, x: x, y: top, width: width, height: bottom - top)
    }

    private static func extractBox(
        from new: TileSignature, x: Int, y top: Int, width: Int, height: Int
    ) -> PixelBox {
        let stride = new.format.stride
        let rowBytes = new.width * stride
        var pixels: [UInt8] = []
        pixels.reserveCapacity(width * stride * height)
        for y in top..<(top + height) {
            let start = y * rowBytes + x * stride
            pixels += new.bytes[start..<(start + width * stride)]
        }
        return (x, top, width, height, pixels)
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

    /// Exclusive byte offset past the last difference between two rows,
    /// scanning eight bytes at a time down to `floor`.
    private static func lastDifference(
        _ lhs: UnsafeRawBufferPointer, _ rhs: UnsafeRawBufferPointer, stoppingAt floor: Int
    ) -> Int {
        var last = lhs.count
        while last - 8 >= floor {
            let left = unsafe lhs.loadUnaligned(fromByteOffset: last - 8, as: UInt64.self)
            let right = unsafe rhs.loadUnaligned(fromByteOffset: last - 8, as: UInt64.self)
            if left != right { break }
            last -= 8
        }
        while last > floor, unsafe lhs[last - 1] == rhs[last - 1] { last -= 1 }
        return last
    }

    /// The edits owed to the terminal, and clears them.
    ///
    /// Written WITH the frame's cells, inside its synchronised-update hold
    /// (`RenderLoop.writeFrame`), after ``takePending()`` and before ``takeDeletes()``. An edit
    /// shows as the terminal reads it, where a new image waits for the cells that name it:
    /// ahead of the hold, a picture would change before the text around it, and one tile of it
    /// before the next.
    package func takeEdits() -> String {
        defer { edits = "" }
        return edits
    }
}
