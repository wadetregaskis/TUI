//  🖥️ TUI — A Terminal UI framework for Swift
//  AsyncImage.swift
//
//  SwiftUI's `AsyncImage`: an image loaded from a URL, with the loading,
//  success and failure phases handed to the app's own content.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Synchronization
import TUICore
import TUIFoundation
import TUIImage
import TUIView

// MARK: - Phase

/// How far an ``AsyncImage``'s load has got — mirrors SwiftUI's
/// `AsyncImagePhase`.
public enum AsyncImagePhase: Sendable {
    /// Nothing has loaded yet, or there is no URL to load.
    case empty

    /// The image has loaded.
    case success(Image)

    /// The image could not be loaded, for the reason given.
    case failure(any Error)

    /// The image once it has loaded, and `nil` until then or if it failed.
    public var image: Image? {
        if case .success(let image) = self { return image }
        return nil
    }

    /// Why the image could not be loaded, or `nil` if it has not failed.
    public var error: (any Error)? {
        if case .failure(let error) = self { return error }
        return nil
    }
}

/// Pixels already decoded, carried by an ``Image``'s picture
/// (``Image/init(_:decoded:)``) so it draws them rather than loading its
/// source again. A reference, so an `Image` carrying one
/// stays cheap to copy.
///
/// `@unchecked` for ``owner`` and `draw` alone, both set once when it is made.
/// `owner` is any object, a `CGImage` or an `NSImage` (whose `Sendable`
/// conformance its SDK marks unavailable), and it is only compared and kept
/// alive here, never called. `draw` is a closure that captures it, run wherever
/// `pixels` is first asked for: main-actor work in practice, views being built
/// and drawn there. The drawn-out pixels and a load's own pixels are each
/// behind a lock, so nothing here relies on that.
package final class _DecodedImage: @unchecked Sendable {  // swiftlint:disable:this concurrency_escape
    /// What the pixels are drawn out of — a `CGImage` or an `NSImage` — or
    /// `nil` for pixels handed over as they are.
    ///
    /// Its address names the picture in the image's source, and a freed
    /// address can come straight back for a different picture. So the view
    /// keeps the owner it last drew for as long as it keeps that source, and
    /// no other picture can take the address while it does.
    package let owner: AnyObject?

    private let drawn: Mutex<RGBAImage?>
    private let draw: () -> RGBAImage

    /// Where the image cache keeps these pixels, when it is the cache that
    /// keeps them — an ``AsyncImage``'s load — or `nil` for pixels held here.
    /// Then nothing here holds them: the view drawing them holds them while it
    /// draws (``ImagePixelPin``), and reads them back from `cache` after.
    let cachedPicture: CachedPicture?
    /// The reduced picture these pixels come from, when decoded small without a
    /// cache keeping them (so the view still knows the picture's full size).
    let reducedPicture: ReducedPicture?
    private let cache: URLImageCache?

    /// Non-nil when this wrapper represents a scaled uncompiled asset-catalogue
    /// file whose pixels live in the environment's bounded ``URLImageCache``
    /// rather than being retained on this object for the life of the process.
    let catalogFilePath: String?

    /// The load's own pixels, kept until the view has first drawn them, and
    /// then let go (``letGoOfLandedPixels()``): between a load and the frame
    /// that draws it, the cache can file another decode over this one or evict
    /// it, and nothing would load it again.
    ///
    /// Behind a lock, as `drawn` is, rather than on the main actor: the view
    /// that draws a load reads and lets go of them on the main actor today,
    /// but ``pixels`` is nonisolated, as is everything that asks it, and this
    /// class is `Sendable`. A lock nobody contends costs a few nanoseconds a
    /// read; main-actor accessors would have taken `pixels` and its callers
    /// with them.
    private let landedPixels: Mutex<RGBAImage?>

    /// How the pixels become the image's size in points: SwiftUI's natural
    /// size for an image that is not resizable.
    package enum PointSizing: Equatable, Sendable {
        /// Pixels per point — a `CGImage`'s `scale:`, an `AsyncImage`'s.
        case scale(Double)

        /// The size in points, whatever the pixels — an `NSImage`'s `size`.
        case points(width: Double, height: Double)
    }

    /// How the pixels become points. A scale of 1 — a pixel a point — unless
    /// the image was made with another.
    package let pointSizing: PointSizing

    /// Whether these are the pixels of what the image's source names, loaded
    /// from it by an ``AsyncImage``, so that a file's frames can play in their
    /// place. Pixels an app hands over have a source that is only a name.
    let isLoad: Bool

    /// Pixels already decoded, at `scale` pixels per point: an app's, or an
    /// ``AsyncImage``'s load that the cache doesn't keep (`isLoad`).
    init(_ pixels: RGBAImage, scale: Double = 1, isLoad: Bool = false) {
        self.isLoad = isLoad
        self.owner = nil
        self.drawn = Mutex(pixels)
        self.landedPixels = Mutex(nil)
        self.draw = { pixels }
        self.pointSizing = .scale(Self.sanitized(scale))
        self.cachedPicture = nil
        self.reducedPicture = nil
        self.cache = nil
        self.catalogFilePath = nil
    }

    /// A reduced picture decoded without a cache keeping it, at `scale` pixels
    /// per point — an ``AsyncImage``'s load when the cache limit is zero or
    /// smaller than the picture.
    init(reduced picture: ReducedPicture, scale: Double = 1) {
        self.isLoad = true
        self.owner = nil
        self.drawn = Mutex(picture.image)
        self.landedPixels = Mutex(nil)
        self.draw = { picture.image }
        self.pointSizing = .scale(Self.sanitized(scale))
        self.cachedPicture = nil
        self.reducedPicture = picture
        self.cache = nil
        self.catalogFilePath = nil
    }

    /// The picture `cache` keeps as `picture`, at `scale` pixels per point —
    /// an ``AsyncImage``'s load. Its owner is the decode: a new load is a new
    /// picture to the view that keeps its owner.
    ///
    /// - Parameter landedPixels: The pixels the load decoded, held here until
    ///   the view has drawn them.
    init(cached picture: CachedPicture, in cache: URLImageCache?, scale: Double = 1, landedPixels: RGBAImage? = nil) {
        self.isLoad = true
        self.owner = picture.decode
        self.drawn = Mutex(nil)
        self.landedPixels = Mutex(landedPixels)
        // Empty once the cache has let the decode go: the view drawing it reads
        // the phase (``phase``), and never asks for these then.
        self.draw = { picture.pixels(in: cache) ?? RGBAImage(width: 0, height: 0, pixels: []) }
        self.pointSizing = .scale(Self.sanitized(scale))
        self.cachedPicture = picture
        self.reducedPicture = nil
        self.cache = cache
        self.catalogFilePath = nil
    }

    /// Pixels drawn out of `owner` by `draw`, the first time they are wanted,
    /// sized in points as `pointSizing` says.
    package init(owner: AnyObject, pointSizing: PointSizing = .scale(1), draw: @escaping () -> RGBAImage) {
        self.isLoad = false
        self.owner = owner
        self.drawn = Mutex(nil)
        self.landedPixels = Mutex(nil)
        self.draw = draw
        self.cachedPicture = nil
        self.reducedPicture = nil
        self.cache = nil
        self.catalogFilePath = nil
        switch pointSizing {
        case .scale(let scale): self.pointSizing = .scale(Self.sanitized(scale))
        case .points: self.pointSizing = pointSizing
        }
    }

    /// A scaled uncompiled asset-catalogue file whose pixels are loaded on
    /// demand into the environment's bounded ``URLImageCache`` instead of being
    /// held permanently on this object.
    init(catalogFilePath: String, owner: AnyObject, scale: Double, draw: @escaping () -> RGBAImage) {
        self.isLoad = false
        self.owner = owner
        self.drawn = Mutex(nil)
        self.landedPixels = Mutex(nil)
        self.draw = draw
        self.pointSizing = .scale(Self.sanitized(scale))
        self.cachedPicture = nil
        self.reducedPicture = nil
        self.cache = nil
        self.catalogFilePath = catalogFilePath
    }

    /// The image's size in points, given its pixels.
    func pointSize(of pixels: RGBAImage) -> (width: Double, height: Double) {
        pointSize(width: pixels.width, height: pixels.height)
    }

    /// The image's size in points, given its size in pixels.
    func pointSize(width pixelWidth: Int, height pixelHeight: Int) -> (width: Double, height: Double) {
        switch pointSizing {
        case .scale(let scale):
            return (Double(pixelWidth) / scale, Double(pixelHeight) / scale)
        case .points(let width, let height):
            guard width.isFinite, height.isFinite, width > 0, height > 0 else {
                return (Double(pixelWidth), Double(pixelHeight))
            }
            return (width, height)
        }
    }

    /// The phase a view drawing this image starts in: loaded, its pixels
    /// held here, or kept by the cache.
    var phase: ImageLoadingPhase {
        if let cachedPicture { return .cached(cachedPicture) }
        if let reducedPicture { return .reduced(reducedPicture) }
        return .success(pixels)
    }

    /// The load's own pixels of `picture`, until the view has first drawn them.
    func landedPixels(of picture: CachedPicture) -> RGBAImage? {
        cachedPicture?.decode === picture.decode ? landedPixels.withLock { $0 } : nil
    }

    /// The view has its own hold on the pixels now, or has gone without
    /// drawing them: from here the cache keeps them.
    func letGoOfLandedPixels() {
        landedPixels.withLock { $0 = nil }
    }

    /// Resolves a scaled catalogue image's loading phase through `cache`,
    /// decoding on a miss and filing the pixels under the cache's byte limit
    /// rather than retaining them on this wrapper.
    func catalogPhase(in cache: URLImageCache?) -> ImageLoadingPhase {
        guard let catalogFilePath else { return phase }
        let key = PlatformImageLoader.cacheKey(forFile: catalogFilePath, reducedBy: 1)
            ?? "\(pointSizing)@\(catalogFilePath)"
        if let cache, let entry = cache.entry(key) {
            return .cached(
                CachedPicture(
                    key: key, decode: entry.decode, width: entry.image.width, height: entry.image.height,
                    source: .file(catalogFilePath)))
        }
        let image = draw()
        if let cache, image.width > 0, image.height > 0 {
            cache.set(key, image: image)
            if let entry = cache.entry(key), DecodedPixels(entry.image) == DecodedPixels(image) {
                return .cached(
                    CachedPicture(
                        key: key, decode: entry.decode, width: image.width, height: image.height,
                        source: .file(catalogFilePath)))
            }
        }
        return .success(image)
    }

    /// These pixels at `scale` pixels per point: the same pixels, shared, and
    /// this image itself where the scale is the one it has.
    func scaled(_ scale: Double) -> _DecodedImage {
        guard pointSizing != .scale(Self.sanitized(scale)) else { return self }
        if let catalogFilePath, let owner {
            return _DecodedImage(catalogFilePath: catalogFilePath, owner: owner, scale: scale, draw: draw)
        }
        if let cachedPicture {
            return _DecodedImage(
                cached: cachedPicture, in: cache, scale: scale, landedPixels: landedPixels.withLock { $0 })
        }
        if let reducedPicture {
            return _DecodedImage(reduced: reducedPicture, scale: scale)
        }
        return _DecodedImage(pixels, scale: scale, isLoad: isLoad)
    }

    /// A scale that is finite and positive, or 1. SwiftUI's own is a
    /// `CGFloat` the app passes; nothing stops it being zero.
    package static func sanitized(_ scale: Double) -> Double {
        scale.isFinite && scale > 0 ? scale : 1
    }

    /// The pixels.
    package var pixels: RGBAImage {
        // Read back each time from the cache that keeps them, never kept here.
        if cachedPicture != nil { return landedPixels.withLock { $0 } ?? draw() }
        // Scaled asset-catalogue files route through URLImageCache in views;
        // direct reads decode on demand without retaining pixels permanently.
        if catalogFilePath != nil { return draw() }
        if let kept = drawn.withLock({ $0 }) { return kept }
        // Outside the lock: decoding is slow, and drawing out an app's picture
        // runs AppKit's code. Two threads asking at once draw the same pixels.
        let pixels = draw()
        drawn.withLock { $0 = pixels }
        return pixels
    }
}

/// Why an ``AsyncImage`` could not load its image, in the words of the
/// ``ImageLoadError`` it came from. A `LocalizedError`, as that is, because
/// `localizedDescription` is what an app reads: without it, Foundation reads
/// "TUIBitmaps.AsyncImageLoadError error 1".
struct AsyncImageLoadError: LocalizedError, CustomStringConvertible {
    let description: String

    var errorDescription: String? { description }
}

// MARK: - AsyncImage

/// A view that asynchronously loads and displays an image — mirrors SwiftUI's
/// `AsyncImage`.
///
/// ```swift
/// AsyncImage(url: URL(string: "https://example.com/icon.png")) { image in
///     image.resizable()
/// } placeholder: {
///     ProgressView()
/// }
/// .frame(width: 20, height: 10)
/// ```
///
/// The image loads through the same loader and per-session cache as
/// `Image(.url(_:))`, and draws the same way. Its natural size is its pixels
/// over `scale`, in points, as SwiftUI's is — so an image made for a Retina
/// display, loaded at `scale: 2`, is half its pixel count in points (see the
/// ``Image`` type's *Sizing*).
nonisolated public struct AsyncImage<Content: View>: View {
    let url: URL?
    let scale: Double
    let transaction: Transaction
    let content: (AsyncImagePhase) -> Content

    /// Loads and displays an image from the specified URL, drawing nothing
    /// until it loads, and nothing if it fails.
    ///
    /// - Parameters:
    ///   - url: The URL of the image to display, or `nil` for none.
    ///   - scale: The scale the image was made for: pixels per point.
    public init(url: URL?, scale: CGFloat = 1) where Content == _AsyncImageDefaultContent {
        self.url = url
        self.scale = Double(scale)
        self.transaction = Transaction()
        self.content = { _AsyncImageDefaultContent(phase: $0) }
    }

    /// Loads the image at `url` and shows it through `content`, with
    /// `placeholder` in its place until it arrives.
    ///
    /// - Parameters:
    ///   - url: The URL of the image to display, or `nil` for none.
    ///   - scale: The scale the image was made for: pixels per point.
    ///   - content: A closure that takes the loaded image and returns the view
    ///     to show.
    ///   - placeholder: A closure that returns the view to show until the load
    ///     succeeds — and after it fails.
    public init<I: View, P: View>(
        url: URL?, scale: CGFloat = 1, @ViewBuilder content: @escaping (Image) -> I,
        @ViewBuilder placeholder: @escaping () -> P
    ) where Content == ConditionalView<I, P> {
        self.url = url
        self.scale = Double(scale)
        self.transaction = Transaction()
        self.content = { phase in
            if let image = phase.image { return .trueContent(content(image)) }
            return .falseContent(placeholder())
        }
    }

    /// Loads the image at `url`, and shows whatever `content` makes of each
    /// step of the load: nothing yet, the image, or the error.
    ///
    /// - Parameters:
    ///   - url: The URL of the image to display, or `nil` for none.
    ///   - scale: The scale the image was made for: pixels per point.
    ///   - transaction: The animation, if any, that each change of phase is
    ///     made under.
    ///   - content: A closure that takes the load phase and returns the view to
    ///     show for it.
    public init(
        url: URL?, scale: CGFloat = 1, transaction: Transaction = Transaction(),
        @ViewBuilder content: @escaping (AsyncImagePhase) -> Content
    ) {
        self.url = url
        self.scale = Double(scale)
        self.transaction = transaction
        self.content = content
    }

    @MainActor public var body: some View {
        _AsyncImageCore(url: url, scale: scale, transaction: transaction, content: content)
    }
}

/// What a plain `AsyncImage(url:)` draws: the image once it loads, and
/// nothing before or after a failure.
nonisolated public struct _AsyncImageDefaultContent: View {
    let phase: AsyncImagePhase

    @MainActor public var body: some View {
        if let image = phase.image {
            image
        }
    }
}

// MARK: - Core

/// The async image core's state slots, out of the generic type, which cannot
/// hold static stored properties.
private enum AsyncImageStateIndex {
    static let phase = 0
    static let lastURL = 1
}

/// The load: the phase kept at the view's identity, a load started when the
/// view first appears (and again when its URL changes), and the app's content
/// for the current phase drawn as its child.
private struct _AsyncImageCore<Content: View>: View, Renderable, Layoutable {
    let url: URL?
    let scale: Double
    let transaction: Transaction
    let content: (AsyncImagePhase) -> Content

    private typealias StateIndex = AsyncImageStateIndex

    /// The phase as stored: pixels rather than an `Image`, so a later frame
    /// makes the image afresh from what was loaded.
    enum Stored: Sendable {
        case empty
        case loaded(_DecodedImage, String)
        case failed(String)
    }

    var body: Never { fatalError("_AsyncImageCore renders via Renderable") }

    private func phase(_ stored: Stored) -> AsyncImagePhase {
        switch stored {
        case .empty:
            return .empty
        case .loaded(let pixels, let address):
            // The scale in the name as well as in the sizing, so the image at
            // another scale is another image to a memo that compares them.
            let scale = _DecodedImage.sanitized(scale)
            return .success(Image(.url(scale == 1 ? address : "\(address)#@\(scale)x"), decoded: pixels.scaled(scale)))
        case .failed(let message):
            return .failure(AsyncImageLoadError(description: message))
        }
    }

    private func stored(_ context: RenderContext) -> StateBox<Stored>? {
        context.stateStorage?.storage(
            for: StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.phase),
            default: Stored.empty)
    }

    private func childContext(_ context: RenderContext) -> RenderContext {
        context.withChildIdentity(type: Content.self, index: 0)
    }

    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        let current = stored(context)?.value ?? .empty
        let child = childContext(context)
        return measureChild(built(phase(current), child), proposal: proposal, context: child)
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        guard let box = stored(context) else {
            let child = childContext(context)
            return TUIView.renderToBuffer(built(.empty, child), context: child)
        }
        // Kept from frame to frame, as any view's state is while it is drawn:
        // without this the pass drops the boxes, the next frame reads a new URL,
        // and the load is cancelled and started again for ever.
        context.stateStorage?.markActive(context.identity)
        if !context.isMeasuring, let lifecycle = context.environment.lifecycle {
            // A render-pass side effect, declared as `Image`'s own load is,
            // but for a frame that only says the image is there
            // (`manageLoad`).
            manageLoad(box: box, lifecycle: lifecycle, context: context)
        }
        let child = childContext(context)
        return TUIView.renderToBuffer(built(phase(box.value), child), context: child)
    }

    /// The content for `phase`, built under observation tracking at `child`,
    /// where it is drawn: the closure is the content's body, deferred until
    /// the phase is known, so what it reads asks for a frame as a body's read
    /// does (as a `GeometryReader`'s closure).
    private func built(_ phase: AsyncImagePhase, _ child: RenderContext) -> Content {
        observingBodyClosure(of: Self.self, context: child) { content(phase) }
    }

    /// Starts the load on first appearance or a new URL, publishes its result
    /// under the transaction, and cancels it when the view disappears.
    /// Whether a load has landed, as a picture or a failure.
    private static func hasLanded(_ stored: Stored) -> Bool {
        if case .empty = stored { return false }
        return true
    }

    private func manageLoad(box: StateBox<Stored>, lifecycle: LifecycleManager, context: RenderContext) {
        let token = "async-image-\(context.identity.path)"
        let lastURLBox: StateBox<URL?> = (context.stateStorage ?? StateStorage()).storage(
            for: StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.lastURL),
            default: nil)
        let changes = lastURLBox.value != url
        if changes {
            lifecycle.cancelTask(token: token)
            lifecycle.resetAppearance(token: token)
            if case .empty = box.value {} else { box.value = .empty }
            lastURLBox.value = url
        }
        guard !lifecycle.hasAppeared(token: token) else {
            // Loaded or failed, with the same URL, a frame only says the image
            // is there, its disappear handler registered on its first: as
            // presence a memo can say again, so the image's row can be kept.
            // Still loading, the load's landing writes the phase, so the frame
            // must run.
            if !changes, Self.hasLanded(box.value) {
                context.recordPresence(token: token)
            } else {
                context.environment.volatileReadTracker?.recordRenderSideEffect()
                _ = lifecycle.recordAppear(token: token) {}
            }
            return
        }
        context.environment.volatileReadTracker?.recordRenderSideEffect()
        _ = lifecycle.recordAppear(token: token) {}
        lifecycle.registerDisappear(token: token) { [lifecycle] in
            lifecycle.cancelTask(token: token)
            // Gone before it drew them: a row's state outlives it, and must not
            // keep its pixels (``ImagePixelPin``).
            if case .loaded(let image, _) = box.value { image.letGoOfLandedPixels() }
        }
        guard let url else { return }
        let address = url.absoluteString
        let reductionForSize = Self.initialReductionTarget(context: context)
        let settings = _ImageCore.LoadSettings(
            maxPixelCount: context.environment.imageMaxPixelCount,
            urlTimeout: context.environment.imageURLTimeout,
            urlCache: context.environment.resolvedURLImageCache,
            maxDownloadByteCount: context.environment.imageMaxDownloadByteCount,
            reductionForSize: reductionForSize)
        let transaction = self.transaction
        let scale = self.scale
        lifecycle.startTask(token: token, priority: .userInitiated) {
            guard let loaded = await _ImageCore.loadPhase(
                source: .url(address), settings: settings)
            else { return }
            await MainActor.run {
                // As `Image`'s load: a cancellation that arrives during the hop
                // is honoured here, last, before the write.
                guard !Task.isCancelled else { return }
                let next: Stored
                switch loaded.phase {
                case .success(let pixels): next = .loaded(_DecodedImage(pixels, scale: scale, isLoad: true), address)
                case .reduced(let picture):
                    next = .loaded(_DecodedImage(reduced: picture, scale: scale), address)
                case .cached(let picture):
                    next = .loaded(
                        _DecodedImage(cached: picture, in: settings.urlCache, scale: scale, landedPixels: loaded.pixels),
                        address)
                case .failure(let message): next = .failed(message)
                case .loading: return
                }
                withTransaction(transaction) { box.value = next }
            }
        }
    }

    /// Power-of-two reduction covering `AsyncImage`'s own box when bounded
    /// and not sizing at natural points; `_ImageCore` still re-decodes from
    /// cached encoded bytes if the rendered `Image` needs a finer size.
    private static func initialReductionTarget(
        context: RenderContext
    ) -> (@Sendable ((width: Int, height: Int)) -> Int)? {
        let width = context.availableWidth
        let height = context.availableHeight
        let env = context.environment
        guard width > 0, height > 0, !isNaturalExtentBudget(width), !isNaturalExtentBudget(height),
            env.imageCellPoints == nil
        else { return nil }
        var perCell = ASCIIConverter(
            characterSet: env.imageCharacterSet, shapeAware: env.imageShapeAware,
            supersampling: env.imageSupersampling
        ).samplesPerCell
        if KittyGraphics.isSupported, env.terminalGraphics, env.terminalImageStore != nil {
            let cell = _ImageCore.boundedCellPixels(env.imageCellPixels)
            perCell = (max(perCell.x, cell.width), max(perCell.y, cell.height))
        }
        let cellAspect = env.imageCellAspect
        let finalPerCell = perCell
        return { size in
            let cells = _ImageCore.cellBox(
                imageSize: size, maxSize: (width, height),
                stretches: false, contentMode: .fit, aspectRatio: nil, cellAspect: cellAspect,
                unbounded: (false, false))
            let neededWidth = cells.width.multipliedReportingOverflow(by: finalPerCell.x)
            let neededHeight = cells.height.multipliedReportingOverflow(by: finalPerCell.y)
            return PlatformImageLoader.reduction(
                of: size,
                covering: (
                    neededWidth.overflow ? .max : neededWidth.partialValue,
                    neededHeight.overflow ? .max : neededHeight.partialValue
                ))
        }
    }
}
