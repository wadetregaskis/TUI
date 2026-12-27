//  🖥️ TUI — A Terminal UI framework for Swift
//  _ImageCore+CachedPixels.swift
//
//  A picture the image cache keeps (`ImageLoadingPhase.cached`): its pixels
//  held while the view is drawn, read back from the cache after, and what the
//  view last drew of it while it loads again.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFoundation
import TUIImage

// MARK: - Pixel Pin

/// The pixels of a picture the image cache keeps (``ImageLoadingPhase/cached(_:)``),
/// held by the view while it is drawn, and let go when it disappears.
///
/// So a picture on screen is never at the cache's mercy — a page of more
/// pictures than the cache holds draws every one of them, each frame, as it
/// did when the view's phase held them — while a row scrolled out of a long
/// list keeps a handle, not its pixels: those are the cache's, bounded in
/// bytes, and read back when the row is drawn again. A class changed in place,
/// so neither holding nor letting go asks for a frame.
final class ImagePixelPin {
    private(set) var decode: ImageDecodeID?
    private(set) var image: RGBAImage?

    /// The pixels of `picture`, while held for it.
    func pixels(of picture: CachedPicture) -> RGBAImage? {
        decode === picture.decode ? image : nil
    }

    func hold(_ image: RGBAImage, of picture: CachedPicture) {
        decode = picture.decode
        self.image = image
    }

    /// Holds what a load landed with, if the cache keeps it: from here, not
    /// from the frame that first draws it. By that frame the cache may have
    /// filed another load's decode over this one, or evicted it, and a view
    /// that has appeared does not load again.
    func hold(_ load: _ImageCore.FinishedLoad) {
        if case .cached(let picture) = load.phase, let pixels = load.pixels { hold(pixels, of: picture) }
    }

    func release() {
        decode = nil
        image = nil
    }
}

// MARK: - Drawing a Cached Picture

extension _ImageCore {
    /// What a load comes back with.
    struct FinishedLoad: Sendable {
        /// The phase to publish.
        let phase: ImageLoadingPhase
        /// The pixels it decoded, or `nil` if it failed, for the view to hold
        /// until it has drawn them when `phase` leaves them to the cache.
        var pixels: RGBAImage?
    }

    /// The box holding this view's ``ImagePixelPin``.
    func pixelPin(context: RenderContext) -> StateBox<ImagePixelPin> {
        (context.stateStorage ?? StateStorage()).storage(
            for: StateStorage.StateKey(identity: context.identity, propertyIndex: Self.pinStateIndex),
            default: ImagePixelPin())
    }

    /// `phase` as the render draws it, what keys its conversion where that
    /// is not the loaded buffer, and the size the picture is laid out as where
    /// its pixels were decoded smaller (``ImageLoadingPhase/reduced(_:)``): a
    /// picture the cache keeps is drawn as one loaded — its pixels held by the
    /// view, or read back from the cache and held from now on, while the view
    /// is drawn — and keyed by the decode the cache filed it as. `nil` once the
    /// cache has let it go while the view was not drawn.
    func drawablePhase(
        _ phase: ImageLoadingPhase, pin: ImagePixelPin, context: RenderContext
    ) -> (phase: ImageLoadingPhase, decodedPixels: DecodedPixels?, canvas: (width: Int, height: Int)?)? {
        if case .reduced(let picture) = phase {
            return (.success(picture.image), nil, (picture.width, picture.height))
        }
        guard case .cached(let picture) = phase else { return (phase, nil, nil) }
        guard
            let image = pin.pixels(of: picture) ?? decoded?.landedPixels(of: picture)
                ?? picture.pixels(in: context.environment.resolvedURLImageCache)
        else { return nil }
        if !context.isMeasuring {
            pin.hold(image, of: picture)
            decoded?.letGoOfLandedPixels()
        }
        let canvas = picture.reduction > 1 ? (width: picture.width, height: picture.height) : nil
        return (.success(image), DecodedPixels(decode: picture.decode), canvas)
    }

    /// Whether `phase` has no pixels to draw: still loading, or a picture the
    /// cache has let go of.
    static func needsPixels(_ phase: ImageLoadingPhase, cache: URLImageCache?) -> Bool {
        switch phase {
        case .loading: true
        case .cached(let picture): picture.pixels(in: cache) == nil
        case .success, .reduced, .failure: false
        }
    }

    /// What this view last drew of `picture` as glyphs, when it still fits a
    /// `width` × `height` box: drawn while the picture reloads after the
    /// cache let it go, so a row that comes back shows what it showed rather
    /// than its placeholder. `nil` for a picture last drawn otherwise — sent to
    /// the terminal, which let it go when the row disappeared — or not at all.
    func lastDrawing(
        of phase: ImageLoadingPhase, width: Int, height: Int, context: RenderContext
    ) -> FrameBuffer? {
        guard case .cached(let picture) = phase else { return nil }
        let box: StateBox<ImageRenderCache?>? = context.stateStorage?.existingStorage(
            for: StateStorage.StateKey(identity: context.identity, propertyIndex: Self.renderCacheStateIndex))
        guard let box, let drawn = box.value, drawn.source == source,
            drawn.decodedPixels == DecodedPixels(decode: picture.decode), drawn.width <= width, drawn.height <= height
        else { return nil }
        let colorMode = context.environment.imageColorMode.resolved(with: context.environment.palette)
        return Self.buffer(for: drawn.art, monoColours: ImageMonoColours(for: colorMode, in: context.environment))
    }
}

// MARK: - Answers With No Waiting

extension _ImageCore {
    /// The phase `cache` already holds the answer for: the picture, or the
    /// failure of one past `maxPixelCount` — `nil` where it holds nothing, or
    /// there is no cache. A lookup, cheap enough to make while drawing.
    ///
    /// A file's picture of `size` (read from its header) at `reduction` of
    /// it; or, with `nearest`, at whichever size the cache holds it, the
    /// nearest first and a larger before a smaller — a picture another view
    /// drew at another size draws on this view's first frame, while it loads
    /// at its own (``reloadAtNewSize(settings:phaseBox:state:lifecycle:token:pin:)``).
    static func cachedPhase(
        of source: ImageSource, cache: URLImageCache?, maxPixelCount: Int?,
        reduction: Int = 1, size: (width: Int, height: Int)? = nil, nearest: Bool = false
    ) -> ImageLoadingPhase? {
        guard let cache else { return nil }
        if let size, case .file = source {
            // The file's attributes read once, not for each size it could be
            // held at: a photograph has a dozen, and a loading one is asked
            // after each time it is measured.
            guard let key = CachedPicture.key(of: source) else { return nil }
            for candidate in reductions(of: size, from: reduction, nearest: nearest) {
                guard let image = cache.get(PlatformImageLoader.reducedKey(key, by: candidate)) else { continue }
                // Within the limit: the size was read under it.
                return .loaded(image, from: source, cache: cache, size: size, reduction: candidate)
            }
            return nil
        }
        let loader = PlatformImageLoader()
        do {
            let image =
                switch source {
                case .file(let path): try loader.cachedImage(fromFile: path, cache: cache, maxPixelCount: maxPixelCount)
                case .url(let address): try loader.cachedImage(fromURL: address, cache: cache, maxPixelCount: maxPixelCount)
                }
            return image.map { .loaded($0, from: source, cache: cache) }
        } catch let loadError as ImageLoadError {
            return .failure(loadError.description)
        } catch {
            return .failure(error.localizedDescription)
        }
    }

    // Found in the Materials clip (2026-10-27); the owner (2026-10-28): keep
    // it, configurable down to none.
    /// The phase of a file that decodes on the frame that first draws it,
    /// decoded here: a file of at most `settings.synchronousDecodeLimit` bytes
    /// (`imageSynchronousDecodeLimit`, 256 KB unless an app says otherwise)
    /// whose picture is small in pixels too
    /// (``isSmallPicture(_:atPath:reduction:)``). `nil` for any other, or a
    /// file whose size cannot be read, which the task loads as before.
    ///
    /// A picture from a file drew a placeholder on its first frames while a
    /// task decoded it, so a small icon flashed in, and an app wanting it at
    /// once had to decode it itself. A small file decodes in a few
    /// milliseconds, within a frame, so it draws on the first, as a SwiftUI
    /// `Image` of a local picture does. A larger one still loads in a task, so
    /// the frame does not wait on it. An app can lower the limit, down to
    /// none.
    ///
    /// The picture's size is `settings.pictureSize` where the view read it
    /// from the header, and read from the header here otherwise.
    static func smallFilePhase(path: String, settings: LoadSettings) -> ImageLoadingPhase? {
        guard isSmallFile(path: path, limit: settings.synchronousDecodeLimit) else { return nil }
        let size =
            settings.pictureSize
            ?? (try? PlatformImageLoader().pictureSize(atPath: path, maxPixelCount: settings.maxPixelCount))
        guard isSmallPicture(size, atPath: path, reduction: settings.reduction) else { return nil }
        do {
            return try decodeFile(path: path, settings: settings).phase
        } catch let loadError as ImageLoadError {
            return .failure(loadError.description)
        } catch {
            return .failure(error.localizedDescription)
        }
    }

    /// Whether the file at `path` is at most `limit` bytes, which a frame
    /// decodes rather than a task (``smallFilePhase(path:settings:)``); never
    /// for a limit of 0.
    static func isSmallFile(path: String, limit: Int) -> Bool {
        guard limit > 0, let size = PlatformImageLoader.byteCount(ofFileAt: path) else { return false }
        return size <= limit
    }

    // Measured 2026-11-28 with ImageHarness `--path decode` (release).
    /// The most pixels a picture is decoded at on the frame that first draws
    /// it (``smallFilePhase(path:settings:)``): a megapixel, 2^20.
    ///
    /// A file's bytes say little about its pixels: a picture of flat colour —
    /// a diagram, a chart, a screenshot — deflates to almost nothing, so a
    /// 6000 × 6000 PNG of one colour is about 120 KB, well under the 256 KB
    /// limit, and decoding it is 144 MB of RGBA. Measured with ImageHarness
    /// `--path decode` (release) on flat PNGs, ImageIO decodes 1 MP
    /// in about 4.5 ms, 6 MP (3000 × 2000) in 25 ms and 36 MP in 150 ms, and
    /// stb_image in 3.8, 21 and 133 ms. A frame is 16.7 ms, so about a megapixel
    /// is what a frame can pay for one picture on either decoder, with room for
    /// the rest of the frame; past it the picture loads in a task.
    static let synchronousDecodePixelLimit = 1 << 20

    /// Whether a file's picture of `size` pixels, decoded at `reduction` of
    /// its size, is small enough to decode on the frame that first draws it:
    /// at most ``synchronousDecodePixelLimit`` pixels as it is decoded. A
    /// decoder that decodes the file straight to its reduced size
    /// (``PlatformImageLoader/decodesReducedNatively(atPath:)``, ImageIO's of a
    /// JPEG or a PDF) pays for the reduced picture's pixels; any other decodes
    /// all of them, and reduces after. True for a size that cannot be read
    /// (`nil`): the decode then fails, or is refused by the pixel limit, from
    /// the header, without decoding it.
    static func isSmallPicture(
        _ size: (width: Int, height: Int)?, atPath path: String, reduction: @autoclosure () -> Int
    ) -> Bool {
        guard let size else { return true }
        func pixels(at reduction: Int) -> Int {
            let (count, overflowed) = (size.width / reduction).multipliedReportingOverflow(by: size.height / reduction)
            return overflowed ? .max : count
        }
        if pixels(at: 1) <= synchronousDecodePixelLimit { return true }
        guard PlatformImageLoader.decodesReducedNatively(atPath: path) else { return false }
        return pixels(at: max(1, reduction())) <= synchronousDecodePixelLimit
    }

    /// The reductions to look for a picture of `size` under: `reduction`, and
    /// with `nearest` every other it could have been decoded at, the nearest
    /// first, a larger before a smaller.
    private static func reductions(of size: (width: Int, height: Int), from reduction: Int, nearest: Bool) -> [Int] {
        guard nearest else { return [reduction] }
        var candidates = [reduction]
        var finer = reduction / 2
        var coarser = reduction * 2
        let coarsest = PlatformImageLoader.reduction(of: size, covering: (1, 1))
        while finer >= 1 || coarser <= coarsest {
            if finer >= 1 { candidates.append(finer) }
            if coarser <= coarsest { candidates.append(coarser) }
            finer /= 2
            coarser *= 2
        }
        return candidates
    }
}

// MARK: - A Picture Measured Before It Is Loaded

/// What a measure decoded of a picture no render pass has loaded yet, kept
/// by the view where the image cache does not keep it.
///
/// A small file is decoded by the measure that first lays it out
/// (``_ImageCore/measuredPhase(context:reduction:size:)``), and the render pass
/// after it used to find that decode in the cache. With the cache off
/// (`TUI_IMAGE_CACHE_SIZE=0`), or a picture too big for it, there was nothing
/// to find, so every measure decoded the file again: every frame, for a view
/// only ever drawn as a measure, a tab's label among them, which never drew
/// its picture either. Kept here, a class changed in place, as
/// ``ImagePixelPin`` is, so keeping or letting go asks for no frame. The
/// render pass takes it for its own load and lets it go.
///
/// Filed under the key the cache would file it under, the file's path, size
/// and modification time (``CachedPicture/key(of:)``), so an edited file is
/// read again, as it is through the cache.
final class MeasuredPicture {
    private(set) var key: String?
    private(set) var phase: ImageLoadingPhase?

    /// What was kept under `key`, or `nil`.
    func phase(for key: String) -> ImageLoadingPhase? {
        self.key == key ? phase : nil
    }

    func keep(_ phase: ImageLoadingPhase, for key: String) {
        self.key = key
        self.phase = phase
    }

    func release() {
        key = nil
        phase = nil
    }
}

extension _ImageCore {
    /// The size a measure lays out a view no render pass has loaded at: the
    /// picture's own where the render pass about to follow draws it on its
    /// first frame — a small file, small in pixels too, decoded there; a file
    /// the cache holds at any size; a URL the cache holds — and `nil`
    /// otherwise, for the placeholder's box.
    ///
    /// A file's size is read from its header (``headerSize(context:)``), with
    /// nothing decoded: how small its pixels are decoded follows from the box
    /// the measure is about to answer, which needs this first.
    func measuredSize(context: RenderContext) -> (width: Int, height: Int)? {
        guard decoded == nil else { return nil }
        let environment = context.environment
        let cache = environment.resolvedURLImageCache
        guard case .file(let path) = source else {
            return Self.cachedPhase(of: source, cache: cache, maxPixelCount: environment.imageMaxPixelCount)?
                .pictureSize
        }
        guard let size = headerSize(context: context) else { return nil }
        // At the reduction the render is about to decode it at, from the box
        // offered here, which is the render's unless the picture fits the
        // scroll viewport: that is only a JPEG or a PDF's question.
        if Self.isSmallFile(path: path, limit: environment.imageSynchronousDecodeLimit),
            Self.isSmallPicture(
                size, atPath: path,
                reduction: reduction(
                    ofPicture: size, in: (context.availableWidth, context.availableHeight), zoom: environment.imageZoom,
                    environment: environment, state: fileDecodeState(context: context)?.value))
        {
            return size
        }
        let held = Self.cachedPhase(
            of: source, cache: cache, maxPixelCount: environment.imageMaxPixelCount, size: size, nearest: true)
        return held == nil ? nil : size
    }

    /// The phase a measuring render draws for a view no render pass has
    /// loaded, at `reduction` of the picture's size (`size`, from its header):
    /// what the view kept from an earlier one at that reduction, the picture
    /// the cache holds at it, or a small file decoded here
    /// (``smallFilePhase(path:settings:)``), kept by the view unless the cache
    /// keeps it — and, for a large file, the picture the cache holds at any
    /// size. `nil` for a decoded image, a large file the cache does not hold,
    /// or a URL it does not hold.
    func measuredPhase(
        context: RenderContext, reduction: Int, size: (width: Int, height: Int)?
    ) -> ImageLoadingPhase? {
        guard decoded == nil, let stateStorage = context.stateStorage else { return nil }
        let environment = context.environment
        let kept: StateBox<MeasuredPicture> = stateStorage.storage(
            for: StateStorage.StateKey(identity: context.identity, propertyIndex: Self.measuredStateIndex),
            default: MeasuredPicture())
        // A file's key, read again each time, so an edit is seen; `nil` for a
        // URL, which no measure decodes.
        let key: String? = if case .file = source { CachedPicture.key(of: source) } else { nil }
        if let key, let phase = kept.value.phase(for: key), phase.reduction == reduction { return phase }
        let cache = environment.resolvedURLImageCache
        let maxPixelCount = environment.imageMaxPixelCount
        if let cached = Self.cachedPhase(
            of: source, cache: cache, maxPixelCount: maxPixelCount, reduction: reduction, size: size)
        {
            return cached
        }
        guard let key, case .file(let path) = source,
            let small = Self.smallFilePhase(
                path: path,
                settings: LoadSettings(
                    maxPixelCount: maxPixelCount, urlTimeout: 0, urlCache: cache,
                    synchronousDecodeLimit: environment.imageSynchronousDecodeLimit, reduction: reduction,
                    pictureSize: size))
        else {
            return Self.cachedPhase(
                of: source, cache: cache, maxPixelCount: maxPixelCount, reduction: reduction, size: size,
                nearest: true)
        }
        // A picture the cache keeps is found there again, and read back if
        // it is let go; one it does not keep is the view's to keep.
        if case .cached = small {} else { kept.value.keep(small, for: key) }
        return small
    }

    /// What a measure kept for this view's source, let go of: handed to the
    /// render pass, which loads with it rather than decoding the file again,
    /// and holds the pixels from then on.
    func takeMeasuredPhase(context: RenderContext) -> ImageLoadingPhase? {
        let kept: StateBox<MeasuredPicture>? = context.stateStorage?.existingStorage(
            for: StateStorage.StateKey(identity: context.identity, propertyIndex: Self.measuredStateIndex))
        guard let kept, case .file = source, let key = kept.value.key else { return nil }
        defer { kept.value.release() }
        return CachedPicture.key(of: source) == key ? kept.value.phase : nil
    }
}
