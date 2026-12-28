//  🖥️ TUI — A Terminal UI framework for Swift
//  DerivedImages.swift
//
//  Copies of the pictures TUI has put in the terminal, changed for what lies
//  over them — frosted under glass, faded, veiled — transmitted once each, so
//  the cells under a translucent layer can draw a picture the layer has
//  already been applied to (`Terminal graphics protocols.md` §14).
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIStyling

/// How a derived copy differs from its picture: blurred or not, then mixed
/// toward one colour after another, or recoloured as a colour effect
/// recolours cells.
///
/// Each mix's amount is in 64ths, so a layer whose alpha moves — a fade, a
/// breath — asks for at most 65 copies rather than one a frame (and the store
/// keeps only a few of those, ``DerivedImages/limit``). Mixes chain because
/// layers stack: a faded picture behind a sheet is a fade and then a veil, a
/// copy of a copy, made from the picture itself.
package struct ImageTransform: Hashable, Sendable {
    /// One step of the change to each pixel's colour: a mix toward a colour,
    /// toward the pixel's own grey (``greys``), or a colour effect's
    /// recolouring (``recolour``).
    package struct Mix: Hashable, Sendable {
        /// The colour mixed in, as 0xRRGGBB.
        package var toward: UInt32
        /// How much of it is mixed in, in 64ths.
        package var amount: UInt8
        /// Whether the mix is in linear light, as `Color.compositing(_:over:)`
        /// mixes — the modal veil's — rather than in encoded sRGB, as
        /// `Color.opacity(_:over:)` and every fade do.
        package var linearLight: Bool
        /// Whether each pixel is mixed toward its own grey
        /// (`Color.saturated(red:green:blue:keeping:)`) instead of toward
        /// `toward`, which is then unused: the colour the modal veil takes out.
        package var greys = false
        /// The colour effect each pixel is recoloured by instead of mixed,
        /// where there is one: `toward`, `amount` and `greys` are then unused.
        package var recolour: Recolour?
    }

    /// Whether the copy is blurred over about a cell, as a material frosts.
    package var blurs: Bool
    /// The mixes, in order, after the blur.
    package var mixes: [Mix]

    /// A transform mixing `colour` in by `fraction`, quantised to 64ths;
    /// blurred where `blurs`, and mixed in linear light where `linearLight`.
    package init(
        blurs: Bool, toward colour: (red: UInt8, green: UInt8, blue: UInt8), fraction: Double, linearLight: Bool = false
    ) {
        self.blurs = blurs
        let amount = UInt8.clampedByte(min(1, max(0, fraction)) * 64)
        let toward = UInt32(colour.red) << 16 | UInt32(colour.green) << 8 | UInt32(colour.blue)
        mixes = amount > 0 ? [Mix(toward: toward, amount: amount, linearLight: linearLight)] : []
    }

    /// A transform taking `fraction` of each pixel's colour out, toward the
    /// grey it reads as, quantised to 64ths.
    package init(greying fraction: Double) {
        blurs = false
        let amount = UInt8.clampedByte(min(1, max(0, fraction)) * 64)
        mixes = amount > 0 ? [Mix(toward: 0, amount: amount, linearLight: false, greys: true)] : []
    }

    /// A transform recolouring each pixel by `recolour`.
    package init(recolouring recolour: Recolour) {
        blurs = false
        mixes = [Mix(toward: 0, amount: 64, linearLight: false, recolour: recolour)]
    }

    /// Whether the copy would be the picture itself.
    package var isIdentity: Bool { !blurs && mixes.isEmpty }

    /// This transform, then `next`: blurred if either blurs, and mixed by this
    /// one's mixes and then by `next`'s.
    package func followed(by next: Self) -> Self {
        var both = self
        both.blurs = blurs || next.blurs
        both.mixes += next.mixes
        return both
    }
}

// Measured 2026-10-26, `frost_over_image_card.py --derived-pixels 1`.
/// The derived copies of the store's pictures, and the small copy of each
/// picture they are made from.
///
/// **Small, on purpose.** A copy that is blurred or tinted has nothing a
/// terminal's own scaling loses, and both Ghostty and iTerm2 scale a copy at
/// one pixel a cell as smoothly as one at full resolution (measured). So each
/// picture keeps
/// ``pixelsAcross`` × ``pixelsDown`` pixels a cell — a few kilobytes — and a
/// derived copy costs as much to transmit.
struct DerivedImages {
    /// Pixels kept across one cell of a picture.
    static let pixelsAcross = 2
    /// Pixels kept down one cell: a cell is about twice as tall as wide, so
    /// these are square.
    static let pixelsDown = 4
    /// The derived copies kept of one picture. Past it, the one least lately
    /// asked for goes, unless the frame being built or the one before it asked
    /// for it: a picture that needs more than these in one frame, a gradient
    /// laid over it, keeps them all, the ones past the limit as small copies
    /// (``make(of:by:as:inFrame:)``).
    static let limit = 8

    /// The most bytes of a picture's own pixels kept to make its unblurred
    /// copies from (a fade, a veil), whose detail a small copy loses: a
    /// photograph a screen wide. A larger picture's copies are made from its
    /// small copy, soft rather than unbounded.
    ///
    /// Not a limit on a host that ignores a source rectangle, where a partly
    /// covered picture is drawn from these pixels (``cropped(_:x:y:width:height:sent:)``),
    /// and a limit would make a large one soft only there.
    static let fullPixelLimit = 4 << 20

    /// The most bytes a picture may have and be held as it is until its small
    /// copy is asked for: a tile of a larger picture
    /// (`TerminalImageStore.tiledRows`), whose pixels the store holds anyway
    /// to know the tile by. A larger one's small copy is made at once, so its
    /// own pixels can go.
    private static let heldPixelLimit = 1 << 18

    /// A picture's small copy, as RGBA bytes, made when it's first asked for.
    ///
    /// Most pictures never have a copy, and a game's board is strips or tiles
    /// sent again as it moves: making a small copy of each was 5% of fun's
    /// Lightfoot, and nothing faded or frosted one of them. Eagerly downsampled
    /// only when neither the caller (`TileSignature`) nor ``Source/full`` holds
    /// the original pixels and the buffer exceeds ``heldPixelLimit``.
    private final class SmallCopy {
        private var original: (bytes: [UInt8], format: KittyGraphics.PixelFormat, width: Int, height: Int)?
        private let size: (width: Int, height: Int)
        private var made: [UInt8] = []

        var isMade: Bool { original == nil }

        init(
            of pixels: (bytes: [UInt8], format: KittyGraphics.PixelFormat, width: Int, height: Int),
            size: (width: Int, height: Int),
            eager: Bool
        ) {
            original = pixels
            self.size = size
            if eager { _ = self.pixels }
        }

        var pixels: [UInt8] {
            if let original {
                made = DerivedImages.downsampled(original, to: size)
                self.original = nil
            }
            return made
        }
    }

    /// A picture's full-resolution RGBA pixels, widened lazily from the sent
    /// bytes only when an unblurred copy, crop, or backdrop cell asks for them.
    /// Until then, an opaque RGB picture shares the sent buffer with zero extra
    /// allocation and zero widening walk on every tile edit.
    private final class FullCopy {
        let width: Int
        let height: Int
        private var original: (bytes: [UInt8], format: KittyGraphics.PixelFormat)?
        private var widened: [UInt8] = []

        init(of pixels: (bytes: [UInt8], format: KittyGraphics.PixelFormat, width: Int, height: Int)) {
            width = pixels.width
            height = pixels.height
            if pixels.format.stride == 4 {
                widened = pixels.bytes
            } else {
                original = (pixels.bytes, pixels.format)
            }
        }

        var rgba: (bytes: [UInt8], width: Int, height: Int) {
            if let original {
                widened = DerivedImages.rgba((original.bytes, original.format, width, height))
                self.original = nil
            }
            return (widened, width, height)
        }
    }

    /// A picture's small copy, and its derived copies.
    private struct Source {
        let columns: Int
        let rows: Int
        /// Its small copy's pixels a cell: ``DerivedImages/pixelsAcross`` ×
        /// ``DerivedImages/pixelsDown``, or a frost backdrop's own
        /// (`MaterialFrostResolution`).
        var across = DerivedImages.pixelsAcross
        var down = DerivedImages.pixelsDown
        let small: SmallCopy
        var pixels: [UInt8] { small.pixels }
        /// The picture's own pixels, widened lazily to RGBA when asked, where
        /// they fit ``DerivedImages/fullPixelLimit``.
        var full: FullCopy?
        var copies: [ImageTransform: Copy] = [:]
        /// The transforms in the order they were made, oldest first.
        var order: [ImageTransform] = []

        var width: Int { columns * across }
        var height: Int { rows * down }
    }

    /// One derived copy in the terminal.
    private struct Copy {
        let id: KittyGraphics.ImageID
        /// The frame that last asked for it, as the store counts them
        /// (`TerminalImageStore.takeDeletes()` ends one).
        var frame: Int
        let pixels: [UInt8]
        /// The size it was sent at: the small copy's, or the picture's own
        /// where an unblurred copy was made from its kept pixels.
        let sentWidth: Int
        let sentHeight: Int
    }

    private var sources: [KittyGraphics.ImageID: Source] = [:]
    /// Each derived copy's picture and transform, by the copy's id: so a copy
    /// can be copied again — a fade under a veil — from the picture itself.
    private var origins: [KittyGraphics.ImageID: (source: KittyGraphics.ImageID, transform: ImageTransform)] = [:]

    /// Whether `id` is a derived copy's, for the store's id search to skip.
    func isCopy(_ id: KittyGraphics.ImageID) -> Bool { origins[id] != nil }

    /// The picture copy `id` was made from, and how.
    func origin(of id: KittyGraphics.ImageID) -> (source: KittyGraphics.ImageID, transform: ImageTransform)? {
        origins[id]
    }

    /// Whether picture `id`'s small copy has already been downsampled (for tests).
    func hasMadeSmallCopy(of id: KittyGraphics.ImageID) -> Bool {
        sources[id]?.small.isMade ?? false
    }

    // MARK: - Pictures

    /// Keeps a small copy of picture `id`, from the pixels it was transmitted
    /// with, to derive copies of it from: `pixelsPerCell` a cell, by default
    /// ``pixelsAcross`` × ``pixelsDown``.
    mutating func remember(
        _ id: KittyGraphics.ImageID, columns: Int, rows: Int,
        pixels: (bytes: [UInt8], format: KittyGraphics.PixelFormat, width: Int, height: Int),
        pixelsPerCell: (across: Int, down: Int) = (Self.pixelsAcross, Self.pixelsDown),
        keepsOwnPixels: Bool = true,
        pixelsHeldByCaller: Bool = false
    ) {
        let keepsFull =
            keepsOwnPixels
            && (pixels.width * pixels.height * 4 <= Self.fullPixelLimit || !KittyGraphics.classicPlacementsCrop)
        let eager = !pixelsHeldByCaller && !keepsFull && pixels.bytes.count > Self.heldPixelLimit
        var source = Source(
            columns: columns, rows: rows, across: pixelsPerCell.across, down: pixelsPerCell.down,
            small: SmallCopy(
                of: pixels, size: (columns * pixelsPerCell.across, rows * pixelsPerCell.down), eager: eager))
        if keepsFull {
            source.full = FullCopy(of: pixels)
        }
        sources[id] = source
    }

    /// `pixels` as RGBA: as they are, or opaque where they had no alpha.
    static func rgba(_ pixels: (bytes: [UInt8], format: KittyGraphics.PixelFormat, width: Int, height: Int)) -> [UInt8] {
        guard pixels.format.stride == 3 else { return pixels.bytes }
        // Profiled (fun's Toadie in pixels, every tile of a moving board sent each frame): an array literal a pixel
        // here, 4,352 allocations a tile, was a fifth of the app's time.
        let count = min(pixels.bytes.count / 3, max(0, pixels.width * pixels.height))
        return unsafe [UInt8](unsafeUninitializedCapacity: count * 4) { out, written in
            pixels.bytes.withUnsafeBufferPointer { rgb in
                for pixel in 0..<count {
                    unsafe out[pixel * 4] = unsafe rgb[pixel * 3]
                    unsafe out[pixel * 4 + 1] = unsafe rgb[pixel * 3 + 1]
                    unsafe out[pixel * 4 + 2] = unsafe rgb[pixel * 3 + 2]
                    unsafe out[pixel * 4 + 3] = 255
                }
            }
            written = count * 4
        }
    }

    /// Forgets picture `id` and every copy derived from it, returning the
    /// copies' ids for the store to delete from the terminal.
    @discardableResult
    mutating func forget(_ id: KittyGraphics.ImageID) -> [KittyGraphics.ImageID] {
        guard let source = sources.removeValue(forKey: id) else { return [] }
        let gone = source.copies.values.map(\.id)
        for copy in gone { origins.removeValue(forKey: copy) }
        return gone
    }

    /// Fits picture `id`'s small copy to a new box, `columns` × `rows`, and
    /// drops its copies, which were placed in the old one.
    mutating func resize(_ id: KittyGraphics.ImageID, columns: Int, rows: Int) {
        guard let source = sources[id] else { return }
        for copy in source.copies.values { origins.removeValue(forKey: copy.id) }
        var resized = Source(
            columns: columns, rows: rows, across: source.across, down: source.down,
            small: SmallCopy(
                of: (source.pixels, .rgba, source.width, source.height),
                size: (columns * source.across, rows * source.down),
                eager: false))
        // The same picture in a new box: its own pixels still are its pixels.
        resized.full = source.full
        sources[id] = resized
    }

    /// The ids of picture `id`'s copies.
    func copyIDs(of id: KittyGraphics.ImageID) -> [KittyGraphics.ImageID] {
        sources[id]?.copies.values.map(\.id).sorted() ?? []
    }

    // MARK: - Copies

    /// The id of the copy of picture `id` changed by `transform`, if the
    /// terminal has it — moved to the back of the line ``make(of:by:as:inFrame:)``
    /// pushes the oldest out of, so a copy in use every frame is not the one
    /// another's making deletes, and noted as asked for in `frame`.
    mutating func existingCopy(
        of id: KittyGraphics.ImageID, by transform: ImageTransform, inFrame frame: Int
    ) -> KittyGraphics.ImageID? {
        guard let copy = sources[id]?.copies[transform] else { return nil }
        if copy.frame != frame { sources[id]?.copies[transform]?.frame = frame }
        if sources[id]?.order.last != transform {
            sources[id]?.order.removeAll { $0 == transform }
            sources[id]?.order.append(transform)
        }
        return copy.id
    }

    /// Makes the copy of picture `id` changed by `transform`, under `copyID`,
    /// for `frame`, and returns the escapes that put it in the terminal, and
    /// the ids of the copies making it pushed out, if it did. `nil` where the
    /// picture is unknown.
    ///
    /// The pushed-out copies are the caller's to delete, after the frame's
    /// cells (`TerminalImageStore.takeDeletes()`): a cell may still name one
    /// until they are written. They are the ones least lately asked for, as
    /// many as bring the picture back within ``limit``, but never one that
    /// `frame` or the frame before it asked for. A copy this frame asked for
    /// is named by cells the frame has already built, and pushing it out left
    /// them drawing nothing: a gradient over a picture is a copy for each of
    /// its rows. One the frame before asked for is most likely about to be
    /// asked for again, and pushed out now it would be made and sent again.
    /// So where every copy is one of those, none goes, and the picture holds
    /// more than ``limit`` until a frame that no longer asks for them makes
    /// another.
    ///
    /// A copy made past the limit is made from the small copy, soft rather
    /// than sharp: each of a picture's own-size copies can be megabytes
    /// (``fullPixelLimit``), and a frame may ask for one a cell.
    ///
    /// The id is the caller's, claimed before this is called: the store's
    /// search for a free id reads ``ids``, and reading them from inside a
    /// mutation of this value is an overlapping access.
    mutating func make(
        of id: KittyGraphics.ImageID, by transform: ImageTransform, as copyID: KittyGraphics.ImageID,
        inFrame frame: Int
    ) -> (escapes: String, evicted: [KittyGraphics.ImageID])? {
        guard var source = sources[id] else { return nil }
        var escapes = ""
        var evicted: [KittyGraphics.ImageID] = []
        while source.order.count >= Self.limit,
            let place = source.order.firstIndex(where: { (source.copies[$0]?.frame ?? frame) < frame - 1 })
        {
            let oldest = source.order.remove(at: place)
            if let gone = source.copies.removeValue(forKey: oldest) {
                origins.removeValue(forKey: gone.id)
                evicted.append(gone.id)
            }
        }
        // Past the limit still: every copy kept is one a frame's cells may name.
        let keepsDetail = source.order.count < Self.limit
        let pixels = Self.applying(
            transform, to: source.pixels, width: source.width, height: source.height,
            pixelsPerCell: (source.across, source.down))
        // An unblurred copy keeps the picture's detail, from its own pixels where
        // they were kept; a blurred one has none to keep, and the small copy is it.
        let sent: (width: Int, height: Int)
        // Sixel has no images to hold, so only the size is of use: `cropped` changes
        // the pixels of what it cuts.
        let sendsNothing = KittyGraphics.drawsPicturesBySixel
        if !transform.blurs, keepsDetail, let full = source.full?.rgba {
            if !sendsNothing {
                escapes += KittyGraphics.transmit(
                    pixels: Self.applying(transform, to: full.bytes, width: full.width, height: full.height),
                    format: .rgba, width: full.width, height: full.height, id: copyID,
                    compressed: KittyGraphics.isCompressionSupported)
            }
            sent = (full.width, full.height)
        } else {
            if !sendsNothing {
                escapes += KittyGraphics.transmit(
                    pixels: pixels, format: .rgba, width: source.width, height: source.height, id: copyID,
                    compressed: KittyGraphics.isCompressionSupported)
            }
            sent = (source.width, source.height)
        }
        escapes += KittyGraphics.placement(id: copyID, columns: source.columns, rows: source.rows)
        source.copies[transform] = Copy(
            id: copyID, frame: frame, pixels: pixels, sentWidth: sent.width, sentHeight: sent.height)
        source.order.append(transform)
        origins[copyID] = (id, transform)
        sources[id] = source
        return (escapes, evicted)
    }

    /// The box copy `copyID` is placed in, in cells: its picture's.
    func box(ofCopy copyID: KittyGraphics.ImageID) -> (columns: Int, rows: Int)? {
        guard let origin = origins[copyID], let source = sources[origin.source] else { return nil }
        return (source.columns, source.rows)
    }

    /// The size copy `copyID` was sent at.
    func sentSize(ofCopy copyID: KittyGraphics.ImageID) -> (width: Int, height: Int)? {
        guard let origin = origins[copyID], let copy = sources[origin.source]?.copies[origin.transform] else {
            return nil
        }
        return (copy.sentWidth, copy.sentHeight)
    }

    /// The rectangle of copy `copyID`'s pixels, as it was sent, that its cell
    /// (`column`, `row`) draws: what a classic placement crops it to, to lay
    /// that cell of it under a glyph (`PictureUnderTextMarker`). Edges at
    /// `column × width / columns`, rounded down, so a cell's right edge is the
    /// next one's left and a run's rectangles tile. `nil` for an unknown copy
    /// or a cell outside it.
    func pixelRect(
        ofCopy copyID: KittyGraphics.ImageID, column: Int, row: Int
    ) -> (x: Int, y: Int, width: Int, height: Int)? {
        guard let origin = origins[copyID], let source = sources[origin.source],
            let copy = source.copies[origin.transform],
            (0..<source.columns).contains(column), (0..<source.rows).contains(row)
        else { return nil }
        let left = column * copy.sentWidth / source.columns
        let right = (column + 1) * copy.sentWidth / source.columns
        let top = row * copy.sentHeight / source.rows
        let bottom = (row + 1) * copy.sentHeight / source.rows
        guard right > left, bottom > top else { return nil }
        return (left, top, right - left, bottom - top)
    }

    /// The rectangle of image `id` — a picture, or a copy of one — that its pixels
    /// as `sent` count `x`, `y`, `width` and `height` across, as RGBA, from the
    /// finest pixels kept: what a host that ignores a source rectangle is sent
    /// instead of it (``CroppedImages``). `nil` for an unknown image.
    ///
    /// A picture's own pixels where they were kept, a copy's changed as its
    /// picture's were, and otherwise the small copy, at its fewer pixels.
    func cropped(
        _ id: KittyGraphics.ImageID, x: Int, y: Int, width: Int, height: Int, sent: (width: Int, height: Int)
    ) -> (bytes: [UInt8], width: Int, height: Int)? {
        func cut(_ image: (bytes: [UInt8], width: Int, height: Int)) -> (bytes: [UInt8], width: Int, height: Int)? {
            Self.cutting(image, x: x, y: y, width: width, height: height, sent: sent)
        }
        if let source = sources[id] {
            return cut(source.full?.rgba ?? (source.pixels, source.width, source.height))
        }
        guard let origin = origins[id], let source = sources[origin.source],
            let copy = source.copies[origin.transform]
        else { return nil }
        // As ``make(of:by:as:inFrame:)`` chose, or finer than it sent where it made
        // the copy small: an unblurred copy changes each pixel alone, so changing
        // only the pixels cut is the same as cutting the changed ones.
        if !origin.transform.blurs, let full = source.full?.rgba, let part = cut(full) {
            let changed = Self.applying(origin.transform, to: part.bytes, width: part.width, height: part.height)
            return (changed, part.width, part.height)
        }
        return cut((copy.pixels, source.width, source.height))
    }

    /// The rectangle of `image` that pixels as `sent` count `x`, `y`, `width` and
    /// `height` across: edges at `x × image.width / sent.width`, rounded down, so a
    /// rectangle's right edge is the next one's left, and a pixel at least each way.
    /// `nil` where it falls outside.
    static func cutting(
        _ image: (bytes: [UInt8], width: Int, height: Int), x: Int, y: Int, width: Int, height: Int,
        sent: (width: Int, height: Int)
    ) -> (bytes: [UInt8], width: Int, height: Int)? {
        guard sent.width > 0, sent.height > 0, image.width > 0, image.height > 0, x >= 0, y >= 0,
            image.bytes.count >= image.width * image.height * 4
        else { return nil }
        let left = x * image.width / sent.width
        let top = y * image.height / sent.height
        let right = max(left + 1, (x + width) * image.width / sent.width)
        let bottom = max(top + 1, (y + height) * image.height / sent.height)
        guard right <= image.width, bottom <= image.height else { return nil }
        let across = right - left
        var out: [UInt8] = []
        out.reserveCapacity(across * (bottom - top) * 4)
        for row in top..<bottom {
            let start = (row * image.width + left) * 4
            out += image.bytes[start..<(start + across * 4)]
        }
        return (out, across, bottom - top)
    }

    /// The average colour of cell (`column`, `row`) of picture `id` changed by
    /// `transform`: what a glyph over that cell is drawn on. `nil` where the
    /// picture or its copy is unknown — make it first (``make(of:by:as:inFrame:)``).
    /// Weighted by alpha, so that a transparent pixel lends no colour, and with
    /// the cell's own alpha: how much of what is behind it hides.
    func average(
        of id: KittyGraphics.ImageID, by transform: ImageTransform, column: Int, row: Int
    ) -> PictureAverage? {
        guard let source = sources[id], let copy = source.copies[transform],
            (0..<source.columns).contains(column), (0..<source.rows).contains(row)
        else { return nil }
        var sums = (0, 0, 0, 0)
        for y in (row * source.down)..<((row + 1) * source.down) {
            for x in (column * source.across)..<((column + 1) * source.across) {
                let at = (y * source.width + x) * 4
                let alpha = Int(copy.pixels[at + 3])
                sums.0 += Int(copy.pixels[at]) * alpha
                sums.1 += Int(copy.pixels[at + 1]) * alpha
                sums.2 += Int(copy.pixels[at + 2]) * alpha
                sums.3 += alpha
            }
        }
        let weight = max(1, sums.3)
        return PictureAverage(
            red: UInt8(sums.0 / weight), green: UInt8(sums.1 / weight), blue: UInt8(sums.2 / weight),
            alpha: UInt8(sums.3 / (source.across * source.down)))
    }

    // MARK: - Pixels

    /// `pixels` resampled to `size`, as RGBA, by the resampler every picture is
    /// (``PixelResampler``): each pixel the average of every pixel it covers,
    /// weighted by how much of each it covers and by its alpha, so a
    /// transparent pixel lends no colour; where there are fewer pixels than
    /// asked for, the one it falls in. Transparent black for a size or a
    /// picture with nothing in it.
    static func downsampled(
        _ pixels: (bytes: [UInt8], format: KittyGraphics.PixelFormat, width: Int, height: Int),
        to size: (width: Int, height: Int)
    ) -> [UInt8] {
        let count = max(0, size.width) * max(0, size.height) * 4
        let resampled = PixelResampler.resampled(
            pixels.bytes, bytesPerPixel: pixels.format.stride, width: pixels.width, height: pixels.height,
            to: size.width, size.height, enlargement: .nearest)
        return resampled.count == count ? resampled : [UInt8](repeating: 0, count: count)
    }

    /// `pixels` (RGBA, `width` × `height`, `pixelsPerCell` a cell) changed by
    /// `transform`: blurred over about a cell — a box blur run twice each way,
    /// which is close to a Gaussian — then mixed toward each of its colours in
    /// turn. Alpha is left alone, so a transparent picture stays transparent.
    static func applying(
        _ transform: ImageTransform, to pixels: [UInt8], width: Int, height: Int,
        pixelsPerCell: (across: Int, down: Int) = (pixelsAcross, pixelsDown)
    ) -> [UInt8] {
        var out = pixels
        if transform.blurs {
            for _ in 0..<2 {
                out = boxBlurred(out, width: width, height: height, radius: (max(1, pixelsPerCell.across), 0))
                out = boxBlurred(out, width: width, height: height, radius: (0, max(1, pixelsPerCell.down)))
            }
        }
        for mix in transform.mixes { apply(mix, to: &out) }
        return out
    }

    /// `pixels` (RGBA) mixed toward `mix`'s colour, or each pixel's own grey,
    /// by its amount.
    private static func apply(_ mix: ImageTransform.Mix, to out: inout [UInt8]) {
        if let recolour = mix.recolour {
            changeColours(of: &out) { red, green, blue in
                // A pixel's colour, as the effect's arithmetic takes it: not ink.
                // swiftlint:disable:next framework_colour_literal
                recolour.applied(to: .rgb(red, green, blue)).rgbComponents ?? (red, green, blue)
            }
            return
        }
        let fraction = Double(mix.amount) / 64
        if mix.greys {
            changeColours(of: &out) { red, green, blue in
                Color.saturated(red: red, green: green, blue: blue, keeping: 1 - fraction)
            }
            return
        }
        let red = mixed(toward: UInt8((mix.toward >> 16) & 0xFF), by: fraction, linearLight: mix.linearLight)
        let green = mixed(toward: UInt8((mix.toward >> 8) & 0xFF), by: fraction, linearLight: mix.linearLight)
        let blue = mixed(toward: UInt8(mix.toward & 0xFF), by: fraction, linearLight: mix.linearLight)
        for at in stride(from: 0, to: out.count, by: 4) {
            out[at] = red[Int(out[at])]
            out[at + 1] = green[Int(out[at + 1])]
            out[at + 2] = blue[Int(out[at + 2])]
        }
    }

    /// What each value of a channel is once `fraction` of `toward` is mixed into it. A mix changes a channel by
    /// that channel alone, so 256 answers do for every pixel of a picture; encoding linear light back takes a `pow`.
    private static func mixed(toward: UInt8, by fraction: Double, linearLight: Bool) -> [UInt8] {
        (0...255).map { value in
            guard linearLight else {
                return UInt8.clampedByte(Double(value) * (1 - fraction) + Double(toward) * fraction)
            }
            return Color.encodedChannel(
                Color.linearChannel(UInt8(value)) * (1 - fraction) + Color.linearChannel(toward) * fraction)
        }
    }

    /// Each pixel's colour in `out` (RGBA) changed by `change`, asked once for a run of pixels of one colour: a
    /// chart and a drawn board are mostly those.
    private static func changeColours(
        of out: inout [UInt8],
        by change: (UInt8, UInt8, UInt8) -> (red: UInt8, green: UInt8, blue: UInt8)
    ) {
        var last: (red: UInt8, green: UInt8, blue: UInt8) = (0, 0, 0)
        var changed = change(0, 0, 0)
        for at in stride(from: 0, to: out.count, by: 4) {
            let pixel = (red: out[at], green: out[at + 1], blue: out[at + 2])
            if pixel != last {
                last = pixel
                changed = change(pixel.red, pixel.green, pixel.blue)
            }
            (out[at], out[at + 1], out[at + 2]) = changed
        }
    }

    /// `pixels` (RGBA, `width` × `height`, `pixelsPerCell` a cell) blurred as a
    /// material frosts a box `reach` cells either way: a box blur run twice
    /// each way, each half the reach, which is close to a Gaussian as wide as
    /// the box (`FrameBuffer.frostBackdrop`).
    static func frosted(
        _ pixels: [UInt8], width: Int, height: Int, reach: (columns: Int, rows: Int),
        pixelsPerCell: (across: Int, down: Int) = (pixelsAcross, pixelsDown)
    ) -> [UInt8] {
        let across = max(1, (reach.columns * pixelsPerCell.across + 1) / 2)
        let down = max(1, (reach.rows * pixelsPerCell.down + 1) / 2)
        var out = pixels
        for _ in 0..<2 {
            out = boxBlurred(out, width: width, height: height, radius: (across, 0))
            out = boxBlurred(out, width: width, height: height, radius: (0, down))
        }
        return out
    }

    /// Cell (`column`, `row`) of picture `id`, or of the copy `id` names, as
    /// `across` × `down` RGBA pixels, row by row — what a frost's backdrop takes
    /// for that cell — or `nil` for an unknown image or a cell outside it.
    ///
    /// Sampled from the finest pixels kept: a picture's own where they were
    /// kept, a copy's as it was made, else the small copy; this cell's part of
    /// the whole picture resampled as ``downsampled(_:to:)`` resamples it.
    func cellPixels(
        of id: KittyGraphics.ImageID, column: Int, row: Int, across: Int = pixelsAcross, down: Int = pixelsDown
    ) -> [UInt8]? {
        let source: Source
        let image: (bytes: [UInt8], width: Int, height: Int)
        if let known = sources[id] {
            source = known
            image = known.full?.rgba ?? (known.pixels, known.width, known.height)
        } else if let origin = origins[id], let known = sources[origin.source],
            let copy = known.copies[origin.transform]
        {
            source = known
            image = (copy.pixels, known.width, known.height)
        } else {
            return nil
        }
        guard (0..<source.columns).contains(column), (0..<source.rows).contains(row), across > 0, down > 0,
            image.width > 0, image.height > 0
        else { return nil }
        // The whole image's pixel grid at `across` × `down` a cell; this cell's
        // part of it.
        let cell = PixelResampler.resampled(
            image.bytes, bytesPerPixel: 4, width: image.width, height: image.height,
            to: source.columns * across, source.rows * down,
            columns: (column * across)..<((column + 1) * across), rows: (row * down)..<((row + 1) * down),
            enlargement: .nearest)
        return cell.isEmpty ? nil : cell
    }

    /// One pass of a box blur `radius` pixels across or down, the edges held:
    /// each pixel the mean of the `2 × radius + 1` pixels around it, a pixel
    /// past an edge counting as the edge's.
    ///
    /// A running sum along each line — the window slid a pixel at a time, the
    /// pixel leaving it taken off and the one entering added — so a pixel
    /// costs the same whatever the radius, where summing each window afresh
    /// cost the radius again for every pixel. One of `radius`'s two is 0: the
    /// pass runs along the other.
    ///
    /// Each colour weighted by its alpha, so a transparent pixel, stored black,
    /// lends no colour to its neighbours: a picture with a clear surround
    /// frosted with a dark rim. An opaque picture, as nearly every photograph
    /// is, takes the plain sums, which come to the same.
    static func boxBlurred(
        _ pixels: [UInt8], width: Int, height: Int, radius: (across: Int, down: Int)
    ) -> [UInt8] {
        // The loops below index both buffers unchecked, over `width × height × 4` bytes: a caller that passes a
        // region's size with the whole picture's bytes (or the reverse) gets its bytes back, not a read past them.
        guard width > 0, height > 0, Self.holdsRGBA(pixels, width: width, height: height) else { return pixels }
        let alongRows = radius.down == 0
        let reach = alongRows ? radius.across : radius.down
        guard reach > 0 else { return pixels }
        guard stride(from: 3, to: pixels.count, by: 4).allSatisfy({ pixels[$0] == 255 }) else {
            return boxBlurredByAlpha(pixels, width: width, height: height, radius: radius)
        }
        let count = 2 * reach + 1
        // A line's length, how many lines, and the strides between pixels on one
        // and between the starts of two, in bytes.
        let (length, lines) = alongRows ? (width, height) : (height, width)
        let (step, lineStep) = alongRows ? (4, width * 4) : (width * 4, 4)
        // Every one of `lines × length × 4` bytes is written, and that is the capacity (the guard above).
        return unsafe [UInt8](unsafeUninitializedCapacity: pixels.count) { target, initialized in
            pixels.withUnsafeBufferPointer { source in
                for line in 0..<lines {
                    let base = line * lineStep
                    func at(_ index: Int) -> Int { base + min(length - 1, max(0, index)) * step }
                    var sums = (0, 0, 0, 0)
                    for index in -reach...reach {
                        let pixel = at(index)
                        unsafe sums.0 += Int(source[pixel])
                        unsafe sums.1 += Int(source[pixel + 1])
                        unsafe sums.2 += Int(source[pixel + 2])
                        unsafe sums.3 += Int(source[pixel + 3])
                    }
                    for index in 0..<length {
                        let pixel = base + index * step
                        unsafe target[pixel] = UInt8(sums.0 / count)
                        unsafe target[pixel + 1] = UInt8(sums.1 / count)
                        unsafe target[pixel + 2] = UInt8(sums.2 / count)
                        unsafe target[pixel + 3] = UInt8(sums.3 / count)
                        let leaving = at(index - reach)
                        let entering = at(index + reach + 1)
                        unsafe sums.0 += Int(source[entering]) - Int(source[leaving])
                        unsafe sums.1 += Int(source[entering + 1]) - Int(source[leaving + 1])
                        unsafe sums.2 += Int(source[entering + 2]) - Int(source[leaving + 2])
                        unsafe sums.3 += Int(source[entering + 3]) - Int(source[leaving + 3])
                    }
                }
            }
            initialized = pixels.count
        }
    }
    /// Whether `pixels` is exactly `width` × `height` RGBA pixels, both more than 0. By division, so that no
    /// size overflows.
    private static func holdsRGBA(_ pixels: [UInt8], width: Int, height: Int) -> Bool {
        pixels.count.isMultiple(of: 4) && (pixels.count / 4).isMultiple(of: width) && pixels.count / 4 / width == height
    }

    /// ``boxBlurred(_:width:height:radius:)`` for a picture with a pixel that
    /// is not opaque: the same running sums, of each colour times its alpha.
    ///
    /// Its one caller has checked that `pixels` is `width` × `height` RGBA pixels and that the radius is more
    /// than 0, which the unchecked loops below lean on.
    private static func boxBlurredByAlpha(
        _ pixels: [UInt8], width: Int, height: Int, radius: (across: Int, down: Int)
    ) -> [UInt8] {
        let alongRows = radius.down == 0
        let reach = alongRows ? radius.across : radius.down
        let (length, lines) = alongRows ? (width, height) : (height, width)
        let (step, lineStep) = alongRows ? (4, width * 4) : (width * 4, 4)
        let denom = 2 * reach + 1
        // Every one of `lines × length × 4` bytes is written, and that is the capacity (the caller's guard).
        return unsafe [UInt8](unsafeUninitializedCapacity: pixels.count) { target, initialized in
            pixels.withUnsafeBufferPointer { source in
                for line in 0..<lines {
                    let base = line * lineStep
                    var sums = (red: 0, green: 0, blue: 0, alpha: 0)
                    func count(_ index: Int, by sign: Int) {
                        let at = base + min(length - 1, max(0, index)) * step
                        let alpha = Int(unsafe source[at + 3]) * sign
                        sums.red += Int(unsafe source[at]) * alpha
                        sums.green += Int(unsafe source[at + 1]) * alpha
                        sums.blue += Int(unsafe source[at + 2]) * alpha
                        sums.alpha += alpha
                    }
                    for index in -reach...reach { count(index, by: 1) }
                    for index in 0..<length {
                        let at = base + index * step
                        let weight = max(1, sums.alpha)
                        unsafe target[at] = UInt8(sums.red / weight)
                        unsafe target[at + 1] = UInt8(sums.green / weight)
                        unsafe target[at + 2] = UInt8(sums.blue / weight)
                        unsafe target[at + 3] = UInt8(sums.alpha / denom)
                        count(index - reach, by: -1)
                        count(index + reach + 1, by: 1)
                    }
                }
            }
            initialized = pixels.count
        }
    }
}

/// The colour a cell of a picture shows on average, and how much of what is
/// behind the cell it hides.
package struct PictureAverage {
    package let red: UInt8
    package let green: UInt8
    package let blue: UInt8
    package let alpha: UInt8
}
