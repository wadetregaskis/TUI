//  🖥️ TUI — A Terminal UI framework for Swift
//  _ImageCore+Animation.swift
//
//  A file of several frames plays by itself: its frames decoded once in the
//  background, the one showing chosen by the frame clock, and a wake asked for
//  the next, re-declared only while the view is drawn. On a terminal that plays
//  frames by itself, its first pass goes that way and the terminal does the rest
//  (`TerminalImageStore+Playback.swift`).
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore
import TUIFoundation
import TUIImage

// MARK: - Playback

/// What one view's playing picture holds: its frames, when they started, and
/// what it has made of them. A class changed in place, as ``ImagePixelPin`` is,
/// so a frame's bookkeeping asks for no further frame.
///
/// **What it can hold.** The frames, at most ``AnimatedImageDecoder/byteBudget``
/// (``FramePlan``), shared with every other view playing the file through the
/// same image cache (``SharedAnimations``). Their glyph conversions, at most ``artByteBudget``. In the
/// terminal, which keeps each frame it was sent, at most ``terminalByteBudget``
/// of pixels and here ``placedFrameBudget`` of what the store remembers of them;
/// a frame past those is sent again each time it comes round, as one picture
/// replacing the last. All of it goes when the view disappears
/// (``stop(token:lifecycle:store:)``).
final class ImageAnimationPlayback {
    /// The most bytes of glyph conversions kept across the frames. Past it a
    /// frame is converted each time it shows.
    static let artByteBudget = 16 << 20

    /// The most bytes of pixels left in the terminal: a fifth of kitty's default
    /// quota for one image store, for one picture.
    static let terminalByteBudget = 64 << 20

    /// The most bytes the image store keeps here for the frames in the terminal.
    static let placedFrameBudget = 16 << 20

    /// What the store keeps of a picture per cell: its small copy
    /// (`DerivedImages`, 32 bytes) and a placeholder cell's spelling.
    private static let placedBytesPerCell = 48

    fileprivate enum Progress {
        /// Not looked at since it appeared.
        case unasked
        /// Worth decoding, once it is known to be shown.
        case candidate
        case decoding
        /// One picture, or none a decoder here can play.
        case still
        /// The frames, which every view playing the file shares
        /// (``SharedAnimations``).
        case ready(SharedAnimation)
    }

    fileprivate var progress = Progress.unasked
    /// The reduction an in-flight decode task is decoding at, so a frame
    /// wanting the same (or coarser) reduction does not start it again.
    fileprivate var decodingReduction: Int?
    /// The reduction of a finer decode that came back with nothing while frames
    /// were playing (the file gone, or no longer an animation), so that the
    /// frames after it don't each ask again (``startDecoding(at:)``).
    fileprivate var failedReduction: Int?
    /// Monotonic counter bumped on every decode start and stop so stale
    /// progress callbacks from a cancelled decode are ignored.
    var decodeEpoch: UInt64 = 0
    /// What ``progress`` is of.
    fileprivate var source: ImageSource?
    fileprivate var startedAt: Int64?
    /// When it stopped for not being shown, which comes off the time it has
    /// played.
    fileprivate var pausedAt: Int64?
    /// Whether the scroll view it is in shows any of it, `nil` until it says.
    /// Off the end of a stack's window a view is not drawn at all; this is the
    /// rest, an eager stack's views, drawn whole and cut to the viewport.
    var isShown: Bool?
    /// Each frame's conversion, under ``artByteBudget``.
    private var art: [Int: ImageRenderCache] = [:]
    private var artBytes = 0
    /// The settings the frames are being converted at off the main actor, or
    /// were (`_ImageCore+FrameConversions.swift`), with the pixels of whichever
    /// frame started it.
    var convertingFor: ImageRenderCache?
    /// The ink threshold the frames share, and what it was measured with
    /// (``ASCIIConverter/sharedInkThreshold(of:)``).
    var sharedInkThreshold: (settings: SharedInkThresholdSettings, value: Double)?
    /// How many frames have a store token of their own.
    private var placedFrames = 0
    /// Whether the terminal is not to play these frames by itself: something
    /// needs them one at a time here, as a copy of the picture does.
    var keepsFramesHere = false
    /// Whether the picture the terminal was playing is still to be let go of.
    var owesTerminalRelease = false

    /// The token the frames decode under, beside the view's own.
    static func decodeToken(_ token: String) -> String { token + "-frames" }

    static func frameToken(_ token: String, _ index: Int) -> String { "\(token)-frame-\(index)" }

    /// The token the frames' conversions are made under, beside the view's own.
    static func conversionToken(_ token: String) -> String { token + "-conversions" }

    /// Lets go of everything, for a picture that will start again from its first
    /// frame if it comes back: the view's disappear handler, or a new source.
    func stop(token: String, lifecycle: LifecycleManager, store: TerminalImageStore?) {
        lifecycle.cancelTask(token: Self.decodeToken(token))
        lifecycle.cancelTask(token: Self.conversionToken(token))
        convertingFor = nil
        sharedInkThreshold = nil
        for index in 0..<placedFrames { store?.release(token: Self.frameToken(token, index)) }
        placedFrames = 0
        keepsFramesHere = false
        owesTerminalRelease = false
        progress = .unasked
        decodingReduction = nil
        failedReduction = nil
        decodeEpoch &+= 1
        startedAt = nil
        pausedAt = nil
        isShown = nil
        art = [:]
        artBytes = 0
    }

    /// The token frame `index` of `frameCount` goes to the store under, sent at
    /// `pixelBytes` in a box of `cells`: its own, which keeps it in the terminal
    /// for the next time round, where the budgets allow, and otherwise the
    /// view's, whose picture the next frame replaces. The first frames are the
    /// ones kept: evicting in turn would keep none of a loop too long to fit.
    func storeToken(
        _ token: String, frame index: Int, of frameCount: Int, pixelBytes: Int, cells: Int, store: TerminalImageStore
    ) -> String {
        let placed = min(
            frameCount, Self.terminalByteBudget / max(1, pixelBytes),
            Self.placedFrameBudget / max(1, cells * Self.placedBytesPerCell))
        if placed < placedFrames {
            for index in placed..<placedFrames { store.release(token: Self.frameToken(token, index)) }
        }
        placedFrames = placed
        return index < placed ? Self.frameToken(token, index) : token
    }

    /// Releases every per-frame token (including the handed-over terminal token
    /// at frame 0) and resets ``placedFrames`` to zero.
    func releaseTerminalFrames(token: String, store: TerminalImageStore?) {
        let count = max(1, placedFrames)
        for index in 0..<count { store?.release(token: Self.frameToken(token, index)) }
        placedFrames = 0
    }

    /// The conversion kept of frame `index`.
    func conversion(ofFrame index: Int) -> ImageRenderCache? { art[index] }

    /// Keeps `conversion` of frame `index`, within the budget. Past it, the
    /// frame keeps none: not the one it had, at settings no longer drawn,
    /// which would be drawn in its place while its frames convert
    /// (``_ImageCore/framesConvertingAhead(_:settings:frame:converter:token:context:)``)
    /// and, once they have, for ever.
    func keep(_ conversion: ImageRenderCache, ofFrame index: Int) {
        let bytes = conversion.art.lines.reduce(0) { $0 + $1.utf8.count }
        let replaced = art[index].map { $0.art.lines.reduce(0) { $0 + $1.utf8.count } } ?? 0
        guard artBytes - replaced + bytes <= Self.artByteBudget else {
            if art.removeValue(forKey: index) != nil { artBytes -= replaced }
            return
        }
        art[index] = conversion
        artBytes += bytes - replaced
    }
}

/// The frame of a playing picture this render draws.
struct PlayingFrame {
    let image: RGBAImage
    let decode: ImageDecodeID
    let index: Int
    let frameCount: Int
    /// The file's size: what the picture is laid out as, the same before its
    /// frames arrive and however far they were scaled down.
    let canvas: (width: Int, height: Int)
    let playback: ImageAnimationPlayback
    /// Where this picture goes to the terminal to play: ``image`` is then the
    /// first frame, always, and this says how far the terminal should have got.
    var inTerminal: TerminalPlayingFrame?
}

/// How far a picture the terminal is to play has got, by the frame clock.
struct TerminalPlayingFrame {
    let animation: AnimatedImage
    /// The frame showing now.
    let index: Int
    let elapsedNanos: Int64
    let nowNanos: Int64
    /// Called once, between frames, if something makes a copy of the picture,
    /// which could only be of its first frame.
    let keepFramesHere: () -> Void

    /// Brings the picture `token` draws in `store` up to this frame, its frames
    /// packed at `size` by `pixels`.
    func advance(
        token: String, store: TerminalImageStore, size: (width: Int, height: Int),
        pixels: (RGBAImage) -> (bytes: [UInt8], format: KittyGraphics.PixelFormat)
    ) {
        store.advancePlayedPicture(
            token: token, to: index,
            timing: PlayedPictureTiming(
                frameCount: animation.frames.count,
                durationNanos: animation.totalDurationNanos, plays: animation.plays,
                elapsedNanos: elapsedNanos, nowNanos: nowNanos),
            delayNanos: { animation.frames[$0].delayNanos },
            size: size,
            pixels: { pixels(animation.frames[$0].image) },
            whenCopied: keepFramesHere)
    }
}

extension PlayingFrame {
    /// Puts a picture meant for the terminal back on this clock, for this render
    /// falling through to glyphs, which have to be told each frame.
    @MainActor
    func keepFramesHereForGlyphs(token: String, context: RenderContext) {
        guard let inTerminal else { return }
        playback.keepsFramesHere = true
        context.requestWake(token: "picture-frame-" + token, atNanos: inTerminal.nowNanos &+ 1)
    }
}

// MARK: - Choosing the frame

extension _ImageCore {
    /// The box holding this view's ``ImageAnimationPlayback``.
    func animationPlayback(context: RenderContext) -> StateBox<ImageAnimationPlayback> {
        (context.stateStorage ?? StateStorage()).storage(
            for: StateStorage.StateKey(identity: context.identity, propertyIndex: Self.animationStateIndex),
            default: ImageAnimationPlayback())
    }

    /// The local file path this image can animate from, or `nil` if none.
    ///
    /// Pixels handed over (``Image/init(_:decoded:)``) animate only where they
    /// are the file's own at a pixel a point: an ``AsyncImage``'s load of a
    /// `file:` URL. An asset's @2x picture, an `AsyncImage` at another scale,
    /// a `CGImage` or an `NSImage` are drawn at their own size, and the file's
    /// frames, at the file's, would draw a corner of the picture instead.
    private var animationFilePath: String? {
        if let decoded, !decoded.isLoad || decoded.pointSizing != .scale(1) { return nil }
        switch source {
        case .file(let path): return path
        case .url(let string):
            if let url = URL(string: string), url.isFileURL {
                return url.path
            }
            return nil
        }
    }

    /// The frame to draw instead of the still picture that was loaded, or `nil`
    /// to draw that: a file that holds no animation a decoder here can play, or
    /// frames still decoding, or nothing to animate for.
    ///
    /// Reduce Motion shows the still, the file's first frame, as a playing
    /// picture is motion nobody asked for, unless the view says this one was
    /// (``View/imageAnimationRespectsReduceMotion(_:)``). So does a drawing with no scheduler (a
    /// one-off snapshot, which could never wake to draw the next), and a measure,
    /// which has no business starting anything and is the same size either way.
    ///
    /// Each frame that draws one asks for a render when the next is due, rounded
    /// up to a tick of 1/60 s, so it coincides with everything else animating. A
    /// view not drawn asks for nothing, so it stops by itself: off the window of
    /// a scroll view, under a `.hidden()`, or gone. So does one a scroll view
    /// draws but does not show, and one past its last play. A page with none on
    /// it has nothing to wake for.
    func playingFrame(token: String, reduction: Int, context: RenderContext) -> PlayingFrame? {
        guard !context.isMeasuring, resizing?.slices != true, let path = animationFilePath,
            !context.environment.accessibilityReduceMotion || !context.environment.imageAnimationRespectsReduceMotion,
            context.environment.animationScheduler != nil,
            context.canWatchScrollVisibility, let lifecycle = context.environment.lifecycle
        else { return nil }
        let box = animationPlayback(context: context)
        let playback = box.value
        let store = context.environment.terminalImageStore
        playback.begin(source, token: token, lifecycle: lifecycle, store: store) {
            AnimatedImageDecoder.mayAnimate(atPath: path)
        }
        let targetReduction = max(1, reduction)
        if let undoSnapshot = playback.startDecoding(at: targetReduction) {
            // The task's start waits for this drawing to be kept, and a drawing
            // the walk throws away — a geometry owner whose reader drew from a
            // wrong answer draws its subtree again — starts none, for the
            // drawing made in its place to start its own (`EffectStage`). So
            // the answer goes back with the drawing: left at "decoding", the
            // drawing in its place started nothing, nothing ever decoded, and
            // the picture never played — when a frame that redrew coincided
            // with the one the picture was first shown in, which under load it
            // sometimes did (`FilePanelAnimatedPreviewTests`, 2026-11-08).
            context.stateStorage?.effectStage.noteUndo { playback.restoreDecodeStart(undoSnapshot) }
            context.environment.volatileReadTracker?.recordRenderSideEffect()
            let maxPixelCount = context.environment.imageMaxPixelCount
            let cache = context.environment.resolvedURLImageCache
            let initialMonoSettings: SharedInkThresholdSettings? =
                if context.environment.imageColorMode.isMono,
                    context.environment.imageColorMode.statedMonoThreshold == nil,
                    context.environment.imageInkThreshold == nil
                {
                    SharedInkThresholdSettings(
                        toneCurve: context.environment.imageToneCurve?.resolved(with: context.environment.palette),
                        posterizationLevels: context.environment.imagePosterization,
                        dithering: context.environment.imageDithering)
                } else {
                    nil
                }
            let isGrowthRedecode = playback.animation?.isComplete == true
            let epoch = playback.decodeEpoch
            // Monochrome with no explicit threshold needs all frames to measure a
            // shared ink threshold; growth re-decodes keep the coarser frames
            // playing until the finer decode finishes.
            let streamsProgress = initialMonoSettings == nil && !isGrowthRedecode
            let onProgress: (@MainActor @Sendable (SharedAnimation) -> Void)? =
                if streamsProgress {
                    { partial in
                        guard playback.acceptStreaming(partial, epoch: epoch) else { return }
                        box.value = playback
                    }
                } else {
                    nil
                }
            lifecycle.startTask(token: ImageAnimationPlayback.decodeToken(token), priority: .userInitiated) {
                guard
                    let decoded = await Self.decodedAnimation(
                        path: path, maxPixelCount: maxPixelCount, reduction: targetReduction, cache: cache,
                        initialMonoSettings: initialMonoSettings, onProgress: onProgress)
                else { return }
                await MainActor.run {
                    // As a load's result: a source changed since, or a view
                    // gone, must not have this land on it.
                    guard !Task.isCancelled else { return }
                    let changed = playback.finishDecoding(
                        decoded.animation, sharedInkThreshold: decoded.sharedInkThreshold,
                        token: token, lifecycle: lifecycle)
                    // A write, to ask for the frame that first draws them: none
                    // where nothing came and the frames playing play on.
                    if changed { box.value = playback }
                }
            }
        }
        guard let animation = playback.animation else { return nil }
        context.environment.volatileReadTracker?.recordRenderSideEffect()
        let now = context.environment.frameNowNanos
        let elapsed = playback.elapsed(at: now) {
            // The still has given way to the frames, in the terminal too.
            store?.release(token: token)
        }
        let position = animation.position(atElapsed: elapsed)
        let identityToken = "image-\(context.identity.path)"
        let terminalToken = ImageAnimationPlayback.frameToken(identityToken, 0)
        // Release before checking `playsInTerminal` and `hasHandedOverPlayedPicture`:
        // a growth re-decode replaces the frame set, so the old handed-over
        // terminal image must be freed first or wakes freeze on the old token
        // (and its bytes would remain counted against `terminalByteBudget`).
        if playback.owesTerminalRelease {
            playback.owesTerminalRelease = false
            playback.releaseTerminalFrames(token: identityToken, store: store)
        }
        let inTerminal = playsInTerminal(
            animation, playback: playback, terminalToken: terminalToken, context: context)
        // Once it has them all, the terminal needs nothing more from this clock.
        let handedOver = inTerminal && store?.hasHandedOverPlayedPicture(token: terminalToken) == true
        if playback.isPlaying, !handedOver, let next = position.nextChange {
            context.requestWake(
                token: "picture-frame-" + token,
                atNanos: AnimationClock.nanoseconds(ofNextTickMultiple: 1, after: now &+ (next &- elapsed) &- 1))
        }
        if inTerminal {
            let root = animation.frames[0]
            return PlayingFrame(
                image: root.image, decode: root.decode, index: 0, frameCount: animation.frames.count,
                canvas: (animation.width, animation.height), playback: playback,
                inTerminal: TerminalPlayingFrame(
                    animation: animation, index: position.index, elapsedNanos: elapsed, nowNanos: now,
                    keepFramesHere: {
                        playback.keepsFramesHere = true
                        playback.owesTerminalRelease = true
                        // A write, to ask for the frame that draws them here.
                        box.value = playback
                    }))
        }
        let frame = animation.frames[position.index]
        return PlayingFrame(
            image: frame.image, decode: frame.decode, index: position.index, frameCount: animation.frames.count,
            canvas: (animation.width, animation.height), playback: playback)
    }

    /// Whether `animation` goes to the terminal to play. Only as placeholders, the
    /// one way a picture stays one image whichever frame shows; only drawn in real
    /// pixels; and within what ``ImageAnimationPlayback/terminalByteBudget`` leaves
    /// in the terminal, all of it being there at once.
    private func playsInTerminal(
        _ animation: AnimatedImage, playback: ImageAnimationPlayback, terminalToken: String, context: RenderContext
    ) -> Bool {
        guard KittyGraphics.playsFramesItself, KittyGraphics.isSupported, !KittyGraphics.drawsPicturesByClassicPlacement,
            !KittyGraphics.drawsPicturesBySixel, context.environment.terminalGraphics, !isTemplate,
            !playback.keepsFramesHere, animation.isComplete, animation.frames.count > 1,
            let first = animation.frames.first
        else { return false }
        let (pixelCount, pixelOverflow) = first.image.width.multipliedReportingOverflow(by: first.image.height)
        let (frameBytes, byteOverflow) = pixelCount.multipliedReportingOverflow(by: 4)
        let (totalBytes, totalOverflow) = frameBytes.multipliedReportingOverflow(by: animation.frames.count)
        guard !pixelOverflow, !byteOverflow, !totalOverflow else { return false }
        let otherBytes = context.environment.terminalImageStore?.playedTerminalBytes(excludingToken: terminalToken) ?? 0
        let (combined, combinedOverflow) = totalBytes.addingReportingOverflow(otherBytes)
        return !combinedOverflow && combined <= ImageAnimationPlayback.terminalByteBudget
    }

    /// `picture` as this view's drawing, watched for whether a scroll view shows
    /// any of it, where it holds frames to play or to decode. A report that
    /// changes anything asks for a frame: to start, or to carry on.
    func watchingVisibility(of picture: FrameBuffer, context: RenderContext) -> FrameBuffer {
        guard context.canWatchScrollVisibility, animationFilePath != nil else { return picture }
        let box = animationPlayback(context: context)
        let playback = box.value
        guard playback.watchesVisibility else { return picture }
        return context.watchingScrollVisibility(
            // Any of it at all, for which the threshold has only to be above 0:
            // at 0 every view counts as shown.
            threshold: .leastNonzeroMagnitude,
            action: { isShown in
                guard playback.isShown != isShown else { return }
                playback.isShown = isShown
                box.value = playback
            },
            draw: { picture })
    }

    /// Reads and decodes the frames off the main actor, as a load's pixels
    /// are: through `cache`, which shares them with every view playing the
    /// file, where there is one. `nil` if the task was cancelled, which is not
    /// an answer: the view has gone, or its source changed; `.some(nil)` for a
    /// file with no frames to play.
    /// What decoding an animation file off the main actor hands back: the
    /// frames, where there are any, and — when the view started decoding in
    /// monochrome with no explicit threshold — the shared ink threshold
    /// measured across them off the main actor.
    private struct DecodedAnimation: Sendable {
        let animation: SharedAnimation?
        let sharedInkThreshold: (settings: SharedInkThresholdSettings, value: Double)?
    }

    @concurrent
    private static func decodedAnimation(
        path: String, maxPixelCount: Int?, reduction: Int, cache: URLImageCache?,
        initialMonoSettings: SharedInkThresholdSettings?,
        onProgress: (@MainActor @Sendable (SharedAnimation) -> Void)?
    ) async -> DecodedAnimation? {
        let progressCallback: (@Sendable (SharedAnimation) -> Void)? =
            if let deliver = onProgress {
                { partial in
                    _ = Task { @MainActor in deliver(partial) }
                }
            } else {
                nil
            }
        let animation: SharedAnimation?
        if let cache {
            do {
                animation = try await cache.animations.animation(
                    atPath: path, maxPixelCount: maxPixelCount, reduction: reduction, onProgress: progressCallback)
            } catch {
                return nil
            }
        } else {
            let uncached = SharedAnimations()
            animation = try? await uncached.animation(
                atPath: path, maxPixelCount: maxPixelCount, reduction: reduction, onProgress: progressCallback)
        }
        let threshold: (settings: SharedInkThresholdSettings, value: Double)? =
            if let shared = animation, let settings = initialMonoSettings {
                (
                    settings,
                    ASCIIConverter(
                        dithering: settings.dithering, toneCurve: settings.toneCurve,
                        posterizationLevels: settings.posterizationLevels
                    ).sharedInkThreshold(of: shared.animation.frames.map(\.image))
                )
            } else {
                nil
            }
        return DecodedAnimation(animation: animation, sharedInkThreshold: threshold)
    }
}

extension ImageAnimationPlayback {
    /// Starts on `source`, if it is not what this is of, and looks at the file
    /// (`mayAnimate`) if nobody has since it appeared.
    func begin(
        _ source: ImageSource, token: String, lifecycle: LifecycleManager, store: TerminalImageStore?,
        mayAnimate: () -> Bool
    ) {
        if self.source != source {
            // Kept: the view has not moved, so a scroll view has no change to
            // report, and the new picture would wait for one for ever.
            let wasShown = isShown
            stop(token: token, lifecycle: lifecycle, store: store)
            isShown = wasShown
            self.source = source
        }
        if case .unasked = progress { progress = mayAnimate() ? .candidate : .still }
    }

    /// Snapshot of decode-start state for rolling back a discarded render pass.
    struct DecodeStartSnapshot {
        fileprivate let progress: Progress
        fileprivate let decodingReduction: Int?
        fileprivate let decodeEpoch: UInt64
    }

    /// Whether the frames are to be decoded now at `reduction`: initially once
    /// the view is shown, and again only when the box grows past a power of two
    /// (`reduction < shared.reduction`), keeping the current frames playing
    /// until the finer ones land. Not again at a reduction a finer decode has
    /// failed at, or a coarser one, until the source changes or the view goes.
    /// Returns the prior state for undo on a discarded render pass, or `nil`
    /// when no decode should start.
    func startDecoding(at reduction: Int) -> DecodeStartSnapshot? {
        guard isShown == true else { return nil }
        switch progress {
        case .candidate:
            let previous = DecodeStartSnapshot(
                progress: progress, decodingReduction: decodingReduction, decodeEpoch: decodeEpoch)
            progress = .decoding
            decodingReduction = reduction
            decodeEpoch &+= 1
            return previous
        case .ready(let shared):
            guard shared.isComplete, reduction < shared.reduction,
                decodingReduction.map({ reduction < $0 }) ?? true,
                failedReduction.map({ reduction < $0 }) ?? true
            else { return nil }
            let previous = DecodeStartSnapshot(
                progress: progress, decodingReduction: decodingReduction, decodeEpoch: decodeEpoch)
            decodingReduction = reduction
            decodeEpoch &+= 1
            return previous
        case .unasked, .decoding, .still:
            return nil
        }
    }

    /// Puts back ``startDecoding(at:)``'s state change, for a drawing thrown
    /// away before the decode it asked for started.
    func restoreDecodeStart(_ snapshot: DecodeStartSnapshot) {
        progress = snapshot.progress
        decodingReduction = snapshot.decodingReduction
        decodeEpoch = snapshot.decodeEpoch
    }

    /// Whether there is anything a scroll view's report would change.
    var watchesVisibility: Bool {
        switch progress {
        case .unasked, .still: false
        case .candidate, .decoding, .ready: true
        }
    }

    /// The frames, where they have been decoded.
    var animation: AnimatedImage? {
        if case .ready(let shared) = progress { return shared.animation }
        return nil
    }

    /// Whether the time is running, not stopped for a scroll view not showing it.
    var isPlaying: Bool { isShown != false }

    /// How long the frames have played by `now`: from now, the first time it is
    /// asked, when `starting` runs too. The time it is not shown does not count,
    /// so it carries on from where it stopped.
    func elapsed(at now: Int64, starting: () -> Void) -> Int64 {
        guard let startedAt else {
            startedAt = now
            starting()
            return 0
        }
        if isPlaying, let pausedAt {
            self.startedAt = startedAt &+ (now &- pausedAt)
            self.pausedAt = nil
        } else if !isPlaying, pausedAt == nil {
            pausedAt = now
        }
        return (pausedAt ?? now) &- (self.startedAt ?? now)
    }

    /// Publishes a partial streaming decode while the full decode is still
    /// running, without overwriting an already-complete animation or a stopped
    /// playback. Returns whether the view should redraw.
    @discardableResult
    func acceptStreaming(_ partial: SharedAnimation, epoch: UInt64) -> Bool {
        guard decodeEpoch == epoch else { return false }
        switch progress {
        case .decoding:
            progress = .ready(partial)
            return true
        case .ready(let current) where !current.isComplete:
            if current !== partial { progress = .ready(partial) }
            return true
        case .unasked, .candidate, .still, .ready:
            return false
        }
    }

    /// Takes in what the decode came back with. When replacing an already
    /// playing animation after a box growth, keeps the frame clock intact and
    /// clears stale terminal images, pre-converted glyph art, and mono ink
    /// threshold so the finer frames take over cleanly.
    ///
    /// A finer decode that came back with nothing leaves the frames playing as
    /// they were, and is remembered: cleared with the rest, every frame from
    /// then on started another decode, which failed and asked for another frame.
    ///
    /// - Returns: Whether anything changed, and so a frame is to be drawn.
    @discardableResult
    func finishDecoding(
        _ animation: SharedAnimation?,
        sharedInkThreshold: (settings: SharedInkThresholdSettings, value: Double)? = nil,
        token: String,
        lifecycle: LifecycleManager
    ) -> Bool {
        let attempted = decodingReduction
        decodingReduction = nil
        let previousComplete: Bool
        let hadReady: Bool
        if case .ready(let existing) = progress {
            hadReady = true
            previousComplete = existing.isComplete && existing !== animation
        } else {
            hadReady = false
            previousComplete = false
        }
        if let animation {
            progress = .ready(animation)
            if previousComplete {
                owesTerminalRelease = true
                lifecycle.cancelTask(token: Self.conversionToken(token))
                convertingFor = nil
                art = [:]
                artBytes = 0
                self.sharedInkThreshold = sharedInkThreshold
            } else {
                if hadReady, placedFrames > 0 { owesTerminalRelease = true }
                if let sharedInkThreshold { self.sharedInkThreshold = sharedInkThreshold }
            }
        } else if !hadReady {
            progress = .still
        } else {
            failedReduction = attempted
            return false
        }
        return true
    }
}
