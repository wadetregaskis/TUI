//  🖥️ TUI — A Terminal UI framework for Swift
//  _ImageCore+Reduction.swift
//
//  A file's picture kept at the size it is drawn, not the size it is: decoded
//  at a power-of-two fraction of it for the box it is drawn in, and decoded
//  again when the box needs another (owner, 2026-11-09, PICTURES (b)).
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore
import TUIFoundation
import TUIImage

// MARK: - What a View Knows of Its File

/// What a view knows of its file's picture beyond its phase: its size, read
/// from the file's header, and the reduction a task is decoding it at.
///
/// The size is what a picture not yet decoded is laid out as, and what decides
/// how far it can be reduced before it is: a header read, no decode, made once
/// for each version of the file (its cache key). A class changed in place, as
/// ``ImagePixelPin`` is, so neither asks for a frame.
final class FileDecodeState {
    private var key: String?
    private var limit: Int?
    private var size: (width: Int, height: Int)?

    /// The reduction a task started by a change of box is decoding the picture
    /// at, so that a frame wanting the same does not start it again. Set by
    /// the task when it runs, not when it is asked for: a drawing the walk
    /// discards never starts its task, and would leave this saying one runs.
    var loadingReduction: Int?

    /// What the converter reads of each cell under the settings it was last
    /// asked for (``samplesPerCell(characterSet:shapeAware:supersampling:)``).
    private var grid: (characterSet: ASCIICharacterSet, shapeAware: Bool, supersampling: Int?, perCell: (x: Int, y: Int))?

    /// ``ASCIIConverter/samplesPerCell`` for these settings, worked out again
    /// only when they change: a frame asks it of every picture it draws, and a
    /// glyph ramp's levels are sorted out of its whole repertoire to answer.
    func samplesPerCell(
        characterSet: ASCIICharacterSet, shapeAware: Bool, supersampling: Int?
    ) -> (x: Int, y: Int) {
        if let grid, grid.characterSet == characterSet, grid.shapeAware == shapeAware,
            grid.supersampling == supersampling
        {
            return grid.perCell
        }
        let perCell = ASCIIConverter(characterSet: characterSet, shapeAware: shapeAware, supersampling: supersampling)
            .samplesPerCell
        grid = (characterSet, shapeAware, supersampling, perCell)
        return perCell
    }

    /// The picture's size, read with `read` the first time it is asked for
    /// under `key` and `limit` (the file and the pixel limit it was read
    /// under), `nil` where the read failed.
    func size(
        forKey key: String, limit: Int?, read: () -> (width: Int, height: Int)?
    ) -> (width: Int, height: Int)? {
        if self.key != key || self.limit != limit {
            self.key = key
            self.limit = limit
            size = read()
        }
        return size
    }
}

// MARK: - How Far a Picture Is Reduced

extension _ImageCore {
    /// The box holding this view's ``FileDecodeState``.
    func fileDecodeState(context: RenderContext) -> StateBox<FileDecodeState>? {
        context.stateStorage?.storage(
            for: StateStorage.StateKey(identity: context.identity, propertyIndex: Self.fileDecodeStateIndex),
            default: FileDecodeState())
    }

    /// The size of this view's file's picture, whole, read from its header
    /// (``PlatformImageLoader/pictureSize(atPath:maxPixelCount:)``) — `nil` for
    /// a remote URL, an image that came decoded, a file that cannot be read, or
    /// one past the pixel limit, which its load will say.
    func headerSize(context: RenderContext) -> (width: Int, height: Int)? {
        guard decoded == nil, let path = source.filePath, let key = CachedPicture.key(of: source),
            let state = fileDecodeState(context: context)
        else { return nil }
        let limit = context.environment.imageMaxPixelCount
        return state.value.size(forKey: key, limit: limit) {
            try? PlatformImageLoader().pictureSize(atPath: path, maxPixelCount: limit)
        }
    }

    /// Whether this view's picture came from a reloadable file or URL source
    /// (`Image(file:/url:)` or an `AsyncImage`'s load), rather than
    /// app-supplied in-memory pixels.
    var canReduceSource: Bool { decoded == nil || decoded?.isLoad == true }

    /// The reduction this view's picture of `size` pixels is decoded at to be
    /// drawn into `space`, and the size, or 1 and `nil` where its size is not
    /// yet known (a remote URL before its first download) or it came decoded.
    ///
    /// `phase` is the view's, and `lastSource` what it was loaded from: a
    /// phase left from another source says nothing about this one's size.
    func reducedLoad(
        phase: ImageLoadingPhase, lastSource: ImageSource?, space: (width: Int, height: Int), zoom: Double,
        context: RenderContext
    ) -> (reduction: Int, size: (width: Int, height: Int)?) {
        guard canReduceSource else { return (1, nil) }
        let current = lastSource == nil || lastSource == source ? phase : .loading
        // A load that failed has nothing to size until its source changes.
        if case .failure = current { return (1, nil) }
        guard let size = current.pictureSize ?? headerSize(context: context) else { return (1, nil) }
        let reduction = reduction(
            ofPicture: size, in: space, zoom: zoom, environment: context.environment,
            state: fileDecodeState(context: context)?.value)
        return (reduction, size)
    }

    /// A `Sendable` closure that computes the reduction for a remote URL's
    /// picture once its header size has been read from the downloaded bytes.
    func reductionTarget(
        space: (width: Int, height: Int), zoom: Double, context: RenderContext
    ) -> (@Sendable ((width: Int, height: Int)) -> Int)? {
        guard decoded == nil, source.filePath == nil,
            effectiveResizing(in: context.environment)?.slices != true
        else { return nil }
        let environment = context.environment
        let state = fileDecodeState(context: context)?.value
        let perCell = Self.sourcePixelsPerCell(environment: environment, isTemplate: isTemplate, state: state)
        let naturalCellPoints =
            resizing == nil && environment.imageFitTarget == .naturalSize
            ? environment.imageCellPoints : nil
        let stretches = effectiveResizing(in: environment) != nil
        let contentMode = environment.imageContentMode
        let aspectRatio = environment.imageAspectRatio
        let cellAspect = environment.imageCellAspect
        let unboundedWidth = NaturalExtent.isBudget(space.width)
        let unboundedHeight = NaturalExtent.isBudget(space.height)
        return { size in
            let cells: (width: Int, height: Int)
            if let cell = naturalCellPoints, size.width > 0, size.height > 0 {
                func count(_ points: Double, _ cellSize: Double) -> Int {
                    let value = (points / cellSize).rounded()
                    guard value.isFinite else { return 1 }
                    return min(Self.maximumNaturalCells, max(1, Int(clamping: value)))
                }
                let natural = (count(Double(size.width), cell.width), count(Double(size.height), cell.height))
                cells = (Self.zoomed(natural.0, zoom), Self.zoomed(natural.1, zoom))
            } else {
                cells = Self.cellBox(
                    imageSize: size, maxSize: space,
                    stretches: stretches, contentMode: contentMode, aspectRatio: aspectRatio, cellAspect: cellAspect,
                    unbounded: (unboundedWidth, unboundedHeight))
            }
            return Self.reduction(of: size, covering: cells, perCell: perCell)
        }
    }

    /// How far a picture of `size` pixels, drawn into `space` cells at
    /// `zoom`, can be reduced and still have every pixel its drawing reads:
    /// a power of two (``PlatformImageLoader/reduction(of:covering:)``), 1
    /// where it is drawn as large as it is.
    ///
    /// What a drawing reads is the cells the whole picture covers — its
    /// natural box, which a space too small cuts, or the box it is fitted or
    /// filled to — times what each cell reads: the converter's own sample
    /// grid (``ASCIIConverter/samplesPerCell``), which follows the character
    /// set, shape matching and supersampling, so a picture is never drawn from
    /// fewer pixels than the glyphs it becomes can show. Where the terminal
    /// may be sent the picture itself (Kitty, iTerm2, Sixel), a cell reads its
    /// size in the terminal's pixels instead where that is more: the same
    /// rule, a picture's pixels sized to the pixel box it is drawn in, as the
    /// transmission already sizes what it sends (``pixelSize(of:fitting:)``).
    ///
    /// Never reduced: an image in slices, whose caps are cut in its own
    /// pixels, or one that came already decoded.
    func reduction(
        ofPicture size: (width: Int, height: Int), in space: (width: Int, height: Int), zoom: Double,
        environment: EnvironmentValues, state: FileDecodeState? = nil
    ) -> Int {
        guard canReduceSource, effectiveResizing(in: environment)?.slices != true else { return 1 }
        let cells = wholeCells(ofPixels: size, in: space, zoom: zoom, environment: environment)
        let perCell = Self.sourcePixelsPerCell(environment: environment, isTemplate: isTemplate, state: state)
        return Self.reduction(of: size, covering: cells, perCell: perCell)
    }

    /// What one cell reads of a picture: the converter's sample grid for the environment's character set, shape
    /// matching and supersampling (from `state`, which remembers it, where there is one), or the terminal's
    /// cell in pixels where that is more and the terminal may be sent the picture itself.
    ///
    /// "May be sent the picture itself" is `KittyGraphics.isSupported`, which is set for a terminal that draws
    /// pictures by whichever protocol, with graphics on in the environment and a store to send through; never
    /// for a template image, which is drawn in glyphs.
    static func sourcePixelsPerCell(
        environment: EnvironmentValues, isTemplate: Bool, state: FileDecodeState? = nil
    ) -> (x: Int, y: Int) {
        let characterSet = environment.imageCharacterSet
        let shapeAware = environment.imageShapeAware
        let supersampling = environment.imageSupersampling
        var perCell =
            state?.samplesPerCell(characterSet: characterSet, shapeAware: shapeAware, supersampling: supersampling)
            ?? ASCIIConverter(characterSet: characterSet, shapeAware: shapeAware, supersampling: supersampling)
            .samplesPerCell
        if !isTemplate, KittyGraphics.isSupported, environment.terminalGraphics, environment.terminalImageStore != nil {
            let cell = Self.boundedCellPixels(environment.imageCellPixels)
            perCell = (max(perCell.x, cell.width), max(perCell.y, cell.height))
        }
        return perCell
    }

    /// The power-of-two reduction (``PlatformImageLoader/reduction(of:covering:)``) that still leaves a picture
    /// of `size` pixels `cells` × `perCell` of them: a product past `Int` asks for as many as there can be.
    nonisolated static func reduction(
        of size: (width: Int, height: Int), covering cells: (width: Int, height: Int), perCell: (x: Int, y: Int)
    ) -> Int {
        let neededWidth = cells.width.multipliedReportingOverflow(by: perCell.x)
        let neededHeight = cells.height.multipliedReportingOverflow(by: perCell.y)
        return PlatformImageLoader.reduction(
            of: size,
            covering: (
                neededWidth.overflow ? .max : neededWidth.partialValue,
                neededHeight.overflow ? .max : neededHeight.partialValue
            ))
    }

    /// The cells a picture of `size` pixels is drawn across whole in `space`
    /// at `zoom`: ``drawing(_:laidOutAs:in:zoom:environment:)``'s box, before
    /// any cut — its natural box zoomed, or the box it fits or fills.
    func wholeCells(
        ofPixels size: (width: Int, height: Int), in space: (width: Int, height: Int), zoom: Double,
        environment: EnvironmentValues
    ) -> (width: Int, height: Int) {
        if let natural = naturalBox(ofPixels: size, in: environment) {
            return (Self.zoomed(natural.width, zoom), Self.zoomed(natural.height, zoom))
        }
        return Self.cellBox(
            imageWidth: size.width, imageHeight: size.height, maxWidth: space.width, maxHeight: space.height,
            stretches: effectiveResizing(in: environment) != nil, contentMode: environment.imageContentMode,
            aspectRatio: environment.imageAspectRatio, cellAspect: environment.imageCellAspect)
    }
}

// MARK: - Decoding at a Size

extension _ImageCore {
    /// The file at `path` loaded at `settings.reduction` of its size, through
    /// the cache, which keeps each reduction under its own key
    /// (``CachedPicture/key(of:reducedBy:)``).
    ///
    /// - Throws: `ImageLoadError` if the file cannot be read, decoded, or is
    ///   past the pixel limit.
    nonisolated static func decodeFile(
        path: String, source: ImageSource? = nil, settings: LoadSettings
    ) throws -> FinishedLoad {
        let source = source ?? ImageSource.file(path)
        guard settings.reduction > 1 else {
            let image = try PlatformImageLoader().loadImage(
                from: path, cache: settings.urlCache, maxPixelCount: settings.maxPixelCount)
            return FinishedLoad(phase: .loaded(image, from: source, cache: settings.urlCache), pixels: image)
        }
        // The file's as it is before it is read, as
        // `PlatformImageLoader.loadImage(from:cache:maxPixelCount:)` has it.
        let key = CachedPicture.key(of: source, reducedBy: settings.reduction)
        // A picture the cache holds at this size, whose size the view read from
        // the header within the limit: no decode.
        if let size = settings.pictureSize, let key, let held = settings.urlCache?.get(key) {
            return FinishedLoad(
                phase: .loaded(held, from: source, cache: settings.urlCache, size: size, reduction: settings.reduction),
                pixels: held)
        }
        let picture = try PlatformImageLoader().loadImage(
            from: path, maxPixelCount: settings.maxPixelCount, reducedBy: settings.reduction)
        var image = picture.image
        if let cache = settings.urlCache, let key {
            // Another load's, if one filed it while this one decoded.
            image = cache.keep(key, image: image)
        }
        let size = (width: picture.width, height: picture.height)
        return FinishedLoad(
            phase: .loaded(image, from: source, cache: settings.urlCache, size: size, reduction: settings.reduction),
            pixels: image)
    }

    /// ``decodeFile(path:source:settings:)`` in a task: joined with any other load of
    /// the file at this size through the same cache under way, so views
    /// showing one large file decode it once
    /// (``URLImageCache/joinedLoad(_:maxPixelCount:load:)``).
    ///
    /// A picture decoded small is joined only where its size was read from
    /// its header, which every caller then has; one decoded whole is checked
    /// against this caller's limit, as a cache hit is.
    ///
    /// - Throws: `ImageLoadError` if the file cannot be read, decoded, or is
    ///   past the pixel limit; `CancellationError` if the task was cancelled
    ///   while it waited on another's load.
    nonisolated static func decodeFileJoined(
        path: String, source: ImageSource? = nil, settings: LoadSettings
    ) async throws -> FinishedLoad {
        let source = source ?? ImageSource.file(path)
        let size = settings.reduction > 1 ? settings.pictureSize : nil
        guard let cache = settings.urlCache, settings.reduction == 1 || size != nil,
            let key = CachedPicture.key(of: source, reducedBy: settings.reduction)
        else { return try decodeFile(path: path, source: source, settings: settings) }
        let maxPixelCount = settings.maxPixelCount
        let reduction = settings.reduction
        let image = try await cache.joinedLoad(key, maxPixelCount: maxPixelCount) {
            let loader = PlatformImageLoader()
            guard reduction > 1 else { return try loader.loadImage(from: path, maxPixelCount: maxPixelCount) }
            return try loader.loadImage(from: path, maxPixelCount: maxPixelCount, reducedBy: reduction).image
        }
        if size == nil, let limit = maxPixelCount, image.width * image.height > limit {
            throw ImageLoadError.imageTooLarge(pixelCount: image.width * image.height, limit: limit)
        }
        return FinishedLoad(
            phase: .loaded(image, from: source, cache: cache, size: size, reduction: reduction), pixels: image)
    }

    /// Downloads (or reuses cached encoded bytes for) a remote URL and decodes
    /// it at the power-of-two reduction covering its box, filing both the
    /// encoded bytes and the reduced decode in `settings.urlCache`.
    nonisolated static func decodeURLJoined(urlString: String, settings: LoadSettings) async throws -> FinishedLoad {
        let source = ImageSource.url(urlString)
        let cache = settings.urlCache
        let maxPixelCount = settings.maxPixelCount
        // Honour a whole image pre-populated directly in the cache (e.g.
        // callers/tests that called `cache.set(url, image:)` without encoded
        // bytes on hand).
        if let cache, cache.encodedData(urlString) == nil, let whole = cache.entry(urlString)?.image {
            if let limit = maxPixelCount, whole.width * whole.height > limit {
                throw ImageLoadError.imageTooLarge(pixelCount: whole.width * whole.height, limit: limit)
            }
            return FinishedLoad(phase: .loaded(whole, from: source, cache: cache), pixels: whole)
        }
        let data: Data
        if let cache {
            let timeout = settings.urlTimeout
            let byteLimit = settings.maxDownloadByteCount
            data = try await cache.joinedDownload(urlString) {
                try await PlatformImageLoader.downloadBytes(
                    fromURL: urlString, timeout: timeout, byteLimit: byteLimit)
            }
        } else {
            data = try await PlatformImageLoader.downloadBytes(
                fromURL: urlString, timeout: settings.urlTimeout, byteLimit: settings.maxDownloadByteCount)
        }
        let loader = PlatformImageLoader()
        let size = try loader.pictureSize(of: data, maxPixelCount: maxPixelCount)
        // Tiny pictures (<= 4 KiB whole RGBA) decode whole without paying for
        // reduction or keeping separate `#1/n` cache entries.
        let reduction =
            size.width * size.height <= 1_024 ? 1 : (settings.reductionForSize?(size) ?? settings.reduction)
        let key = PlatformImageLoader.reducedKey(urlString, by: reduction)
        let image: RGBAImage
        if let cache {
            image = try await cache.joinedLoad(key, maxPixelCount: maxPixelCount) {
                try PlatformImageLoader().loadImage(
                    from: data, maxPixelCount: maxPixelCount, reducedBy: reduction
                ).image
            }
        } else {
            image = try loader.loadImage(from: data, maxPixelCount: maxPixelCount, reducedBy: reduction).image
        }
        return FinishedLoad(
            phase: .loaded(image, from: source, cache: cache, size: size, reduction: reduction), pixels: image)
    }

    /// Loads the picture again at `settings.reduction`, its box needing
    /// another size than the one it holds: from the cache, or decoded on this
    /// frame for a small file, or in a task for a larger file or a URL (which
    /// decodes from cached encoded bytes without hitting the network again),
    /// the view drawing what it holds — scaled — until it lands.
    ///
    /// Both ways: a picture drawn larger needs more pixels than it holds, and
    /// one drawn smaller keeps fewer than it holds. Only across a power of
    /// two (``PlatformImageLoader/reduction(of:covering:)``), and the cache
    /// keeps each size it has decoded, so a box moving back and forth across
    /// one finds its pixels there.
    func reloadAtNewSize(
        settings: LoadSettings, phaseBox: StateBox<ImageLoadingPhase>, state: FileDecodeState,
        lifecycle: LifecycleManager, token: String, pin: ImagePixelPin?
    ) {
        guard state.loadingReduction != settings.reduction else { return }
        if let landed = Self.cachedPhase(
            of: source, cache: settings.urlCache, maxPixelCount: settings.maxPixelCount,
            reduction: settings.reduction, size: settings.pictureSize)
            ?? source.filePath.flatMap({ Self.smallFilePhase(path: $0, settings: settings) })
        {
            lifecycle.cancelTask(token: token)
            state.loadingReduction = nil
            phaseBox.value = landed
            return
        }
        let source = self.source
        let reduction = settings.reduction
        lifecycle.startTask(token: token, priority: .userInitiated) {
            await MainActor.run { state.loadingReduction = reduction }
            guard let loaded = await Self.loadPhase(source: source, settings: settings) else { return }
            await MainActor.run {
                // As the first load's: a cancellation that arrives during the
                // hop is honoured here, last, before the write.
                guard !Task.isCancelled else { return }
                state.loadingReduction = nil
                pin?.hold(loaded)
                phaseBox.value = loaded.phase
            }
        }
    }
}
