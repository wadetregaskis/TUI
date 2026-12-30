//  🖥️ TUI — A Terminal UI framework for Swift
//  ProgressView.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUICore
import TUIFoundation

// MARK: - ProgressView

/// Shows how far along a piece of work is, as a bar that fills.
///
/// `ProgressView` renders a horizontal bar using Unicode block characters.
/// It matches SwiftUI's determinate progress API with `value` and `total`
/// parameters.
///
/// ## Visual Output
///
/// ```
/// Downloading                  50%
/// ███████████████                 (default .block: █ fill, solid-bg empty)
/// ```
///
/// - **Line 1** (optional): Label (left-aligned) + CurrentValueLabel (right-aligned);
///   where the two do not fit, the label is shortened with an ellipsis and the
///   current value keeps its width
/// - **Line 2**: Progress bar
///
/// ## Styles
///
/// ``View/progressViewStyle(_:)`` picks the style, as in SwiftUI — `.linear`
/// (the default) or `.circular`, or one of your own. The track a linear bar is
/// drawn with is TUI-specific, and set with ``trackStyle(_:)``:
///
/// ```swift
/// ProgressView(value: 0.5)
///     .trackStyle(.shade)
/// ```
///
/// See ``TrackStyle`` for all available tracks.
///
/// ## Examples
///
/// ```swift
/// // Simple progress bar (50%)
/// ProgressView(value: 0.5)
///
/// // With total
/// ProgressView(value: 3, total: 10)
///
/// // With string title
/// ProgressView("Loading...", value: 0.75)
///
/// // With label and current value label
/// ProgressView(value: 0.5) {
///     Text("Downloading")
/// } currentValueLabel: {
///     Text("50%")
/// }
/// ```
///
/// ## Colours
///
/// | Part | Colour |
/// |------|-------|
/// | Filled bar | the ``View/tint(_:)-(S?)`` where one is stated (a gradient's ramp across the bar), else `palette.foregroundSecondary` |
/// | Empty bar | `palette.foregroundTertiary` |
/// | Dot head (`.dot` style only) | `palette.accent` |
/// | Label | inherited from environment |
/// | CurrentValueLabel | inherited from environment |
///
/// ## Size Behaviour
///
/// The bar fills the full `availableWidth`. When a label or currentValueLabel
/// is provided, the view is 2 lines tall; otherwise 1 line.
nonisolated public struct ProgressView<Label: View, CurrentValueLabel: View>: View {
    // Declared so the common shape has no padding: the per-pass memos key a
    // view by a hash of its bytes, and padding is whatever the memory held
    // before — skipped by the hash, where a type with none is plain words.
    // The fraction was a `Double?`, nine bytes at eight-byte alignment, which
    // left seven undefined bytes before the style; stored as a `Double` and a
    // flag, and the flag placed after the style's odd 79 bytes, a bar with no
    // labels has none (97 → 90 bytes; `ControlLayoutPaddingTests`).

    /// The normalised fraction completed (0.0–1.0) when ``flags`` say it is
    /// determinate; ``fractionCompleted`` is the API.
    private let fraction: Double

    /// The bounds of a timer interval, as reference-date seconds, when
    /// ``flags`` say this bar follows one (`init(timerInterval:countsDown:)`);
    /// unused otherwise. Two plain words ahead of the style rather than an
    /// optional range, which would leave padding behind its tag.
    var timerStart: Double = 0
    var timerEnd: Double = 0

    /// The visual style of the progress bar.
    var style: TrackStyle

    /// Whether ``fraction`` holds a value (`false` is an indeterminate bar),
    /// and whether the bar follows a timer interval, counting down or up.
    var flags: ProgressFlags

    /// The label view displayed above the bar (left-aligned).
    let label: Label?

    /// The current value label displayed above the bar (right-aligned).
    let currentValueLabel: CurrentValueLabel?

    /// The memberwise shape the stored layout replaced, for the framework's
    /// own callers.
    nonisolated init(fractionCompleted: Double?, style: TrackStyle, label: Label?, currentValueLabel: CurrentValueLabel?) {
        (self.fraction, self.flags) = Self.stored(fractionCompleted)
        self.style = style
        self.label = label
        self.currentValueLabel = currentValueLabel
    }

    /// The normalised fraction completed (0.0–1.0), or nil for indeterminate.
    @MainActor var fractionCompleted: Double? { flags.contains(.determinate) ? fraction : nil }

    /// The two stored halves of a fraction that may be absent.
    nonisolated private static func stored(_ fraction: Double?) -> (Double, ProgressFlags) {
        (fraction ?? 0, fraction != nil ? .determinate : [])
    }

    @ViewBuilder @MainActor public var body: some View {
        if flags.contains(.timer) {
            // One entry a second across the interval, and none after it: the
            // bar and a default label move on whole seconds, as a timer's text
            // does, and a finished timer stops asking for frames.
            TimelineView(TimerIntervalSchedule(start: timerStart, end: timerEnd)) { timeline in
                styled(fractionCompleted: timerFraction(at: timeline.date))
            }
        } else {
            styled(fractionCompleted: fractionCompleted)
        }
    }

    /// The progress drawn through the style in force.
    @MainActor private func styled(fractionCompleted: Double?) -> _StyledProgressView<Label, CurrentValueLabel> {
        _StyledProgressView(
            fractionCompleted: fractionCompleted, track: style, label: label, currentValueLabel: currentValueLabel)
    }

    /// How far through the timer interval `date` is — what is left of it when
    /// counting down — as a fraction of the whole.
    @MainActor func timerFraction(at date: Date) -> Double {
        guard timerEnd > timerStart else { return flags.contains(.countsDown) ? 0 : 1 }
        let now = date.timeIntervalSinceReferenceDate
        let elapsed: Double
        if !(now > timerStart) {
            elapsed = 0
        } else if !(now < timerEnd) {
            elapsed = 1
        } else {
            let span = timerEnd - timerStart
            if span.isFinite {
                elapsed = min(1, max(0, (now - timerStart) / span))
            } else {
                // Wide finite bounds (e.g. `-1e308...1e308`) overflow `timerEnd - timerStart`
                // to `+.infinity`, turning `(now - timerStart) / span` into `0` or `NaN`.
                let halfSpan = timerEnd * 0.5 - timerStart * 0.5
                if halfSpan.isFinite, halfSpan > 0 {
                    elapsed = min(1, max(0, (now * 0.5 - timerStart * 0.5) / halfSpan))
                } else {
                    elapsed = timerStart.isInfinite && timerEnd.isFinite ? 1 : 0
                }
            }
        }
        return flags.contains(.countsDown) ? 1 - elapsed : elapsed
    }
}

// MARK: - Indeterminate Initializers

extension ProgressView where Label == EmptyView, CurrentValueLabel == EmptyView {
    /// Creates an indeterminate progress view.
    ///
    /// Use this when a task's progress cannot be measured. The bar shows a
    /// highlighted segment sweeping continuously across the track.
    public init() {
        (self.fraction, self.flags) = Self.stored(nil)
        self.style = .block
        self.label = nil
        self.currentValueLabel = nil
    }
}

extension ProgressView where Label == Text, CurrentValueLabel == EmptyView {
    /// Creates an indeterminate progress view with a localised title.
    ///
    /// A string **literal** binds here, so it is a lookup key — see
    /// ``LocalizedStringKey``.
    ///
    /// - Parameter titleKey: The key of the text saying what is in progress.
    public init(_ titleKey: LocalizedStringKey) {
        (self.fraction, self.flags) = Self.stored(nil)
        self.style = .block
        self.label = Text(titleKey)
        self.currentValueLabel = nil
    }

    /// Creates an indeterminate progress view with a string title, as written.
    ///
    /// - Parameter title: What is in progress, shown as written.
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S) {
        (self.fraction, self.flags) = Self.stored(nil)
        self.style = .block
        self.label = Text(String(title))
        self.currentValueLabel = nil
    }
}

extension ProgressView where CurrentValueLabel == EmptyView {
    /// Creates an indeterminate progress view with a custom label.
    ///
    /// - Parameter label: A view that describes the task in progress.
    public init(@ViewBuilder label: () -> Label) {
        (self.fraction, self.flags) = Self.stored(nil)
        self.style = .block
        self.label = label()
        self.currentValueLabel = nil
    }
}

// MARK: - Initializers (value/total)

extension ProgressView where Label == EmptyView, CurrentValueLabel == EmptyView {
    /// Creates a progress view with a fractional completion value.
    ///
    /// - Parameters:
    ///   - value: The completed amount (nil for indeterminate).
    ///   - total: The total amount (default: 1.0).
    public init<V: BinaryFloatingPoint>(value: V?, total: V = 1.0) {
        (self.fraction, self.flags) = Self.stored(Self.normalizedFraction(value: value, total: total))
        self.style = .block
        self.label = nil
        self.currentValueLabel = nil
    }
}

extension ProgressView where CurrentValueLabel == EmptyView {
    /// Creates a progress view with a label.
    ///
    /// - Parameters:
    ///   - value: The completed amount (nil for indeterminate).
    ///   - total: The total amount (default: 1.0).
    ///   - label: A view that describes the task in progress.
    public init<V: BinaryFloatingPoint>(
        value: V?,
        total: V = 1.0,
        @ViewBuilder label: () -> Label
    ) {
        (self.fraction, self.flags) = Self.stored(Self.normalizedFraction(value: value, total: total))
        self.style = .block
        self.label = label()
        self.currentValueLabel = nil
    }
}

extension ProgressView {
    /// Creates a progress view with a label and current value label.
    ///
    /// - Parameters:
    ///   - value: The completed amount (nil for indeterminate).
    ///   - total: The total amount (default: 1.0).
    ///   - label: A view that describes the task in progress.
    ///   - currentValueLabel: A view showing the current progress value.
    public init<V: BinaryFloatingPoint>(
        value: V?,
        total: V = 1.0,
        @ViewBuilder label: () -> Label,
        @ViewBuilder currentValueLabel: () -> CurrentValueLabel
    ) {
        (self.fraction, self.flags) = Self.stored(Self.normalizedFraction(value: value, total: total))
        self.style = .block
        self.label = label()
        self.currentValueLabel = currentValueLabel()
    }
}

// MARK: - String Title Initializer

extension ProgressView where Label == Text, CurrentValueLabel == EmptyView {
    /// Creates a progress view with a localised title.
    ///
    /// A string **literal** binds here, so it is a lookup key — see
    /// ``LocalizedStringKey``.
    ///
    /// - Parameters:
    ///   - titleKey: The key of the text saying what is in progress.
    ///   - value: The completed amount (nil for indeterminate).
    ///   - total: The total amount (default: 1.0).
    public init<V: BinaryFloatingPoint>(
        _ titleKey: LocalizedStringKey,
        value: V?,
        total: V = 1.0
    ) {
        (self.fraction, self.flags) = Self.stored(Self.normalizedFraction(value: value, total: total))
        self.style = .block
        self.label = Text(titleKey)
        self.currentValueLabel = nil
    }

    /// Creates a progress view with a string title, displayed as written.
    ///
    /// - Parameters:
    ///   - title: What is in progress, shown as written.
    ///   - value: The completed amount (nil for indeterminate).
    ///   - total: The total amount (default: 1.0).
    @_disfavoredOverload
    public init<S: StringProtocol, V: BinaryFloatingPoint>(
        _ title: S,
        value: V?,
        total: V = 1.0
    ) {
        (self.fraction, self.flags) = Self.stored(Self.normalizedFraction(value: value, total: total))
        self.style = .block
        self.label = Text(String(title))
        self.currentValueLabel = nil
    }
}

// MARK: - Track

extension ProgressView {
    /// Sets the track a linear progress view's bar is drawn with — TUI-specific,
    /// as ``Slider/trackStyle(_:)`` is for a slider.
    ///
    /// ```swift
    /// ProgressView(value: 0.5)
    ///     .trackStyle(.shade)
    /// ```
    ///
    /// The linear styles (`.automatic`, `.linear`) draw with it; the circular
    /// style and a custom one choose their own drawing.
    ///
    /// - Parameter style: The track.
    /// - Returns: A progress view drawn with the specified track.
    public func trackStyle(_ style: TrackStyle) -> ProgressView {
        var copy = self
        copy.style = style
        return copy
    }
}

// MARK: - Equatable Conformance

// Synthesized, so every stored property: two timers over different intervals
// draw different bars, and a memo keyed on this answer would serve one for the
// other if the interval were left out. Not written out: an explicit `==` is
// one more overload in every `a == b` an importer type-checks, and a
// synthesized one is none (Q-API-1, 2026-12-13).
extension ProgressView: Equatable where Label: Equatable, CurrentValueLabel: Equatable {}

// MARK: - Normalization Helper

@MainActor extension ProgressView {
    /// Normalizes value/total to a 0.0–1.0 fraction, clamping out-of-range values.
    nonisolated static func normalizedFraction<V: BinaryFloatingPoint>(value: V?, total: V) -> Double? {
        guard let value else { return nil }
        guard total > 0 else { return 0.0 }
        return min(1.0, max(0.0, Double(value) / Double(total)))
    }
}

// MARK: - Internal Core View

/// Named indices, so no bare integer decides which slot holds what. Outside the
/// generic type because a generic may not carry static stored properties.
private enum ProgressStateIndex {
    static let cycle = 0
}

/// Internal view that handles the actual rendering of ProgressView.
struct _ProgressViewCore<Label: View, CurrentValueLabel: View>: View, Renderable, Layoutable {
    // Laid out as `ProgressView` is, and for its reason.
    private let fraction: Double
    let style: TrackStyle
    private let isDeterminate: Bool
    let label: Label?
    let currentValueLabel: CurrentValueLabel?

    init(fractionCompleted: Double?, style: TrackStyle, label: Label?, currentValueLabel: CurrentValueLabel?) {
        self.fraction = fractionCompleted ?? 0
        self.style = style
        self.isDeterminate = fractionCompleted != nil
        self.label = label
        self.currentValueLabel = currentValueLabel
    }

    var fractionCompleted: Double? { isDeterminate ? fraction : nil }

    var body: Never {
        fatalError("_ProgressViewCore renders via Renderable")
    }

    /// Whether a label line is drawn above the bar — shared by `sizeThatFits`
    /// and `renderToBuffer` so the height the two report cannot diverge.
    ///
    /// The `EmptyView` case is answered by type first: an unlabelled bar's
    /// labels are `EmptyView?`, nil or not, and a non-nil `EmptyView` is `is
    /// EmptyView`, so both spellings say false. The metatype compare is what
    /// spares it `label != nil`, which in this unspecialised generic is an
    /// `Optional<Label>` metadata lookup per call (69 µs of a frame of 200
    /// bars).
    private var hasLabelLine: Bool {
        let hasLabel = Label.self != EmptyView.self && label != nil && !(label is EmptyView)
        let hasValueLabel =
            CurrentValueLabel.self != EmptyView.self && currentValueLabel != nil
            && !(currentValueLabel is EmptyView)
        return hasLabel || hasValueLabel
    }

    /// The bar fills the available width; the height is one line for the bar plus
    /// the label's, where there is one. Reporting this directly avoids the
    /// render-to-measure fallback — which rendered the whole bar (and, for an
    /// indeterminate bar, started its animation task) just to read back a size
    /// that is fully determined by the label's presence.
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        let width = proposal.width ?? context.availableWidth
        // The proposal grounded into the context, as `Grid` grounds its own:
        // a row proposes a width and leaves the context at the whole row's,
        // where a caption of two lines wrapped as one and the bar's line was
        // cut. The render's context is as wide as the bar is drawn.
        var context = context
        context.availableWidth = width
        // The label's lines only where they show anything (a blank label
        // like `ProgressView("")` collapses to just the bar). Rendering the
        // label here is cheap and — unlike the bar — starts no animation.
        let height = labelLines(width: width, context: context).count + 1
        // Greedy, so no ideal width of its own (`fillingWidth(proposal:)`);
        // the label line is still laid out across the offer.
        return ViewSize(
            width: context.fillingWidth(proposal: proposal),
            height: height,
            isWidthFlexible: true,
            isHeightFlexible: false
        )
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        let palette = context.environment.palette
        let width = context.availableWidth

        // The label's lines (optional): label left, currentValueLabel right. A
        // blank label (e.g. `ProgressView("")`) collapses so the bar isn't
        // pushed down by an empty line.
        var lines = labelLines(width: width, context: context)

        // Where the animation is now: the frame clock, the instant the loop's content
        // clock was shown before this render (§74), so the frame drawn here is the one
        // a replay splices and a declined run needs no clock of its own. A determinate
        // bar ignores it entirely: its value comes from the caller's data, and it does
        // not animate.
        let elapsed = Double(context.environment.animationFrame.motionNanos) / 1_000_000_000

        // An indeterminate bar leaves its whole cycle behind, so the loop can
        // splice the next frame over these cells without re-rendering anything.
        // It used to ask to be re-rendered thirty times a second instead —
        // which is a full measure/layout/render/diff of the WHOLE screen, to
        // move one bar. See ``AnimatedCellRun``.
        let barRow = lines.count
        // A translucent bar cannot be pre-rendered: a run carries frames and no
        // alpha, and a sweep moves, so no static region describes every frame. It
        // falls back to what these bars did before runs existed — a re-render at the
        // cycle's own sampling rate, where each frame states its own exact claim.
        // Same shape as `Spinner`'s fallback for a mixed-width cycle, and for the
        // same reason: the run cannot express it, so the run is not used. §36.7.
        // Each render draws the frame the run would show at this instant, and asks for
        // one render when the next frame showing a different state begins on the frame
        // clock; that render asks for the one after. It used to ask for a render at the
        // end of every frame, most of which, on a narrow bar, draw the state already on
        // screen, and to draw the motion at a time scaled by its rate rather than the
        // run's frame.
        let canPreRender =
            IndeterminateRenderer.isOpaqueThroughout(
                style: context.environment.indeterminateStyle,
                fillColor: TrackFill(environment: context.environment, palette: palette).colour, backgroundColor: palette.foregroundTertiary,
                accentColor: palette.accent, palette: palette)
        guard fractionCompleted == nil, !context.isMeasuring, width > 0, canPreRender else {
            let bar: ClaimingRow
            if fractionCompleted == nil, !context.isMeasuring, width > 0 {
                let frame = indeterminateFrame(width: width, palette: palette, context: context, elapsed: elapsed)
                if let next = frame.nextChangeNanos {
                    context.requestWake(token: "progress-\(context.identity.path)", atNanos: next)
                }
                bar = frame.row
            } else {
                bar = renderBarLine(width: width, palette: palette, context: context, elapsed: elapsed)
            }
            // The scheduler drives this path, not the cursor timer, which nothing keeps
            // running on a page holding only this (§66). The frame comes from the same
            // clock as the run path's.
            lines.append(bar.text)
            var buffer = FrameBuffer(lines: lines)
            // Down to the row the bar landed on. Nothing is composited over this
            // buffer here, so the claim goes on plainly — `ListRowStyleModifiers`'
            // two-branch punch rule does not apply.
            buffer.opacityRegions += bar.claims.map { $0.shifted(byX: 0, y: barRow) }
            return buffer
        }

        let cycle = indeterminateCycle(width: width, palette: palette, context: context)
        lines.append(cycle.frames[
            cycle.run.index(atElapsed: elapsed) % max(1, cycle.frames.count)])
        var buffer = FrameBuffer(lines: lines)
        buffer.animatedCells = [cycle.run.movedTo(row: barRow)]
        return buffer
    }

    // MARK: - The indeterminate cycle

    /// One built cycle, kept until something it depends on changes.
    ///
    /// Worth keeping because it is the one real cost of this approach: a
    /// 36-cell `.gradient` cycle is 72 frames, each a row re-colouring every cell,
    /// and rebuilding that on every render would move work onto the render path in
    /// exchange for taking it off the animation path. Every frame, and how long it is shown,
    /// is a pure function of these inputs, so anything else may change freely.
    private struct CachedCycle {
        let width: Int
        let style: IndeterminateStyle
        let filled: Color
        let empty: Color
        let accent: Color
        /// The style's stops, resolved against the palette, with the `.gradient`
        /// motion's default filled in (`IndeterminateConfiguration.resolvingColours(with:)`).
        /// Not the style's own: that names a role where a caller wrote one, and
        /// nothing at all for the default, so it compares equal after the roles
        /// change. Nor do the three colours above cover it, since a stop can be any
        /// role.
        let gradient: Gradient?
        /// The bar's speed. A pass at another speed has other frames and another
        /// frame duration, so a cycle built at one must not be served at another.
        let speed: IndicatorAnimationSpeed
        /// Whether the frames are pictures. A cycle of cells built for a
        /// glyph terminal must not be served where pictures are drawn, nor
        /// the other way round, so it is part of what the cache is keyed on.
        let pictures: Bool
        /// The colours the terminal had reported when the cycle was built. A
        /// stop it decides — an ANSI slot, its foreground or background — is
        /// sampled and painted in what it reported, so a report of others is
        /// other pictures (and other ramps), and the cycle built before it must
        /// not be served after it; this lives in the bar's state, where the
        /// render cache's clear on a report does not reach.
        let terminalColors: TerminalColors
        /// The colour depth the cycle was built at. Each frame is the row's
        /// finished text, its colours spelled at that depth, and with no
        /// colour a pulse or a gradient is built as a sweep: so a cycle built
        /// at one depth must not be served at another. In the key for the
        /// reason ``terminalColors`` is: the render cache's clear on a change
        /// of depth does not reach the bar's state.
        let colorDepth: ColorDepth
        let frames: [String]
        let run: AnimatedCellRun
        /// How many picture tokens the build asked the image store for: one for each
        /// distinct shift of the pass when it was built with a graphics context, and
        /// 0 when it was not. The pictures it put in the store can be fewer, where
        /// shifts draw the same picture, and are the first tokens of these.
        /// A rebuild gives back the ones its replacement does not name.
        let pictureCount: Int

        func matches(  // swiftlint:disable:this function_parameter_count
            width: Int, style: IndeterminateStyle, filled: Color, empty: Color, accent: Color,
            gradient: Gradient?, speed: IndicatorAnimationSpeed, pictures: Bool, terminalColors: TerminalColors,
            colorDepth: ColorDepth
        ) -> Bool {
            guard self.width == width, self.style == style, self.filled == filled,
                self.empty == empty, self.accent == accent, self.gradient == gradient,
                self.speed == speed, self.terminalColors == terminalColors
            else { return false }
            return self.pictures == pictures && self.colorDepth == colorDepth
        }
    }

    private func indeterminateCycle(
        width: Int, palette: any Palette, context: RenderContext
    ) -> CachedCycle {
        let style = context.environment.indeterminateStyle
        let filled = TrackFill(environment: context.environment, palette: palette).colour
        let empty = palette.foregroundTertiary
        let accent = palette.accent
        let speed = context.environment.indicatorAnimationSpeeds.speed(for: .indeterminateProgress)
        let layout = IndeterminateRenderer.layout(of: style, speed: speed)
        let configuration = style.configuration.resolvingColours(with: palette)
        let gradient = configuration.gradient
        // The `.gradient` motion over a solid fill is a colour field, and a
        // colour field can be pictures where the terminal draws them — see
        // ``IndeterminateRaster``. A pass of the glyph cycle's frame count, so a
        // bar steps at one rate whichever path draws it, showing one picture for
        // each whole-pixel shift it reaches: min(P, F), P the picture's width in
        // pixels. Counted before the context is asked for, because asking registers
        // that many tokens, each released when the bar goes.
        let frameCount = layout.frameCount
        let pictureToken = "track-\(context.identity.path)"
        let isPictureBar = configuration.motion == .gradient && configuration.fill == "█"
        let distinctPictures =
            isPictureBar
            ? min(
                frameCount,
                IndeterminateRenderer.states(
                    of: configuration, width: width, cellPixels: context.environment.imageCellPixels)
                    ?? frameCount)
            : 0
        let graphics = isPictureBar ? context.gradientGraphics(token: pictureToken, frames: distinctPictures) : nil
        let pictureCount = graphics == nil ? 0 : distinctPictures
        let terminalColors = TerminalColors.current
        let colorDepth = ColorDepth.current

        func build() -> CachedCycle {
            if let graphics,
                let rows = pictureFrames(
                    width: width, frameCount: frameCount, configuration: configuration, graphics: graphics,
                    palette: palette, terminalColors: terminalColors)
            {
                return CachedCycle(
                    width: width, style: style, filled: filled, empty: empty, accent: accent,
                    gradient: gradient, speed: speed, pictures: true, terminalColors: terminalColors,
                    colorDepth: colorDepth, frames: rows,
                    run: AnimatedCellRun(
                        offsetX: 0, offsetY: 0, width: width, frames: rows,
                        frameTicks: layout.frameTicks, clock: .content),
                    pictureCount: pictureCount)
            }
            let built = IndeterminateRenderer.cycle(
                width: width, style: style, fillColor: filled,
                backgroundColor: empty, accentColor: accent, palette: palette, speed: speed)
            return CachedCycle(
                width: width, style: style, filled: filled, empty: empty, accent: accent,
                gradient: gradient, speed: speed, pictures: false, terminalColors: terminalColors,
                colorDepth: colorDepth, frames: built.frames,
                run: AnimatedCellRun(
                    offsetX: 0, offsetY: 0, width: width, frames: built.frames,
                    frameTicks: built.frameTicks, clock: .content),
                pictureCount: pictureCount)
        }

        guard let stateStorage = context.stateStorage else { return build() }
        // Without this the entry is swept at the end of every render pass —
        // `storage(for:default:)` does not mark an identity active — and the
        // cache that exists to build the cycle once would build it every time.
        stateStorage.markActive(context.identity)
        let box: StateBox<CachedCycle?> = stateStorage.storage(
            for: StateStorage.StateKey(
                identity: context.identity, propertyIndex: ProgressStateIndex.cycle),
            default: nil)
        if let cached = box.value,
            cached.matches(
                width: width, style: style, filled: filled, empty: empty, accent: accent,
                gradient: gradient, speed: speed, pictures: graphics != nil, terminalColors: terminalColors,
                colorDepth: colorDepth)
        {
            return cached
        }
        let built = build()
        // The bar's disappear handler is replaced at every render, and releases only
        // the frames of the cycle that render asked for. So the frames the old cycle
        // put in the store and the new one does not name are given back here, or
        // nothing ever gives them back. After the build, not before, so a new frame
        // that shares an old picture keeps it. A frame stays named only if it has
        // the same index and the same spelling, which depends on the count.
        if let stale = box.value, stale.pictureCount > 0,
            let store = context.environment.terminalImageStore
        {
            for index in 0..<stale.pictureCount {
                let old = GradientGraphicsContext.token(pictureToken, forFrame: index, of: stale.pictureCount)
                if index >= built.pictureCount
                    || old != GradientGraphicsContext.token(pictureToken, forFrame: index, of: built.pictureCount)
                {
                    store.release(token: old)
                }
            }
        }
        box.value = built
        return built
    }

    /// The rows of a picture bar's pass of `frameCount` frames: one picture for each
    /// distinct whole-pixel shift the pass reaches (`IndeterminateRaster.shifts(count:pixels:)`),
    /// or fewer where shifts draw the same pixels, sent once and named by every frame
    /// showing it, and the pass cut to one repeat where it repeats
    /// (`IndeterminateRenderer.repeatLength(of:)`) — or `nil` when the box has no
    /// pixels, a colour of the ramp has no RGB, or the store names no row, and the bar
    /// is drawn in glyphs.
    private func pictureFrames(
        width: Int, frameCount: Int, configuration: IndeterminateConfiguration,
        graphics: GradientGraphicsContext, palette: any Palette, terminalColors: TerminalColors
    ) -> [String]? {
        guard
            let pixels = IndeterminateRenderer.states(
                of: configuration, width: width, cellPixels: graphics.cellPixels)
        else { return nil }
        let shifts = IndeterminateRaster.shifts(count: frameCount, pixels: pixels)
        // As many tokens as the context holds, which it releases, whether or not each
        // ends up naming a picture.
        guard shifts.distinct.count == graphics.frames,
            let drawn = IndeterminateRaster.frames(
                width: width, shifts: shifts.distinct, configuration: configuration,
                cellPixels: graphics.cellPixels, palette: palette)
        else { return nil }
        // Compared by their pixels before any is placed: a ramp that repeats across the
        // track draws one picture at two shifts, and each is sent and held once, under
        // the first tokens.
        var pictures: [GradientRaster.Picture] = []
        var indexOfPixels: [[UInt8]: Int] = [:]
        let pictureOfShift = drawn.map { picture in
            if let index = indexOfPixels[picture.bytes] { return index }
            indexOfPixels[picture.bytes] = pictures.count
            pictures.append(picture)
            return pictures.count - 1
        }
        let named = shifts.frames.map { pictureOfShift[$0] }
        let rows = pictures.enumerated().compactMap { index, picture in
            graphics.store.placeholderRows(
                token: graphics.token(forFrame: index),
                signature: IndeterminateFrameSignature(
                    configuration: configuration, width: picture.width,
                    height: picture.height, frame: index, count: pictures.count,
                    terminalColors: terminalColors),
                columns: width, rows: 1,
                pixels: { (picture.bytes, picture.format, picture.width, picture.height) }
            )?.first
        }
        guard rows.count == pictures.count else { return nil }
        return named.prefix(IndeterminateRenderer.repeatLength(of: named)).map { rows[$0] }
    }

    // MARK: - Label Line Rendering

    /// The label's lines, with label left-aligned and currentValueLabel
    /// right-aligned on the first, the label giving way where the two do not
    /// fit (``CaptionValueLine``). None where nothing shows, so a blank label
    /// (`ProgressView("")`) doesn't push the bar down by an empty row. Used by
    /// both `sizeThatFits` and `renderToBuffer` so their heights agree.
    private func labelLines(width: Int, context: RenderContext) -> [String] {
        guard hasLabelLine else { return [] }
        let labelBuffer: FrameBuffer
        // `.labelsHidden()` takes the CAPTION, not the readout: the
        // `currentValueLabel` states the value the bar is showing, which is the
        // control's content rather than a name for it. With both gone the line
        // is blank and goes, so the bar moves up.
        // Each label under its OWN child identity: they are caller-supplied
        // @ViewBuilder content, and rendered at the core's identity a
        // composite label's first @State landed on the core's cycle-cache
        // slot — and the two labels landed on each other. The collision class
        // 778699f5 closed; these two sites were missed instances.
        if let labelView = label, !(labelView is EmptyView),
            !context.environment.controlLabelsAreHidden {
            labelBuffer = TUIView.renderToBuffer(
                labelView,
                context: CaptionValueLine.context(context)
                    .withChildIdentity(erasedType: type(of: labelView), index: 0))
        } else {
            labelBuffer = FrameBuffer()
        }

        let valueBuffer: FrameBuffer
        if let valueView = currentValueLabel, !(valueView is EmptyView) {
            valueBuffer = TUIView.renderToBuffer(
                valueView,
                context: context.withChildIdentity(erasedType: type(of: valueView), index: 1))
        } else {
            valueBuffer = FrameBuffer()
        }

        return CaptionValueLine.lines(
            caption: labelBuffer.lines, value: valueBuffer.lines.first ?? "", width: width)
    }

    // MARK: - Bar Line Rendering

    /// The indeterminate bar's frame at `elapsed` on the frame clock, as its run would
    /// show it, and when it next changes. See
    /// `IndeterminateRenderer.frame(atElapsed:width:style:fillColor:backgroundColor:accentColor:palette:speed:)`.
    private func indeterminateFrame(
        width: Int, palette: any Palette, context: RenderContext, elapsed: Double
    ) -> (row: ClaimingRow, nextChangeNanos: Int64?) {
        IndeterminateRenderer.frame(
            atElapsed: elapsed, width: width, style: context.environment.indeterminateStyle,
            fillColor: TrackFill(environment: context.environment, palette: palette).colour, backgroundColor: palette.foregroundTertiary,
            accentColor: palette.accent, palette: palette,
            speed: context.environment.indicatorAnimationSpeeds.speed(for: .indeterminateProgress))
    }

    /// Renders the progress bar line — a determinate track, or an animated
    /// indeterminate sweep when there is no measurable progress.
    private func renderBarLine(
        width: Int, palette: any Palette, context: RenderContext, elapsed: Double
    ) -> ClaimingRow {
        guard let fraction = fractionCompleted else {
            // The frame's own claims, exact for the one frame this is. Reached by a
            // measure pass, which draws nothing, and by a track with no cells; the
            // fallback above draws the same frame.
            return indeterminateFrame(width: width, palette: palette, context: context, elapsed: elapsed).row
        }
        let fill = TrackFill(environment: context.environment, palette: palette)
        return TrackRenderer.render(
            fraction: fraction,
            width: width,
            style: style,
            fillColor: fill.colour,
            backgroundColor: palette.foregroundTertiary,
            accentColor: palette.accent,
            fillScaling: context.environment.trackFillGradientScaling,
            backgroundScaling: context.environment.trackBackgroundGradientScaling,
            fillRamp: fill.ramp,
            palette: palette,
            ascii: context.textSpelling.isASCII,
            graphics: context.gradientGraphics(token: "track-\(context.identity.path)")
        )
    }
}
