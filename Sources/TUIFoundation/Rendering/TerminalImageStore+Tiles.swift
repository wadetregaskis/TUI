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
import Synchronization
#if canImport(Dispatch) && !os(WASI)
    import Dispatch
#endif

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

    // Tiles were 8 x 4 cells until 2026-12-21. Ghostty 1.4.0 draws each run of cells (consecutive cells of a row, from
    // one row of one image) with a buffer and a draw call of its own, every frame, changed or not: fun's Lightfoot,
    // in 7,608 runs, left TUI at 44 frames a second and was shown at 7, half a second late. Bytes are
    // cheap beside that. See "What a picture costs Ghostty to draw" in the terminal compatibility survey, and
    // "Pictures sent as tiles.md".
    /// How many rows of cells a tile has; the last has what is left. A tile is as wide as its picture, so a row of
    /// the picture is one run of cells: a terminal may charge for each run, every frame it draws.
    static let tileRows = 4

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
        /// The pixel format transmitted for each tile (`.rgb` when opaque RGBA
        /// input was converted per strip, otherwise `payload.format`).
        let tileFormat: KittyGraphics.PixelFormat
        let tileCells: [[String]]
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
            hasher.combine(bytes.count)
            // Small tiles hash whole; large strips sample 256 evenly spaced
            // 8-byte words (plus first and last words) while `==` remains exact.
            if bytes.count <= 4_096 {
                bytes.withUnsafeBytes { unsafe hasher.combine(bytes: $0) }
            } else {
                let sampleCount = 256
                let lastWord = bytes.count - 8
                bytes.withUnsafeBytes { raw in
                    for i in 0..<sampleCount {
                        let offset = (i * lastWord) / (sampleCount - 1)
                        let word = unsafe raw.loadUnaligned(fromByteOffset: offset, as: UInt64.self)
                        hasher.combine(word)
                    }
                }
            }
            hash = hasher.finalize()
        }

        var storeBucket: Int { hash }

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.hash == rhs.hash && lhs.width == rhs.width && lhs.height == rhs.height
                && lhs.format == rhs.format && TerminalImageStore.samePixels(lhs.bytes, rhs.bytes)
        }
    }

    /// The cells of the picture `wanted` as tiles, or `nil` where it can't
    /// be tiled: it fits in one tile and hasn't changed since it was sent whole
    /// (``changesInOneTile(token:signature:columns:rows:)``), or its pixels don't
    /// divide into its cells. `payload` is the picture's pixels, made at most once.
    func tiledRows(
        token: String, signature wanted: AnyImageSignature, columns: Int, rows: Int, keepsOwnPixels: Bool,
        convertsOpaqueToRGB: Bool = false,
        payload: () -> TilePixels
    ) -> [String]? {
        if let picture = tiled[token], picture.signature == wanted, picture.columns == columns, picture.rows == rows,
            picture.tileFormat == (convertsOpaqueToRGB && picture.payload.format == .rgba ? .rgb : picture.payload.format)
        {
            return picture.cells
        }
        let maxCols = KittyGraphics.maximumCellExtent
        let bandCount = (columns + maxCols - 1) / maxCols
        guard rows > Self.tileRows || bandCount > 1
            || changesInOneTile(token: token, signature: wanted, columns: columns, rows: rows)
        else { return nil }
        let bySixel = KittyGraphics.drawsPicturesBySixel
        guard !bySixel || KittyGraphics.sixelStripRegisters != nil else { return nil }
        // Side-by-side column bands require Kitty virtual placeholders (`U=1`).
        guard bandCount == 1 || (!bySixel && !KittyGraphics.drawsPicturesByClassicPlacement) else { return nil }
        let pixels = payload()
        let stride = pixels.width * pixels.format.stride
        // Pixels that don't divide into the cells, or fewer bytes than they say: drawn whole, where the
        // transmission's own check turns a short buffer into glyphs rather than a read past its end.
        guard pixels.width > 0, pixels.height > 0,
            pixels.width.isMultiple(of: columns), pixels.height.isMultiple(of: rows),
            pixels.bytes.count >= stride * pixels.height
        else { return nil }
        // On Sixel, tile only when the whole picture fits exactly in a palette the
        // terminal has the registers for, on a 5-bit grid and with no semi-transparent
        // pixels, so adjacent strips can never disagree on quantised colours and show
        // a seam.
        if bySixel, !Self.fitsExactSixelPalette(pixels, limit: min(256, KittyGraphics.sixelStripRegisters ?? 256)) {
            return nil
        }
        let down = pixels.height / rows
        let convertsToRGB = convertsOpaqueToRGB && pixels.format == .rgba
        let wantedTileFormat: KittyGraphics.PixelFormat = convertsToRGB ? .rgb : pixels.format
        // The last frame's picture, if it was this one's size: a tile whose pixels it shares is that tile again,
        // neither sliced, hashed nor looked up. Profiled (fun's Toadie in pixels, 160 x 48 at 16 x 34-pixel cells):
        // doing that for every tile of every changed frame, unchanged tiles and all, was 40% of the app's time.
        let before = tiled[token].flatMap { picture in
            picture.columns == columns && picture.rows == rows && picture.payload.width == pixels.width
                && picture.payload.height == pixels.height && picture.payload.format == pixels.format
                && picture.tileFormat == wantedTileFormat
                ? picture : nil
        }

        let changed = changedTileSignatures(
            pixels: pixels, before: before, columns: columns, rows: rows, down: down,
            bandCount: bandCount, convertsToRGB: convertsToRGB, wantedTileFormat: wantedTileFormat)

        // The images those tiles want that the terminal already has, pinned while the picture is sent: what moves
        // down by a tile puts those pixels in a LATER tile of this same picture, which should share the image they
        // are in rather than find that the tile they left has let it go.
        var pins: [String] = []
        defer { for pin in pins { release(token: pin) } }
        for case (let index, let signature?) in changed.enumerated() {
            let pin = "\(token)#\(index)#pin"
            let stripIndex = index / bandCount
            let band = index % bandCount
            let tileCols = bandCount == 1 ? columns : min(maxCols, columns - band * maxCols)
            let slot = Slot(
                bucket: AnyHashable(signature.storeBucket), columns: tileCols,
                rows: min(Self.tileRows, rows - stripIndex * Self.tileRows))
            if hold(imageOf: AnyImageSignature(signature), in: slot, for: pin) { pins.append(pin) }
        }

        guard let assembled = assembleTileStrips(
            changed, before: before, token: token, columns: columns, rows: rows, bandCount: bandCount,
            keepsOwnPixels: keepsOwnPixels)
        else { return nil }
        let (tokens, tileCells, lines) = assembled
        // A picture drawn whole before is drawn in tiles now: let go of the whole image only now that every
        // tile is held, so a tile that failed above left it in place for the whole path to find.
        if let id = entries.removeValue(forKey: token) { letGo(of: id, by: token) }
        // Tiles the picture had and has no more: it shrank.
        if let previous = tiled[token] {
            for old in previous.tileTokens.dropFirst(tokens.count) { release(token: old) }
        }
        tiled[token] = TiledPicture(
            signature: wanted, columns: columns, rows: rows, tileTokens: tokens, cells: lines,
            payload: pixels, tileFormat: wantedTileFormat, tileCells: tileCells)
        return lines
    }

    // Profiled (fun's Toadie in pixels): checked subscripts made this 3% of the app's time, for a copy.
    /// Drops the alpha channel from RGBA `rgba` (whole, or the byte slice `range`) into a tight RGB buffer.
    ///
    /// `range` lies within `rgba`: checked here, once a call, because the copy below reads unchecked. A whole
    /// number of pixels is read (`bounds.count / 4`), so every byte of the answer is written.
    static func rgbBytes(droppingAlphaFrom rgba: [UInt8], in range: Range<Int>? = nil) -> [UInt8] {
        let bounds = range ?? 0..<rgba.count
        precondition(bounds.lowerBound >= 0 && bounds.upperBound <= rgba.count, "a slice outside the picture's bytes")
        let pixels = bounds.count / 4
        return unsafe [UInt8](unsafeUninitializedCapacity: pixels * 3) { rgb, count in
            rgba.withUnsafeBufferPointer { source in
                let start = bounds.lowerBound
                for pixel in 0..<pixels {
                    let src = start + pixel * 4
                    let dst = pixel * 3
                    unsafe rgb[dst] = unsafe source[src]
                    unsafe rgb[dst + 1] = unsafe source[src + 1]
                    unsafe rgb[dst + 2] = unsafe source[src + 2]
                }
            }
            count = pixels * 3
        }
    }

    /// Whether `pixels` has no semi-transparent pixels and at most `limit`
    /// distinct 5-bit RGB buckets (the grid `SixelEncoder.Palette` quantises on),
    /// so every strip gets an exact palette with zero colour seams between strips.
    /// Clear pixels take one more: the encoder draws them in the background.
    static func fitsExactSixelPalette(_ pixels: TilePixels, limit: Int) -> Bool {
        let stride = pixels.format.stride
        guard stride == 3 || stride == 4 else { return false }
        var seen = [UInt64](repeating: 0, count: 512)  // 32,768 bits for 32×32×32 5-bit RGB buckets
        var unique = 0
        var hasClear = false
        return pixels.bytes.withUnsafeBufferPointer { bytes in
            var offset = 0
            let count = bytes.count
            while offset + stride <= count {
                if stride == 4 {
                    let alpha = unsafe bytes[offset + 3]
                    if alpha == 0 {
                        if !hasClear {
                            hasClear = true
                            unique += 1
                            if unique > limit { return false }
                        }
                        offset += 4
                        continue
                    }
                    if alpha < 255 { return false }
                }
                let red = Int(unsafe bytes[offset] >> 3)
                let green = Int(unsafe bytes[offset + 1] >> 3)
                let blue = Int(unsafe bytes[offset + 2] >> 3)
                let key = (red << 10) | (green << 5) | blue
                let word = key >> 6
                let bit: UInt64 = 1 << UInt64(key & 63)
                if seen[word] & bit == 0 {
                    seen[word] |= bit
                    unique += 1
                    if unique > limit { return false }
                }
                offset += stride
            }
            return true
        }
    }

    /// Whether a picture that fits in one tile is one that changes where it stands: `token` drew another in the
    /// same box last, and the terminal can be sent only what differs, which takes a tile, named by its pixels
    /// (``candidateEdit(token:as:in:)``).
    ///
    /// Its first draw goes whole, as does one that never changes: two such views with one signature then share an
    /// image, and the second doesn't make its pixels to learn that.
    private func changesInOneTile(token: String, signature wanted: AnyImageSignature, columns: Int, rows: Int) -> Bool {
        guard KittyGraphics.editsPictures, !KittyGraphics.drawsPicturesByClassicPlacement else { return false }
        if let picture = tiled[token] { return picture.columns == columns && picture.rows == rows }
        guard let id = entries[token], let image = images[id] else { return false }
        return image.slot.columns == columns && image.slot.rows == rows && image.signature != wanted
    }

    /// Whether the bytes of `slice` are the same in `new` as in `old`, two pictures of the same size and format.
    private static func samePixels(in slice: Range<Int>, of new: TilePixels, and old: TilePixels) -> Bool {
        new.bytes.withUnsafeBytes { newBytes in
            old.bytes.withUnsafeBytes { oldBytes in
                guard let newStart = newBytes.baseAddress, let oldStart = oldBytes.baseAddress else { return false }
                return unsafe memcmp(newStart + slice.lowerBound, oldStart + slice.lowerBound, slice.count) == 0
            }
        }
    }

    /// Gives back the tiles of `token`'s picture, if it was drawn in tiles.
    func releaseTiles(of token: String) {
        guard let picture = tiled.removeValue(forKey: token) else { return }
        for tile in picture.tileTokens { release(token: tile) }
    }

    /// Minimum raw pixel bytes across `>= 2` compression jobs before fanning
    /// deflate + base64 encoding across worker threads.
    static let parallelCompressByteThreshold = 32_768

    /// Pixel box payload for a deferred Kitty in-place edit job.
    package struct EditJobPayload: Sendable {
        package let pixels: [UInt8]
        package let format: KittyGraphics.PixelFormat
        package let x: Int
        package let y: Int
        package let width: Int
        package let height: Int
        package let id: KittyGraphics.ImageID
    }

    /// Whole-strip payload for a deferred Kitty transmit + placement job.
    package struct TransmitJobPayload: Sendable {
        package let pixels: [UInt8]
        package let format: KittyGraphics.PixelFormat
        package let width: Int
        package let height: Int
        package let id: KittyGraphics.ImageID
        package let effort: SystemZlib.Effort
        package let placement: String
    }

    /// One pure Kitty graphics escape encoding job planned on the main actor
    /// and optionally compressed in parallel across strips.
    package enum StripEncodeJob: Sendable {
        case edit(EditJobPayload)
        case transmit(TransmitJobPayload)
        case placement(String)

        package func encode(compressed: Bool) -> String {
            switch self {
            case .edit(let job):
                return KittyGraphics.edit(
                    pixels: job.pixels, format: job.format, x: job.x, y: job.y,
                    width: job.width, height: job.height, id: job.id, compressed: compressed)
            case .transmit(let job):
                let chunk = KittyGraphics.transmit(
                    pixels: job.pixels, format: job.format, width: job.width, height: job.height,
                    id: job.id, compressed: compressed, effort: job.effort)
                return chunk.isEmpty ? "" : chunk + job.placement
            case .placement(let placement):
                return placement
            }
        }
    }

    struct StripEncodeBatch {
        var jobs: [StripEncodeJob] = []
        var compressJobCount = 0
        var totalRawBytes = 0

        mutating func append(_ job: StripEncodeJob, rawBytes: Int = 0) {
            jobs.append(job)
            if rawBytes > 0 {
                compressJobCount += 1
                totalRawBytes += rawBytes
            }
        }
    }

    /// Computes the changed tile signatures across all strips (and horizontal
    /// column bands when `bandCount > 1`), returning `nil` for unchanged tiles.
    private func changedTileSignatures(
        pixels: TilePixels, before: TiledPicture?, columns: Int, rows: Int, down: Int,
        bandCount: Int, convertsToRGB: Bool, wantedTileFormat: KittyGraphics.PixelFormat
    ) -> [TileSignature?] {
        let maxCols = KittyGraphics.maximumCellExtent
        let stride = pixels.width * pixels.format.stride
        let across = pixels.width / columns
        var changed: [TileSignature?] = []
        for top in Swift.stride(from: 0, to: rows, by: Self.tileRows) {
            let height = min(Self.tileRows, rows - top)
            if bandCount == 1 {
                let slice = (top * down * stride)..<((top + height) * down * stride)
                if let before, Self.samePixels(in: slice, of: pixels, and: before.payload),
                    entries[before.tileTokens[changed.count]] != nil
                {
                    changed.append(nil)
                    continue
                }
                let tileBytes =
                    convertsToRGB
                    ? Self.rgbBytes(droppingAlphaFrom: pixels.bytes, in: slice)
                    : Array(pixels.bytes[slice])
                changed.append(
                    TileSignature(
                        width: pixels.width, height: height * down, format: wantedTileFormat, bytes: tileBytes))
            } else {
                let yRange = (top * down)..<((top + height) * down)
                for band in 0..<bandCount {
                    let bandColStart = band * maxCols
                    let bandCols = min(maxCols, columns - bandColStart)
                    let bandPixelWidth = bandCols * across
                    let xByteOffset = bandColStart * across * pixels.format.stride
                    let bandRowBytes = bandPixelWidth * pixels.format.stride
                    if let before,
                        Self.sameBandPixels(
                            xByteOffset: xByteOffset, rowBytes: bandRowBytes, fullStride: stride, yRange: yRange,
                            of: pixels, and: before.payload),
                        entries[before.tileTokens[changed.count]] != nil
                    {
                        changed.append(nil)
                        continue
                    }
                    let tileBytes = Self.extractBandBytes(
                        from: pixels.bytes, format: pixels.format, convertsToRGB: convertsToRGB,
                        xByteOffset: xByteOffset, bandPixelWidth: bandPixelWidth, fullStride: stride, yRange: yRange)
                    changed.append(
                        TileSignature(
                            width: bandPixelWidth, height: height * down, format: wantedTileFormat, bytes: tileBytes))
                }
            }
        }
        return changed
    }

    /// Whether a horizontal band's pixels in `yRange` match between `new` and `old`.
    private static func sameBandPixels(
        xByteOffset: Int, rowBytes: Int, fullStride: Int, yRange: Range<Int>,
        of new: TilePixels, and old: TilePixels
    ) -> Bool {
        new.bytes.withUnsafeBytes { newBytes in
            old.bytes.withUnsafeBytes { oldBytes in
                guard let newStart = newBytes.baseAddress, let oldStart = oldBytes.baseAddress else { return false }
                for y in yRange {
                    let offset = y * fullStride + xByteOffset
                    if unsafe memcmp(newStart + offset, oldStart + offset, rowBytes) != 0 { return false }
                }
                return true
            }
        }
    }

    /// Extracts a horizontal band's pixel rows (optionally dropping alpha from RGBA to RGB).
    private static func extractBandBytes(
        from source: [UInt8], format: KittyGraphics.PixelFormat, convertsToRGB: Bool,
        xByteOffset: Int, bandPixelWidth: Int, fullStride: Int, yRange: Range<Int>
    ) -> [UInt8] {
        let height = yRange.count
        if convertsToRGB {
            let outCount = bandPixelWidth * height * 3
            return unsafe [UInt8](unsafeUninitializedCapacity: outCount) { dst, count in
                source.withUnsafeBufferPointer { src in
                    var write = 0
                    for y in yRange {
                        let rowStart = y * fullStride + xByteOffset
                        for x in 0..<bandPixelWidth {
                            let s = rowStart + x * 4
                            unsafe dst[write] = unsafe src[s]
                            unsafe dst[write + 1] = unsafe src[s + 1]
                            unsafe dst[write + 2] = unsafe src[s + 2]
                            write += 3
                        }
                    }
                }
                count = outCount
            }
        }
        let bandRowBytes = bandPixelWidth * format.stride
        let outCount = bandRowBytes * height
        return unsafe [UInt8](unsafeUninitializedCapacity: outCount) { dst, count in
            source.withUnsafeBytes { src in
                guard let srcBase = src.baseAddress, let dstBase = dst.baseAddress else { return }
                let dstRaw = UnsafeMutableRawPointer(dstBase)
                for (rowIdx, y) in yRange.enumerated() {
                    let srcOff = y * fullStride + xByteOffset
                    unsafe (dstRaw + rowIdx * bandRowBytes)
                        .copyMemory(from: srcBase + srcOff, byteCount: bandRowBytes)
                }
            }
            count = outCount
        }
    }

    private func assembleTileStrips(
        _ changed: [TileSignature?], before: TiledPicture?, token: String,
        columns: Int, rows: Int, bandCount: Int, keepsOwnPixels: Bool
    ) -> (tokens: [String], tileCells: [[String]], lines: [String])? {
        let maxCols = KittyGraphics.maximumCellExtent
        var lines: [String] = []
        lines.reserveCapacity(rows)
        var tokens: [String] = []
        var tileCells: [[String]] = []
        var batch = StripEncodeBatch()
        for (index, signature) in changed.enumerated() {
            let tileToken = before.map { $0.tileTokens[index] } ?? "\(token)#\(index)"
            tokens.append(tileToken)
            guard let signature else {
                let kept = before?.tileCells[index] ?? []
                tileCells.append(kept)
                if bandCount == 1 { lines += kept }
                continue
            }
            let stripIndex = index / bandCount
            let band = index % bandCount
            let stripRows = min(Self.tileRows, rows - stripIndex * Self.tileRows)
            let tileCols = bandCount == 1 ? columns : min(maxCols, columns - band * maxCols)
            guard let planned = planTileStrip(
                token: tileToken, signature: signature, wanted: AnyImageSignature(signature),
                columns: tileCols, rows: stripRows, keepsOwnPixels: keepsOwnPixels, into: &batch)
            else {
                for made in tokens { release(token: made) }
                releaseTiles(of: token)
                return nil
            }
            tileCells.append(planned)
            if bandCount == 1 { lines += planned }
        }
        if bandCount > 1 {
            let stripCount = changed.count / bandCount
            for stripIndex in 0..<stripCount {
                let stripRows = min(Self.tileRows, rows - stripIndex * Self.tileRows)
                let base = stripIndex * bandCount
                for r in 0..<stripRows {
                    var rowText = ""
                    for band in 0..<bandCount {
                        let bandRows = tileCells[base + band]
                        if r < bandRows.count { rowText += bandRows[r] }
                    }
                    lines.append(rowText)
                }
            }
        }
        guard commitStripBatch(batch, tokens: tokens, of: token) else { return nil }
        return (tokens, tileCells, lines)
    }

    private func commitStripBatch(_ batch: StripEncodeBatch, tokens: [String], of token: String) -> Bool {
        guard !batch.jobs.isEmpty else { return true }
        let encodedJobs = Self.encodeStripJobs(
            batch.jobs, compressed: KittyGraphics.isCompressionSupported,
            compressJobCount: batch.compressJobCount, totalRawBytes: batch.totalRawBytes)
        for (job, encoded) in zip(batch.jobs, encodedJobs) {
            // A host drawing by classic placements or by Sixel is sent no placement here: nothing to
            // send, not a transmission that failed.
            if case .placement = job, encoded.isEmpty { continue }
            guard !encoded.isEmpty else {
                for made in tokens { release(token: made) }
                releaseTiles(of: token)
                return false
            }
            switch job {
            case .edit: edits += encoded
            case .transmit, .placement: pending += encoded
            }
        }
        return true
    }

    /// Encodes `jobs` in parallel when multiple compressed strips exceed
    /// ``parallelCompressByteThreshold``, preserving exact job order.
    static func encodeStripJobs(
        _ jobs: [StripEncodeJob], compressed: Bool, compressJobCount: Int, totalRawBytes: Int
    ) -> [String] {
        #if canImport(Dispatch) && !os(WASI)
            if compressed, compressJobCount >= 2, totalRawBytes >= parallelCompressByteThreshold {
                let results = Mutex([String](repeating: "", count: jobs.count))
                DispatchQueue.concurrentPerform(iterations: jobs.count) { index in
                    let encoded = jobs[index].encode(compressed: true)
                    results.withLock { $0[index] = encoded }
                }
                return results.withLock { $0 }
            }
        #endif
        return jobs.map { $0.encode(compressed: compressed) }
    }
}
