//  🖥️ TUI — A Terminal UI framework for Swift
//  TerminalImageStore.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

// MARK: - Any signature at all

/// A signature the store can compare without knowing what it signs.
///
/// A picture's signature (``TerminalImageSignature``) and a gradient's
/// (`GradientImageSignature`) have nothing in common but the one thing the
/// store needs — equality — so the store holds this and asks that. Erasing
/// the type here, rather than making the store generic or the signatures an
/// enum, keeps each caller's signature its own ordinary struct: every field
/// that decides a picture is still a typed, `Equatable` field on a type that
/// says what it is for.
///
/// `@usableFromInline`, with its fields, and its initialiser `@inlinable`:
/// ``TerminalImageStore/placeholderRows(token:signature:columns:rows:pixels:)``
/// erases its caller's signature into one of these in the caller's module,
/// where the signature's type is known (see that method), and no module but
/// this one can name it.
@usableFromInline
struct AnyImageSignature: Equatable {
    @usableFromInline let value: Any
    @usableFromInline let equals: (Any) -> Bool

    @inlinable
    init<S: Equatable>(_ value: S) {
        self.value = value
        self.equals = { ($0 as? S) == value }
    }

    @usableFromInline
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.equals(rhs.value) }
}

// MARK: - Where the store files a signature

/// A signature the store can file, so that finding a picture among many does
/// not mean comparing it against every picture the terminal holds.
///
/// Not a hash of the whole signature. Most of what decides a picture (a paint,
/// a configuration, a colour mode) is `Equatable` and not `Hashable`, and
/// making it hashable would add a conformance to about ten public types for
/// one internal lookup. ``storeBucket`` is a cheap projection of some of the fields
/// `==` compares instead. The store files each image under its bucket and its
/// cell box, and compares a request only against the images filed there.
///
/// The one rule: **two signatures that compare equal give equal buckets.**
/// Break it and a view asking for a picture the terminal already holds looks
/// in the wrong place, transmits a second copy, and shares nothing. Built from
/// fields that `==` compares with their own synthesised equality, it holds by
/// construction. A field left out only makes a bucket hold more pictures, and
/// a bucket every picture shares makes each lookup a search of them all.
///
/// `@usableFromInline` for the same reason as ``AnyImageSignature``: the
/// inlinable `placeholderRows` is generic over it.
@usableFromInline
package protocol ImageStoreSignature: Equatable {
    associatedtype StoreBucket: Hashable
    /// Some of the fields `==` compares, as a key the store can hash.
    var storeBucket: StoreBucket { get }
}

// MARK: - The images this app has put in the terminal

// Until 2026-10-27 the old image was deleted first and the new one sent on the same id.
/// Owns every image TUI has transmitted to the terminal, and is the only
/// thing that deletes one.
///
/// A Kitty image is **retained**: it is transmitted once, given an id, and
/// then drawn as many times as you like by writing cells that name that id.
/// That is what makes the feature affordable — a picture costs its bytes once
/// rather than once a frame — and it is also the catch, because those bytes
/// now live in the terminal and nothing in the terminal will ever free them.
/// A view that renders an image and goes away has leaked until this store
/// deletes it.
///
/// So there is exactly one owner, keyed by the view's identity path, and it
/// answers three questions:
///
/// - **What do I draw?** ``placeholderRows(token:signature:columns:rows:pixels:)``
///   returns the cells — transmitting first if this is a picture the terminal
///   does not have, and sending a placement alone if it is one it does at a
///   size it was not told about.
/// - **What do I still owe the terminal?** ``takePending()`` hands back the
///   escapes that have to reach it before the frame those cells are in,
///   ``takeEdits()`` the changes to pictures it already shows, which go with
///   the cells, and ``takeDeletes()`` the deletes that go after them.
/// - **What can go?** ``release(token:)``, from the view's disappear handler.
///
/// ## One picture, many views
///
/// Two views asking for the same picture in the same box get the same image:
/// the store transmits once and hands both the same cells, and the terminal
/// keeps the bytes until the LAST of them lets go. A list of one icon, or a
/// column of progress bars sharing one gradient, costs one transmission
/// rather than one per row. Sharing is by content — a signature and a cell
/// box that compare equal — so it never depends on which view asked first,
/// and a view that moves on to a different picture leaves the shared one for
/// the others rather than deleting it under them. Finding the image to share
/// does not compare the request against every image the terminal holds; see
/// ``ImageStoreSignature``.
///
/// ## Why the escapes are queued rather than written
///
/// They are produced during the render pass, by a `Renderable` that has a
/// `RenderContext` and no terminal — and must be *written* before the frame
/// that refers to them, which is a different moment. Queuing here and
/// draining at `beginFrame` is the seam. It also means a measure pass that
/// renders (a Card measuring its container, a Table probing a multi-line
/// cell) transmits nothing, because it never asks.
///
/// ## Why a picture that changes is never blank
///
/// A view that moves on to a different picture — another photo, or the same
/// one at a resolution its new box needs — gets it under a FRESH id, and its
/// old image is deleted only after the frame's cells stop naming it
/// (``takeDeletes()``, which the run loop writes inside the frame's
/// synchronised-update hold). Were the old image deleted first and the new
/// one sent on the same id, ahead of the hold, the picture would be blank
/// for as long as the new bytes took to travel — 2.5 s for a 720×550 photo
/// while a split view's divider was dragged — and then the new picture
/// would draw for a frame in the old cells, in the old layout. Instead the old
/// picture stays on screen until the cells naming the new one replace it, in
/// one held update.
///
/// ## Isolation
///
/// Not `Sendable`: it is reached from `Renderable.renderToBuffer` and from the
/// run loop, both on the main actor, one render pass at a time, and the compiler
/// keeps it there.
@usableFromInline
package final class TerminalImageStore {

    /// One image in the terminal, the cells that draw it, and who is drawing
    /// them.
    struct Image {
        let id: KittyGraphics.ImageID
        /// The picture it shows, which changes where a tile is edited in place
        /// (``candidateEdit(token:as:in:)``).
        var signature: AnyImageSignature
        /// Where the image is filed: its signature's bucket, and the cell box
        /// declared to the terminal, so a box-only change can be spotted and
        /// answered with a placement alone.
        var slot: Slot
        /// When the image was put in the terminal, counting up. Two images can
        /// hold one picture in one box (``sharedImage(of:in:)`` says how), and
        /// a view that asks for that picture then shares the older one. A
        /// shutdown deletes in this order too (``releaseAll()``).
        let arrival: Int
        /// The placeholder cells, which are a function of the id and the box.
        var cells: [String]
        /// Its size in pixels as it was sent, which a classic placement's crop
        /// is counted in (``placementRun(for:)``).
        let pixelSize: (width: Int, height: Int)
        /// The tokens currently drawing this image. Empty means nobody, and
        /// nobody means deleted — an image is never kept on the chance that
        /// someone comes back for it.
        var holders: Set<String>
    }

    /// Where an image is filed: its signature's
    /// ``ImageStoreSignature/storeBucket`` and its cell box. Two requests for
    /// one picture in one box always come to the same slot, and a slot almost
    /// always holds one image.
    struct Slot: Hashable {
        let bucket: AnyHashable
        let columns: Int
        let rows: Int
    }

    var images: [KittyGraphics.ImageID: Image] = [:]
    /// The images filed in each slot.
    private var slots: [Slot: [KittyGraphics.ImageID]] = [:]
    /// Which image each token is drawing.
    var entries: [String: KittyGraphics.ImageID] = [:]
    /// The pictures drawn as tiles, by token (``tiledRows(token:signature:columns:rows:keepsOwnPixels:payload:)``):
    /// a token here has no entry of its own, its tiles do.
    var tiled: [String: TiledPicture] = [:]
    /// The images each holding token keeps (``hold(picturesIn:for:)``): a
    /// token that draws none of them itself.
    private var holds: [String: Set<KittyGraphics.ImageID>] = [:]
    /// Per-token recurrence cache for alternating tile strips (`TerminalImageStore+Recurring.swift`).
    var recurringCache = RecurringStripCache()

    /// What a frost made of everything behind it where a picture was there
    /// (``backdrop(pixels:columns:rows:pixelsPerCell:)``), the one asked for
    /// latest last, each with the frame that last asked for it (``frame``):
    /// pictures of no view, never sent themselves, which their tinted copies
    /// are made from.
    private var backdrops: [(key: BackdropKey, id: KittyGraphics.ImageID, frame: Int)] = []

    /// A backdrop's pixels and its box, which say everything about it: a frost
    /// that makes the same one again, frame after frame, is given the same id.
    private struct BackdropKey: Hashable {
        let columns: Int
        let rows: Int
        let pixels: [UInt8]
    }

    /// How many backdrops are kept. A glass fading in makes one at each of its
    /// tints only if what is behind changes; past this, the one least lately
    /// asked for goes, with its copies, unless the frame being built or the
    /// one before it asked for it. Each pane of glass over a picture of its own
    /// has a backdrop of its own, so a frame that draws more panes than this
    /// keeps one for each: a pane's cells name its backdrop's copy, and with
    /// the backdrop gone they drew nothing.
    static let backdropLimit = 6

    /// The box each image's second placement was last given
    /// (``scaledPlaceholderRows(of:columns:rows:)``), so a size it already has
    /// is not sent again.
    ///
    /// An entry goes when its image is deleted (``retire(_:)``), as the
    /// terminal's placement goes with the image. Kept, it outlived the picture
    /// for the life of the app: one entry for every picture or copy a zoom
    /// ever scaled.
    struct ScaledPlacement: Equatable {
        let columns: Int
        let rows: Int
        let placement: UInt32
    }

    private(set) var scaledBoxes: [KittyGraphics.ImageID: [ScaledPlacement]] = [:]
    var pending = ""
    /// The pictures sent in ``pending``, which the terminal has yet to be given.
    private(set) var unsent: Set<KittyGraphics.ImageID> = []
    /// The changes owed to pictures the terminal holds (``takeEdits()``).
    var edits = ""
    /// The images something besides their own cells was made from: a copy, a frost, a scaled
    /// placement. For as long as the terminal holds them, since what was made may be kept too.
    private(set) var drawnFrom: Set<KittyGraphics.ImageID> = []
    /// The deletes owed after the frame's cells (``takeDeletes()``).
    private var deletes = ""
    /// The ids ``deletes`` names, in the order they were let go. Not handed
    /// out again until the deletes are taken: a picture sent on one before
    /// then would be deleted by them.
    private var retiring: [KittyGraphics.ImageID] = []
    /// The images the terminal holds several frames of (``PlayedPicture``).
    var played: [KittyGraphics.ImageID: PlayedPicture] = [:]
    /// Per-row cache of image IDs found on screen for `updatePlayedPictures`,
    /// avoiding re-parsing unchanged picture rows on every written frame.
    var playedRowIDsCache: [(line: String, ids: [KittyGraphics.ImageID])] = []
    /// Copies of the pictures, changed for a translucent layer over them.
    var derivedImages = DerivedImages()
    /// The frame being built, counting up: one ends where its deletes are taken
    /// (``takeDeletes()``), after its cells. A copy is noted with the frame that
    /// asked for it, and one this frame or the last asked for is not pushed out
    /// (``DerivedImages/make(of:by:as:inFrame:)``).
    private var frame = 0
    /// Current frame counter for extensions in this module.
    var currentFrame: Int { frame }
    /// Rectangles of the pictures and their copies, sent as pictures of their own
    /// to a host that ignores a source rectangle.
    private var crops = CroppedImages()
    private var nextID: KittyGraphics.ImageID = 1
    /// The next image's arrival.
    private var nextArrival = 0

    /// How many images this app currently has in the terminal. For tests and
    /// diagnostics — a number that only ever grows is the leak this type
    /// exists to prevent.
    var imageCount: Int { images.count }

    /// How many images have a scaled placement on record. For tests, as
    /// ``imageCount`` is.
    var scaledBoxCount: Int {
        scaledBoxes.values.reduce(0) { $0 + $1.count }
    }

    /// Counts every image put in the terminal or taken out of it, so the run
    /// loop can tell after a frame whether ``farewell(fitting:)`` changed
    /// without spelling it again.
    package var generation: Int { _generation }

    /// ``generation``'s storage: private, under the `package` accessor
    /// (CONTRIBUTING.md, "Crossing a module boundary").
    private var _generation = 0

    /// Counts every change to image pixels or image identities held by the store
    /// (including in-place edits and played frame advances), so layers like
    /// `SixelPictureLayer` can skip unchanged frames safely.
    package internal(set) var contentGeneration = 0

    // MARK: - Drawing

    // `_ImageCore` moved to TUIBitmaps in module split step B5c.
    /// The placeholder rows for `token`'s image, transmitting it first if the
    /// terminal does not already have exactly this picture at exactly this
    /// size.
    ///
    /// - Parameters:
    ///   - token: The owning view's identity. One image per token; a second
    ///     call with a different `signature` moves the token to the new
    ///     picture and frees the old one if nobody else is drawing it, which
    ///     is what stops a resize leaking an image a frame.
    ///   - signature: Everything that decides the picture's content — and
    ///     deliberately nothing about where it goes, so a move or a resize
    ///     that resamples to the same resolution costs a placement rather
    ///     than a re-transmission. Two tokens whose signatures compare equal
    ///     share one image.
    ///   - columns: Width of the placement, in cells.
    ///   - rows: Height of the placement, in cells.
    ///   - pixels: 8-bit pixel bytes and their format, row-major, at the
    ///     resolution the signature names. **Only evaluated when the terminal
    ///     does not already hold this picture** — it is a resample of the
    ///     decoded image and megabytes of it, and the common case by a wide
    ///     margin is that nothing has changed since last frame.
    ///   - keepsOwnPixels: Whether its own pixels are kept, where they are few
    ///     enough, for the copies made of it to have its detail
    ///     (``DerivedImages/fullPixelLimit``), or only its small copy: a playing
    ///     picture's frames have their pixels held elsewhere, and there are many.
    /// - Returns: the rows, or `nil` for a request the protocol cannot express
    ///   — at which point the caller draws the picture out of glyphs, as it
    ///   always has.
    ///
    /// Generic in name only: all it does with `Signature` is erase it, here,
    /// and hand the rest to the non-generic
    /// ``placeholderRows(token:signature:bucket:columns:rows:pixels:)``.
    /// `@inlinable`, so the erasure happens in the caller's module, specialised
    /// for its signature: a picture's (`_ImageCore`, in TUIBitmaps) runs once
    /// a frame for every image drawn with terminal
    /// graphics, and a call to a generic method in another module would run
    /// unspecialised, the erasure through the signature's metadata. The class,
    /// ``AnyImageSignature`` and ``ImageStoreSignature`` are
    /// `@usableFromInline` for it: an `@inlinable` member of a type that is
    /// only `package` is not serialised for another module to inline.
    @inlinable
    package func placeholderRows<Signature: ImageStoreSignature>(
        token: String, signature: Signature,
        columns: Int, rows: Int, keepsOwnPixels: Bool = true, tiles: Bool = false,
        convertsOpaqueToRGB: Bool = false,
        pixels: () -> (bytes: [UInt8], format: KittyGraphics.PixelFormat, width: Int, height: Int)
    ) -> [String]? {
        placeholderRows(
            token: token, signature: AnyImageSignature(signature), bucket: { AnyHashable(signature.storeBucket) },
            columns: columns, rows: rows, keepsOwnPixels: keepsOwnPixels, tiles: tiles,
            convertsOpaqueToRGB: convertsOpaqueToRGB, pixels: pixels)
    }

    /// ``placeholderRows(token:signature:columns:rows:pixels:)``, with the
    /// signature already erased (`wanted`) and the bucket it files under asked
    /// for only when the picture is not this token's already (`bucket`, the
    /// signature's ``ImageStoreSignature/storeBucket``).
    @usableFromInline
    func placeholderRows(
        token: String, signature wanted: AnyImageSignature, bucket: () -> AnyHashable,
        columns: Int, rows: Int, keepsOwnPixels: Bool, tiles: Bool = false,
        convertsOpaqueToRGB: Bool = false,
        pixels: () -> (bytes: [UInt8], format: KittyGraphics.PixelFormat, width: Int, height: Int)
    ) -> [String]? {
        guard columns > 0, rows > 0 else { return nil }

        // The pixels, made at most once, whether the picture goes as tiles or whole.
        var made: (bytes: [UInt8], format: KittyGraphics.PixelFormat, width: Int, height: Int)?
        func payload() -> (bytes: [UInt8], format: KittyGraphics.PixelFormat, width: Int, height: Int) {
            if let made { return made }
            let fresh = pixels()
            made = fresh
            return fresh
        }
        // A picture bigger than a tile, whose pixels divide into its cells, goes as tiles, each named by its
        // pixels (TerminalImageStore+Tiles.swift). On Sixel, exact-palette canvases (<= 256 colours) tile too
        // so `SixelPictureLayer` only re-encodes strips that changed.
        if tiles,
            let lines = tiledRows(
                token: token, signature: wanted, columns: columns, rows: rows, keepsOwnPixels: keepsOwnPixels,
                convertsOpaqueToRGB: convertsOpaqueToRGB, payload: payload)
        {
            return lines
        }
        // Drawn whole: the tiles it was drawn in before, if any, go.
        releaseTiles(of: token)
        guard columns <= KittyGraphics.maximumCellExtent, rows <= KittyGraphics.maximumCellExtent else {
            return nil
        }

        return resolveSingleImage(
            token: token, wanted: wanted, bucket: bucket,
            columns: columns, rows: rows, keepsOwnPixels: keepsOwnPixels,
            payload: {
                let rawPayload = payload()
                return convertsOpaqueToRGB && rawPayload.format == .rgba
                    ? (Self.rgbBytes(droppingAlphaFrom: rawPayload.bytes), .rgb, rawPayload.width, rawPayload.height)
                    : rawPayload
            },
            emit: { emission in
                switch emission {
                case .placement(let placement):
                    pending += placement
                    return true
                case .edit(let id, let format, let boxes):
                    return encodeEdits(id: id, format: format, boxes: boxes)
                case .transmit(let id, let pixels, let effort, let placement):
                    // Deflated where the terminal said it would take it — a photograph
                    // gains a little, a gradient rendered as pixels gains an order of
                    // magnitude — and raw everywhere else. See ``KittyGraphics/isCompressionSupported``.
                    // Sixel has no images to hold: the pixels stay here until they are drawn.
                    if !KittyGraphics.drawsPicturesBySixel {
                        let transmit = KittyGraphics.transmit(
                            pixels: pixels.bytes, format: pixels.format,
                            width: pixels.width, height: pixels.height, id: id,
                            compressed: KittyGraphics.isCompressionSupported, effort: effort)
                        guard !transmit.isEmpty else { return false }
                        pending += transmit
                        unsent.insert(id)
                    }
                    pending += placement
                    return true
                }
            })
    }

    /// Plans one changed tile strip on the main actor, updating image IDs,
    /// sharing, and store metadata in strip order and appending any pure
    /// compression work to `batch` (`TerminalImageStore+Tiles.swift`).
    func planTileStrip(
        token: String, signature: TileSignature, wanted: AnyImageSignature,
        columns: Int, rows: Int, keepsOwnPixels: Bool,
        into batch: inout StripEncodeBatch
    ) -> [String]? {
        resolveSingleImage(
            token: token, wanted: wanted, bucket: { AnyHashable(signature.storeBucket) },
            columns: columns, rows: rows, keepsOwnPixels: keepsOwnPixels,
            payload: { (signature.bytes, signature.format, signature.width, signature.height) },
            emit: { emission in
                switch emission {
                case .placement(let placement):
                    batch.append(.placement(placement))
                case .edit(let id, let format, let boxes):
                    for box in boxes {
                        batch.append(
                            .edit(
                                EditJobPayload(
                                    pixels: box.pixels, format: format, x: box.x, y: box.y,
                                    width: box.width, height: box.height, id: id)),
                            rawBytes: box.pixels.count)
                    }
                case .transmit(let id, let pixels, let effort, let placement):
                    if KittyGraphics.drawsPicturesBySixel {
                        batch.append(.placement(placement))
                    } else {
                        batch.append(
                            .transmit(
                                TransmitJobPayload(
                                    pixels: pixels.bytes, format: pixels.format,
                                    width: pixels.width, height: pixels.height, id: id, effort: effort,
                                    placement: placement)),
                            rawBytes: pixels.bytes.count)
                        unsent.insert(id)
                    }
                }
                return true
            })
    }

    /// What ``resolveSingleImage`` asks its caller to emit (into `pending`/`edits`
    /// for a whole picture, or into a `StripEncodeBatch` for a parallel tile strip).
    private enum SingleImageEmission {
        case placement(String)
        case edit(id: KittyGraphics.ImageID, format: KittyGraphics.PixelFormat, boxes: [PixelBox])
        case transmit(id: KittyGraphics.ImageID, pixels: TilePixels, effort: SystemZlib.Effort, placement: String)
    }

    /// Resolves one whole picture or one tile strip through the store's five
    /// outcomes (exact hit, sole-holder resize, shared resident image, in-place
    /// pixel edit, or fresh transmit), performing all store bookkeeping once
    /// and delegating escape emission to the caller.
    private func resolveSingleImage(
        token: String, wanted: AnyImageSignature, bucket: () -> AnyHashable,
        columns: Int, rows: Int, keepsOwnPixels: Bool,
        payload: () -> TilePixels,
        emit: (SingleImageEmission) -> Bool
    ) -> [String]? {
        // The token's own image, if it still is this picture.
        if let id = entries[token], let image = images[id], image.signature == wanted {
            if image.slot.columns == columns, image.slot.rows == rows {
                return image.cells
            }
            // The same picture in a DIFFERENT box. Alone on the image, this
            // needs no bytes: an `a=p` replaces the placement (its id says
            // which, `KittyGraphics.placement`) and the terminal refits the
            // picture to the new rectangle. Without
            // this case every step of a resize drag ran delete + transmit +
            // place — megabytes, per step, to end up with the pixels already
            // in the store. Shared, the box belongs to the others too, so the
            // token moves on to an image of its own instead.
            if image.holders == [token] {
                releaseRecurring(for: token)
                let cells = KittyGraphics.placeholderRows(id: id, columns: columns, rows: rows)
                guard !cells.isEmpty else { return nil }
                _ = emit(.placement(KittyGraphics.placement(id: id, columns: columns, rows: rows)))
                refile(id, in: Slot(bucket: image.slot.bucket, columns: columns, rows: rows), cells: cells)
                // Its copies were placed in the old box; they are made again
                // when next asked for, from a small copy of the new size.
                deleteCopies(of: id)
                derivedImages.resize(id, columns: columns, rows: rows)
                return cells
            }
        }

        // Somebody else's image of exactly this picture in exactly this box:
        // share it, and let go of whatever this token was drawing before.
        let slot = Slot(bucket: bucket(), columns: columns, rows: rows)
        if let id = sharedImage(of: wanted, in: slot) {
            return switchToken(token, toShared: id, wanted: wanted, in: slot)
        }

        // This token's own image, with only the pixels that changed sent, where
        // the terminal can do that and nothing else has to do with the image.
        if let candidate = candidateEdit(token: token, as: wanted, in: slot),
            emit(.edit(id: candidate.id, format: candidate.new.format, boxes: candidate.boxes))
        {
            commitEdit(
                id: candidate.id, as: wanted, new: candidate.new, in: slot, keepsOwnPixels: keepsOwnPixels)
            return candidate.cells
        }

        // A picture the terminal does not have, sent under a FRESH id. The
        // token's previous image is let go — deleted, if this was its only
        // holder — but its delete waits for the frame's cells
        // (``takeDeletes()``): the old picture stays on screen until the
        // cells naming the new one replace it, rather than going blank while
        // the new bytes travel. Never re-transmitted over the old id, either,
        // which is documented to replace it but measured on one terminal of
        // five; a fresh id never has to find out.
        //
        // One that takes the last one's place may be one of many, so it is
        // compressed quickly; a first picture, for its size.
        let effort = prepareFreshTransmit(token: token, wanted: wanted, in: slot)
        let id = claimID()
        let cells = KittyGraphics.placeholderRows(id: id, columns: columns, rows: rows)
        guard !cells.isEmpty else { return nil }

        let pixels = payload()
        let placement = KittyGraphics.placement(id: id, columns: columns, rows: rows)
        guard emit(.transmit(id: id, pixels: pixels, effort: effort, placement: placement)) else { return nil }

        derivedImages.remember(
            id, columns: columns, rows: rows, pixels: pixels, keepsOwnPixels: keepsOwnPixels,
            pixelsHeldByCaller: wanted.value is TileSignature)
        file(
            Image(
                id: id, signature: wanted, slot: slot, arrival: nextArrival, cells: cells,
                pixelSize: (pixels.width, pixels.height), holders: [token]))
        nextArrival += 1
        entries[token] = id
        return cells
    }

    // MARK: - Derived copies

    // See Documentation/Images and terminal graphics/Terminal graphics protocols.md §14.
    /// `cell` of a picture, re-pointed at the picture changed by `transform` —
    /// transmitting that copy first if the terminal does not have it — or `nil`
    /// for a picture this store did not put there.
    ///
    /// For a translucent layer over a picture: what the cells under it draw
    /// is the picture with the layer already applied.
    package func derived(
        _ cell: KittyGraphics.PlaceholderCell, by transform: ImageTransform
    ) -> KittyGraphics.PlaceholderCell? {
        copyQuestions += 1
        // A copy's cell — a faded picture under a veil — is copied again from the
        // picture itself, by its transform and then this one.
        if images[cell.id] == nil, let origin = derivedImages.origin(of: cell.id) {
            // The copy asked about is one the cells on screen name, though what
            // is drawn is another: used, so that a fade over it, which asks for
            // a copy a step, does not push it out from under them.
            _ = derivedImages.existingCopy(of: origin.source, by: origin.transform, inFrame: frame)
            return derived(
                KittyGraphics.PlaceholderCell(id: origin.source, row: cell.row, column: cell.column),
                by: origin.transform.followed(by: transform))
        }
        guard images[cell.id] != nil || isBackdrop(cell.id) else { return nil }
        played[cell.id]?.wasCopied = true
        if let copy = derivedImages.existingCopy(of: cell.id, by: transform, inFrame: frame) {
            return KittyGraphics.PlaceholderCell(id: copy, row: cell.row, column: cell.column)
        }
        noteDrawnFrom(cell.id)
        let copyID = claimID()
        guard let made = derivedImages.make(of: cell.id, by: transform, as: copyID, inFrame: frame) else { return nil }
        pending += made.escapes
        // After the frame's cells, as every delete: a cell of the frame on screen
        // may still name it. Never a copy this frame asked for, which its own
        // cells name.
        for evicted in made.evicted { retire(evicted) }
        return KittyGraphics.PlaceholderCell(id: copyID, row: cell.row, column: cell.column)
    }

    /// The colour `cell` of a picture shows changed by `transform`, on
    /// average: what a glyph drawn over it stands on. Ask ``derived(_:by:)``
    /// first, which makes the copy.
    package func average(
        of cell: KittyGraphics.PlaceholderCell, by transform: ImageTransform
    ) -> PictureAverage? {
        if images[cell.id] == nil, let origin = derivedImages.origin(of: cell.id) {
            return derivedImages.average(
                of: origin.source, by: origin.transform.followed(by: transform), column: cell.column, row: cell.row)
        }
        return derivedImages.average(of: cell.id, by: transform, column: cell.column, row: cell.row)
    }

    // MARK: - Frost backdrops

    /// The id of a picture of what is behind a frost, `columns` × `rows` cells
    /// of `pixels` (RGBA, `pixelsPerCell` a cell — by default
    /// ``DerivedImages/pixelsAcross`` × ``DerivedImages/pixelsDown`` — already
    /// blurred): the pictures there and the cells between
    /// them, as one image, so the frost blurs across their edges
    /// (`FrameBuffer.frostBackdrop`). Never sent: the cells under the glass
    /// draw its copy tinted by the glass (``derived(_:by:)``), made from it as
    /// from any picture. The same pixels in the same box are the same id.
    package func backdrop(
        pixels: [UInt8], columns: Int, rows: Int,
        pixelsPerCell: (across: Int, down: Int) = (DerivedImages.pixelsAcross, DerivedImages.pixelsDown)
    ) -> KittyGraphics.ImageID? {
        guard columns > 0, rows > 0, pixelsPerCell.across > 0, pixelsPerCell.down > 0,
            pixels.count == columns * pixelsPerCell.across * rows * pixelsPerCell.down * 4
        else { return nil }
        let key = BackdropKey(columns: columns, rows: rows, pixels: pixels)
        if let index = backdrops.firstIndex(where: { $0.key == key }) {
            var known = backdrops.remove(at: index)
            known.frame = frame
            backdrops.append(known)
            return known.id
        }
        let id = claimID()
        derivedImages.remember(
            id, columns: columns, rows: rows,
            pixels: (pixels, .rgba, columns * pixelsPerCell.across, rows * pixelsPerCell.down),
            pixelsPerCell: pixelsPerCell)
        backdrops.append((key, id, frame))
        // Not one this frame asked for, whose copy its cells name, nor one the
        // frame before did, which this frame is likely to ask for again.
        while backdrops.count > Self.backdropLimit, let place = backdrops.firstIndex(where: { $0.frame < frame - 1 }) {
            let oldest = backdrops.remove(at: place)
            for copy in derivedImages.forget(oldest.id) { retire(copy) }
        }
        return id
    }

    /// Whether `id` is a frost's backdrop (``backdrop(pixels:columns:rows:pixelsPerCell:)``),
    /// already blurred: its copies are not blurred again.
    package func isBackdrop(_ id: KittyGraphics.ImageID) -> Bool {
        copyQuestions += 1
        return backdrops.contains { $0.id == id }
    }

    /// How many times a blend has asked about a picture's copies
    /// (``derived(_:by:)``, ``isBackdrop(_:)``). A row whose rebuild leaves it
    /// as it was read nothing of the store, so its answer is its line's and its
    /// claims' alone, and the screen root can keep it (``OpacityRowReuse``).
    package private(set) var copyQuestions = 0

    /// The small copy's pixels of `cell` of a picture or a copy — what a
    /// frost's backdrop takes for that cell (``DerivedImages/cellPixels(of:column:row:across:down:)``).
    package func cellPixels(
        of cell: KittyGraphics.PlaceholderCell, across: Int = DerivedImages.pixelsAcross,
        down: Int = DerivedImages.pixelsDown
    ) -> [UInt8]? {
        noteDrawnFrom(cell.id)
        return derivedImages.cellPixels(of: cell.id, column: cell.column, row: cell.row, across: across, down: down)
    }

    // MARK: - Scaled

    /// The cells that draw image `id` — a picture, or a copy of one — scaled
    /// to `columns` × `rows`, by a second placement of it (`p=2`) the cells
    /// name in their underline colour, so its own placement, and every cell
    /// that draws it, is untouched: what a navigation zoom draws a picture
    /// with as its rectangle grows or shrinks (`NavigationZoom`). The
    /// placement is sent when its box changes, and costs no pixels.
    package func scaledPlaceholderRows(
        of id: KittyGraphics.ImageID, columns: Int, rows: Int
    ) -> [String]? {
        guard images[id] != nil || derivedImages.isCopy(id) else { return nil }
        noteDrawnFrom(id)
        let existing = scaledBoxes[id] ?? []
        let placement: UInt32
        let isNew: Bool
        if let found = existing.first(where: { $0.columns == columns && $0.rows == rows }) {
            placement = found.placement
            isNew = false
        } else {
            let next = UInt32(existing.count + 2)
            guard next <= 255 else { return nil }
            placement = next
            isNew = true
        }
        let cells = KittyGraphics.placeholderRows(id: id, columns: columns, rows: rows, placement: placement)
        guard !cells.isEmpty else { return nil }
        if isNew {
            pending += KittyGraphics.placement(id: id, columns: columns, rows: rows, placement: placement)
            scaledBoxes[id, default: []].append(ScaledPlacement(columns: columns, rows: rows, placement: placement))
        }
        return cells
    }

    /// The box image `id` — a picture, or a copy of one — is placed in, in
    /// cells: what its cells' rows and columns count across.
    package func placementBox(of id: KittyGraphics.ImageID) -> (columns: Int, rows: Int)? {
        if let image = images[id] { return (image.slot.columns, image.slot.rows) }
        return derivedImages.box(ofCopy: id)
    }

    // MARK: - Classic placements

    /// Run `run`'s cells as a rectangle of its image's pixels, for a host that
    /// draws them by a classic placement (`KittyGraphics.drawsPicturesByClassicPlacement`),
    /// or `nil` for an image this store does not hold or a cell outside it.
    ///
    /// Counted across the box its cells count across: its placement's, or for a
    /// navigation zoom's cells its second one's. Edges at `column × width /
    /// columns`, rounded down, so one row's rectangle tiles with the next's, as
    /// ``DerivedImages/pixelRect(ofCopy:column:row:)`` tiles a copy's. A picture
    /// with fewer pixels than cells gives each cell one, rather than none, which
    /// the protocol has no way to say.
    package func placementRun(for run: KittyGraphics.PlaceholderRun) -> PictureUnderTextMarker.Run? {
        let resolvedBox: (columns: Int, rows: Int)?
        if let placement = run.placement, placement >= 2 {
            resolvedBox = scaledBoxes[run.image]?.first(where: { $0.placement == placement }).map {
                ($0.columns, $0.rows)
            }
        } else {
            resolvedBox = placementBox(of: run.image)
        }
        guard let size = pixelSize(of: run.image),
            let box = resolvedBox,
            (0..<box.columns).contains(run.imageColumn), (0..<box.rows).contains(run.imageRow)
        else { return nil }
        let left = run.imageColumn * size.width / box.columns
        let right = min(run.imageColumn + run.columns, box.columns) * size.width / box.columns
        let top = run.imageRow * size.height / box.rows
        let bottom = (run.imageRow + 1) * size.height / box.rows
        let x = min(left, size.width - 1)
        let y = min(top, size.height - 1)
        return PictureUnderTextMarker.Run(
            column: run.column, columns: run.columns, image: run.image,
            x: x, y: y, width: max(1, right - x), height: max(1, bottom - y))
    }

    /// Whether `run` is all of its image's pixels: what a host that ignores a
    /// source rectangle draws anyway (``KittyGraphics/classicPlacementsCrop``).
    package func isWholePicture(_ run: PictureUnderTextMarker.Run) -> Bool {
        guard let size = pixelSize(of: run.image) else { return false }
        return run.x == 0 && run.y == 0 && run.width == size.width && run.height == size.height
    }

    /// `run` as a host that ignores a source rectangle can draw it
    /// (``KittyGraphics/classicPlacementsCrop``), or `nil` where it cannot: as it
    /// is if it is all of its image's pixels, and otherwise all of an image of just
    /// those pixels, sent first if the terminal does not hold it. Sent by
    /// ``takePending()``, so ask before the frame's placements.
    package func croppedRun(_ run: PictureUnderTextMarker.Run) -> PictureUnderTextMarker.Run? {
        if isWholePicture(run) { return run }
        guard let size = pixelSize(of: run.image) else { return nil }
        let key = CroppedImages.Key(image: run.image, x: run.x, y: run.y, width: run.width, height: run.height)
        var drawn = run
        drawn.x = 0
        drawn.y = 0
        if let crop = crops.use(key) {
            drawn.image = crop.id
            drawn.width = crop.width
            drawn.height = crop.height
            return drawn
        }
        guard
            let pixels = derivedImages.cropped(
                run.image, x: run.x, y: run.y, width: run.width, height: run.height, sent: size)
        else { return nil }
        let id = claimID()
        let transmit = KittyGraphics.transmit(
            pixels: pixels.bytes, format: .rgba, width: pixels.width, height: pixels.height, id: id,
            compressed: KittyGraphics.isCompressionSupported)
        guard !transmit.isEmpty else { return nil }
        pending += transmit
        crops.add(key, id: id, width: pixels.width, height: pixels.height)
        _generation += 1
        contentGeneration += 1
        drawn.image = id
        drawn.width = pixels.width
        drawn.height = pixels.height
        return drawn
    }

    /// `run`'s pixels as RGBA, for a host that draws them itself (Sixel), or `nil`
    /// where the store holds none.
    package func pixels(of run: PictureUnderTextMarker.Run) -> (bytes: [UInt8], width: Int, height: Int)? {
        guard let size = pixelSize(of: run.image) else { return nil }
        return derivedImages.cropped(run.image, x: run.x, y: run.y, width: run.width, height: run.height, sent: size)
    }

    /// All of image `id`'s pixels as RGBA, or `nil` where the store holds none.
    package func pixels(ofWhole id: KittyGraphics.ImageID) -> (bytes: [UInt8], width: Int, height: Int)? {
        guard let size = pixelSize(of: id) else { return nil }
        played[id]?.wasCopied = true
        return derivedImages.cropped(id, x: 0, y: 0, width: size.width, height: size.height, sent: size)
    }

    /// Ends a frame's ``croppedRun(_:)``s: the crops past their limits go, after
    /// the frame's cells as every delete does (``CroppedImages``).
    package func endCroppedFrame() {
        for id in crops.endFrame() { retire(id) }
    }

    /// The size image `id` — a picture, or a copy of one — was sent at.
    private func pixelSize(of id: KittyGraphics.ImageID) -> (width: Int, height: Int)? {
        images[id]?.pixelSize ?? derivedImages.sentSize(ofCopy: id)
    }

    /// Notes that something besides its own cells is made from image `id`, or from the
    /// picture `id` is a copy of (``drawnFrom``).
    private func noteDrawnFrom(_ id: KittyGraphics.ImageID) {
        let picture = derivedImages.origin(of: id)?.source ?? id
        if images[picture] != nil { drawnFrom.insert(picture) }
    }

    // MARK: - Owning

    /// Makes `holder` a holder of the image of `wanted` in `slot`'s box, if the terminal has one, so it outlives
    /// whoever draws it until `holder` is released too. Whether there is one.
    func hold(imageOf wanted: AnyImageSignature, in slot: Slot, for holder: String) -> Bool {
        guard let id = sharedImage(of: wanted, in: slot) else { return false }
        images[id]?.holders.insert(holder)
        entries[holder] = id
        return true
    }

    /// Gives back `token`'s image — to the terminal, if nobody else is
    /// drawing it.
    ///
    /// Called from the view's disappear handler, which is the only moment
    /// anything knows the picture is not coming back.
    package func release(token: String) {
        releaseTiles(of: token)
        releaseRecurring(for: token)
        if let held = holds.removeValue(forKey: token) {
            for id in held { letGo(of: id, by: token) }
        }
        guard let id = entries.removeValue(forKey: token) else { return }
        letGo(of: id, by: token)
    }

    /// The rectangle of derived copy `copyID`'s pixels that its cell
    /// (`column`, `row`) draws, for laying that cell of it under a glyph (``DerivedImages``).
    package func pixelRect(
        ofCopy copyID: KittyGraphics.ImageID, column: Int, row: Int
    ) -> (x: Int, y: Int, width: Int, height: Int)? {
        derivedImages.pixelRect(ofCopy: copyID, column: column, row: row)
    }

    /// The signature of the picture `token` draws, as it was given, or `nil`
    /// if it draws none: what a view has already sent, for it to judge
    /// whether a new box needs new pixels.
    package func signature(heldBy token: String) -> Any? {
        tiled[token]?.signature.value ?? entries[token].flatMap { images[$0]?.signature.value }
    }

    /// Keeps every picture the cells of `lines` draw — a copy's picture, for
    /// a copy's cell, which keeps the copy — until ``release(token:)``, as if
    /// `token` drew them; any it held before are let go.
    ///
    /// For a drawing that stays on screen after the views that drew it have
    /// gone: a navigation zoom's still, the screen being folded away by a
    /// pop. That screen's pictures are released as it disappears, and deleted
    /// unheld, so the zoom drew empty cells where its photo had been.
    package func hold(picturesIn lines: [String], for token: String) {
        let before = holds.removeValue(forKey: token) ?? []
        var held = Set<KittyGraphics.ImageID>()
        forEachPictureCell(in: lines) { cell in
            let id = derivedImages.origin(of: cell.id)?.source ?? cell.id
            guard images[id] != nil, held.insert(id).inserted else { return }
            images[id]?.holders.insert(token)
        }
        if !held.isEmpty { holds[token] = held }
        // After the new holds, so a picture in both is kept, not deleted and
        // sent again.
        for id in before.subtracting(held) { letGo(of: id, by: token) }
    }

    /// Calls `body` with every picture cell in `lines`, as their ink names it.
    func forEachPictureCell(in lines: [String], _ body: (KittyGraphics.PlaceholderCell) -> Void) {
        for line in lines where KittyGraphics.containsPlaceholder(line) {
            // The ink in force, which names each picture cell's image.
            var state = SGRState()
            // `true`: on to the next segment, every time.
            _ = line.forEachANSISegment { segment in
                switch segment {
                case .visible(let character):
                    // A pattern reading the ink's channels, not a colour this
                    // draws with.
                    // swiftlint:disable:next framework_colour_literal
                    guard case .rgb(let red, let green, let blue)? = state.foregroundColour,
                        let cell = KittyGraphics.placeholderCell(
                            character,
                            foreground: (UInt8(clamping: red), UInt8(clamping: green), UInt8(clamping: blue)))
                    else { return true }
                    body(cell)
                // A rendered line's escape segment, not a colour: the rule
                // matches `.ansi(` wherever it is written.
                // swiftlint:disable:next framework_colour_literal
                case .ansi(let sequence, _):
                    state.apply(sequence)
                }
                return true
            }
        }
    }

    /// Gives back every image, for a shutdown that wants to leave the terminal
    /// as it found it: the deletes still owed after a frame's cells
    /// (``takeDeletes()``) with them, as there is no frame to come. Queued, for
    /// the exit's farewell to write (``takePending()``).
    package func releaseAll() {
        pending = handBack()
    }

    // Q8 in Documentation/Terminals/Terminal compatibility survey.md; H-58.
    /// Gives back every image and forgets them all, for a hand-back of the
    /// terminal — a ⌃Z, a hand-off to another program, the recovery from an
    /// external stop, a quit: the deletes (``farewell(fitting:)``), to be
    /// written before the alternate screen is left.
    ///
    /// Forgets EVERYTHING it believes the terminal holds: the images and their
    /// boxes, which view draws which, the holds, what the terminal plays, the
    /// copies and crops made of them and the backdrops, and the escapes still
    /// queued, which name only images now deleted. So the first frame after the
    /// terminal is taken back sends each picture on screen again, under a new
    /// id: a view asks for its picture as on any frame and is told the terminal
    /// has none. Kept, the store answered with the cells alone, naming images a
    /// terminal with a store per screen had freed with the screen (Ghostty
    /// 1.3.1): every picture blank until its signature changed.
    ///
    /// The deletes go even where the terminal would have kept the images
    /// (iTerm2's one store for both screens; Ghostty 1.4.0): sent again, they
    /// cost one transmit each after a resume, and kept, the shell's screen, or
    /// the program the terminal was handed to, would be the one holding them.
    package func handBack() -> String {
        let farewell = farewell()
        pending = ""
        unsent.removeAll()
        edits = ""
        drawnFrom.removeAll()
        deletes = ""
        retiring.removeAll()
        images.removeAll()
        slots.removeAll()
        entries.removeAll()
        tiled.removeAll()
        holds.removeAll()
        recurringCache.removeAll()
        played.removeAll()
        playedRowIDsCache.removeAll()
        scaledBoxes.removeAll()
        backdrops.removeAll()
        derivedImages = DerivedImages()
        crops = CroppedImages()
        _generation += 1
        contentGeneration += 1
        return farewell
    }

    /// What ``releaseAll()`` would write, without releasing anything: a delete
    /// for every image, as long as the deletes fit in `limit` bytes — whole
    /// deletes only, as a cut one would leave the terminal reading the rest of
    /// its output as the command's payload.
    ///
    /// In the order the images were put in, so a shutdown writes the same
    /// bytes on every run. A dictionary's order is not that: it changes from
    /// one process to the next. The images already let go whose deletes are
    /// still owed (``takeDeletes()``) come first, in the order they went.
    ///
    /// What a `SIGQUIT` owes the terminal too, which skips the teardown that
    /// calls ``releaseAll()`` (`Terminal.quitFarewell`).
    package func farewell(fitting limit: Int = .max) -> String {
        var farewell = ""
        // Each picture's copies after it, sorted too.
        // A backdrop is never sent itself, only its copies, after the pictures,
        // in the order the backdrops were made.
        // Two statements: one expression of both took the type-check guard past
        // its limit.
        var ids: [KittyGraphics.ImageID] = images.values.sorted(by: { $0.arrival < $1.arrival }).flatMap {
            [$0.id] + derivedImages.copyIDs(of: $0.id)
        }
        for backdrop in backdrops { ids += derivedImages.copyIDs(of: backdrop.id) }
        ids += crops.ids
        for id in retiring + ids {
            let delete = KittyGraphics.delete(id: id)
            guard farewell.utf8.count + delete.utf8.count <= limit else { break }
            farewell += delete
        }
        return farewell
    }

    /// The escapes owed to the terminal, and clears them.
    ///
    /// Written at `beginFrame`, before the frame's cells: a placeholder naming
    /// an image the terminal has not been given yet draws nothing.
    package func takePending() -> String {
        defer {
            pending = ""
            unsent.removeAll()
        }
        return pending
    }

    /// The deletes owed to the terminal for the images this frame let go of,
    /// and clears them.
    ///
    /// Written AFTER the frame's cells, inside its synchronised-update hold
    /// (`RenderLoop.writeFrame`): the cells that stop naming an image replace
    /// it on screen in the same held update that deletes it, so a picture
    /// swapped for another is never blank in between. A delete written with
    /// ``takePending()``, ahead of the hold, blanked the old picture for as
    /// long as the new one's bytes took to arrive.
    ///
    /// Taking them ends the frame: what is asked for next is the next frame's.
    package func takeDeletes() -> String {
        frame += 1
        expireRecurringStrips()
        guard !retiring.isEmpty else { return "" }
        defer {
            deletes = ""
            retiring.removeAll()
            // What a SIGQUIT owes changes with it (``farewell(fitting:)``).
            _generation += 1
        }
        return deletes
    }

    // MARK: - Filing

    /// The image of `wanted` in `slot`'s box, or `nil` if the terminal holds
    /// none.
    ///
    /// The older, if two do. Two can: a view alone on its image that asks for
    /// a new box moves the image there with a placement, and another view may
    /// already have transmitted the same picture in that box.
    func sharedImage(of wanted: AnyImageSignature, in slot: Slot) -> KittyGraphics.ImageID? {
        var oldest: Image?
        for id in slots[slot] ?? [] {
            guard let image = images[id], image.signature == wanted else { continue }
            if let current = oldest, current.arrival < image.arrival { continue }
            oldest = image
        }
        return oldest?.id
    }

    /// Takes `token` off image `id`, and gives the image back to the terminal
    /// if nobody else is drawing it. Returns whether the image went.
    @discardableResult
    func letGo(of id: KittyGraphics.ImageID, by token: String) -> Bool {
        guard images[id] != nil else { return false }
        images[id]?.holders.remove(token)
        guard images[id]?.holders.isEmpty == true else { return false }
        retire(id)
        deleteCopies(of: id)
        derivedImages.forget(id)
        unfile(id)
        return true
    }

    /// Deletes every copy derived from picture `id` from the terminal.
    private func deleteCopies(of id: KittyGraphics.ImageID) {
        for copy in derivedImages.copyIDs(of: id) { retire(copy) }
    }

    /// Owes the terminal a delete of image `id`, after the frame's cells
    /// (``takeDeletes()``), and keeps the id from being handed out before
    /// then.
    private func retire(_ id: KittyGraphics.ImageID) {
        deletes += KittyGraphics.delete(id: id)
        retiring.append(id)
        played[id] = nil
        drawnFrom.remove(id)
        // The delete takes the image's placements with it, the scaled one too.
        scaledBoxes[id] = nil
        // A crop is of pixels that have gone, and nothing can ask for it again.
        for crop in crops.forget(image: id) { retire(crop) }
    }

    private func file(_ image: Image) {
        images[image.id] = image
        slots[image.slot, default: []].append(image.id)
        _generation += 1
        contentGeneration += 1
    }

    @discardableResult
    private func unfile(_ id: KittyGraphics.ImageID) -> Image? {
        guard let image = images.removeValue(forKey: id) else { return nil }
        _generation += 1
        contentGeneration += 1
        slots[image.slot]?.removeAll { $0 == id }
        if slots[image.slot]?.isEmpty == true { slots.removeValue(forKey: image.slot) }
        return image
    }

    /// Moves image `id` to `slot`, drawn by `cells`: the same picture, placed
    /// in a new box.
    private func refile(_ id: KittyGraphics.ImageID, in slot: Slot, cells: [String]) {
        guard var image = unfile(id) else { return }
        image.slot = slot
        image.cells = cells
        file(image)
    }

    /// Files image `id` in `slot` as `signature`'s picture: the same image, its pixels
    /// changed in the terminal. Not a new ``generation``: what a farewell deletes is as it was.
    func refile(_ id: KittyGraphics.ImageID, as signature: AnyImageSignature, in slot: Slot) {
        guard let before = images[id]?.slot else { return }
        images[id]?.signature = signature
        images[id]?.slot = slot
        slots[before]?.removeAll { $0 == id }
        if slots[before]?.isEmpty == true { slots.removeValue(forKey: before) }
        slots[slot, default: []].append(id)
        contentGeneration += 1
    }

    // MARK: - Ids

    /// The next id nothing is using.
    ///
    /// Counts up and wraps, skipping ids in use, ids whose deletes are still
    /// owed (``takeDeletes()``), and the two the startup
    /// handshake borrows (``TerminalGraphicsQuery/probeID`` and
    /// ``TerminalGraphicsQuery/compressionProbeID``, the top of the range).
    /// Sixteen million ids and a handful of images means the wrap is
    /// unreachable in practice; it is handled because "unreachable in
    /// practice" is how an id gets reused underneath a live picture.
    private func claimID() -> KittyGraphics.ImageID {
        for _ in 0..<KittyGraphics.maximumImageID {
            let candidate = nextID
            nextID = candidate >= KittyGraphics.maximumImageID - 2 ? 1 : candidate + 1
            if images[candidate] == nil, !derivedImages.isCopy(candidate), !isBackdrop(candidate),
                !retiring.contains(candidate), crops.isEmpty || !crops.contains(candidate)
            {
                return candidate
            }
        }
        return 1
    }
}
