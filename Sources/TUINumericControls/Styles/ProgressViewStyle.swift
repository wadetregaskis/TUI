//  🖥️ TUI — A Terminal UI framework for Swift
//  ProgressViewStyle.swift
//
//  How a ProgressView draws — SwiftUI's open style protocol, and its linear
//  and circular built-ins.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// MARK: - Configuration

/// What a ``ProgressViewStyle`` is given to draw one progress view.
public struct ProgressViewStyleConfiguration {
    /// The progress view's label, which says what is in progress, with its
    /// concrete type hidden.
    nonisolated public struct Label: View {
        let content: AnyView

        @MainActor public var body: some View { content }
    }

    /// The progress view's current-value label, such as "3 of 10 files",
    /// with its concrete type hidden.
    nonisolated public struct CurrentValueLabel: View {
        let content: AnyView

        @MainActor public var body: some View { content }
    }

    /// How much of the work is done: `0.0` before it starts, `1.0` once it
    /// is finished, and `nil` when there is no telling.
    public let fractionCompleted: Double?

    /// The label saying what is in progress, or `nil` if there isn't one.
    public var label: Label?

    /// The label showing how far along the work is, or `nil` if there isn't
    /// one.
    public var currentValueLabel: CurrentValueLabel?

    /// The track the progress view was given with `trackStyle(_:)`, carried so
    /// a `ProgressView(configuration)` draws its bar the same way.
    var track: TrackStyle = .block
}

// MARK: - Protocol

/// A way of drawing progress views, which you can give every progress view in
/// a part of your interface at once.
///
/// ```swift
/// struct PercentStyle: ProgressViewStyle {
///     func makeBody(configuration: Configuration) -> some View {
///         let percent = Int((configuration.fractionCompleted ?? 0) * 100)
///         Text("\(percent)%")
///     }
/// }
/// ```
@preconcurrency @MainActor
public protocol ProgressViewStyle {
    /// The type of view this style draws a progress view as.
    associatedtype Body: View

    /// Draws one progress view in this style.
    ///
    /// - Parameter configuration: The fraction done and the labels of the
    ///   progress view to draw.
    @MainActor @ViewBuilder
    func makeBody(configuration: Configuration) -> Body

    /// What this style is given to draw a progress view with.
    typealias Configuration = ProgressViewStyleConfiguration
}

extension ProgressViewStyle {
    /// This style's body, type-erased — opening the existential the
    /// environment holds.
    @MainActor
    func makeAnyBody(configuration: Configuration) -> AnyView {
        AnyView(makeBody(configuration: configuration))
    }
}

/// A built-in style the progress view draws itself, procedurally, as a bar
/// with its track — rather than through a body.
nonisolated protocol LinearProgressViewStyleKind: ProgressViewStyle {}

/// The bar a built-in linear style draws for `configuration`.
@MainActor
private func linearBar(_ configuration: ProgressViewStyleConfiguration) -> some View {
    _ProgressViewCore(
        fractionCompleted: configuration.fractionCompleted, style: configuration.track,
        label: configuration.label, currentValueLabel: configuration.currentValueLabel)
}

// MARK: - Built-in styles

/// The style a progress view gets when none is chosen: the linear bar, as on
/// macOS.
nonisolated public struct DefaultProgressViewStyle: LinearProgressViewStyleKind, Equatable, Sendable {
    /// Makes the style a progress view gets when none is chosen.
    public init() {}

    @MainActor public func makeBody(configuration: Configuration) -> some View {
        linearBar(configuration)
    }
}

/// Draws progress as a bar along a row, which fills from the left as the work
/// gets done.
nonisolated public struct LinearProgressViewStyle: LinearProgressViewStyleKind, Equatable, Sendable {
    /// Makes the bar style.
    public init() {}

    @MainActor public func makeBody(configuration: Configuration) -> some View {
        linearBar(configuration)
    }
}

/// Draws progress as a ring, or as a spinner when the amount done is unknown.
///
/// Determinate, a ring that fills (the ``Gauge``'s circular capacity style,
/// three rows tall); indeterminate, a ``Spinner`` — SwiftUI's own fallback
/// where no determinate circle is available.
nonisolated public struct CircularProgressViewStyle: ProgressViewStyle, Equatable, Sendable {
    /// Makes the ring style.
    public init() {}

    @MainActor public func makeBody(configuration: Configuration) -> some View {
        if let fraction = configuration.fractionCompleted {
            Gauge(value: fraction) {
                configuration.label
            } currentValueLabel: {
                configuration.currentValueLabel
            }
            .gaugeStyle(.accessoryCircularCapacity)
        } else {
            HStack(spacing: 1) {
                Spinner()
                configuration.label
            }
        }
    }
}

extension ProgressViewStyle where Self == DefaultProgressViewStyle {
    /// The style a progress view gets when none is chosen: the linear bar.
    public static var automatic: DefaultProgressViewStyle { DefaultProgressViewStyle() }
}

extension ProgressViewStyle where Self == LinearProgressViewStyle {
    /// Draws progress as a bar along a row, which fills from the left.
    public static var linear: LinearProgressViewStyle { LinearProgressViewStyle() }
}

extension ProgressViewStyle where Self == CircularProgressViewStyle {
    /// Draws progress as a ring that fills, or as a spinner when the amount
    /// done is unknown.
    public static var circular: CircularProgressViewStyle { CircularProgressViewStyle() }
}

// MARK: - Environment

extension EnvironmentValues {
    private struct ProgressViewStyleKey: EnvironmentKey {
        static var defaultValue: StyleChain<any ProgressViewStyle> { StyleChain(DefaultProgressViewStyle()) }
    }

    /// The style progress views in this environment draw with, and the ones
    /// outside it. See ``StyleChain``.
    var progressViewStyleChain: StyleChain<any ProgressViewStyle> {
        get { self[ProgressViewStyleKey.self] }
        set { self[ProgressViewStyleKey.self] = newValue }
    }
}

extension View {
    /// Draws every progress view inside this view in `style`.
    ///
    /// ```swift
    /// ProgressView(value: 0.5)
    ///     .progressViewStyle(.circular)
    /// ```
    ///
    /// The bar a linear style draws is chosen with ``ProgressView/trackStyle(_:)``.
    ///
    /// - Parameter style: How to draw the progress views.
    /// - Returns: A view whose progress views use `style`.
    nonisolated public func progressViewStyle<S: ProgressViewStyle>(_ style: S) -> some View {
        transformEnvironment(\.progressViewStyleChain) { $0 = $0.pushing(style) }
    }
}

// MARK: - Drawing one

/// A progress view drawn through the style in force: a built-in linear one
/// procedurally, unerased; anything else through its body, which sees the
/// style outside it so a `ProgressView(configuration)` there draws as that
/// style would.
///
/// Reads the style from the context and draws the chosen view in place,
/// rather than holding an `@Environment` and an `if`/`else` in a body: as a
/// composite every bar paid a body evaluation and a `ConditionalView` level on
/// both walks, for a branch the default style never takes. A linear bar draws
/// its core where it stands; a style's body draws under a branch identity of
/// its own, so the two never read each other's state.
struct _StyledProgressView<Label: View, CurrentValueLabel: View>: View, Renderable, Layoutable {
    let fractionCompleted: Double?
    let track: TrackStyle
    let label: Label?
    let currentValueLabel: CurrentValueLabel?

    var body: Never {
        fatalError("_StyledProgressView renders via Renderable")
    }

    /// The built-in linear bar.
    private var core: _ProgressViewCore<Label, CurrentValueLabel> {
        _ProgressViewCore(
            fractionCompleted: fractionCompleted, style: track, label: label,
            currentValueLabel: currentValueLabel)
    }

    /// `styles`' style's body, seeing the styles outside it.
    private func styledBody(_ styles: StyleChain<any ProgressViewStyle>) -> some View {
        styles.style.makeAnyBody(
            configuration: ProgressViewStyleConfiguration(
                fractionCompleted: fractionCompleted,
                label: label.map { ProgressViewStyleConfiguration.Label(content: AnyView($0)) },
                currentValueLabel: currentValueLabel.map {
                    ProgressViewStyleConfiguration.CurrentValueLabel(content: AnyView($0))
                },
                track: track)
        )
        .environment(\.progressViewStyleChain, styles.inside)
    }

    /// Whether `style` is a built-in linear style — one of the two conformers of
    /// the internal ``LinearProgressViewStyleKind`` — asked by metatype identity.
    ///
    /// Two pointer compares, where `style is any LinearProgressViewStyleKind` was a
    /// `swift_dynamicCast` to a constrained existential, a conformance-cache probe
    /// on every measure and every render: 134 µs of a frame of 200 progress bars.
    /// Exact because the protocol is internal and has exactly these two
    /// conformers; the assert says so if a third is ever added. NOT a public
    /// requirement on ``ProgressViewStyle``, which is SwiftUI's protocol and
    /// keeps SwiftUI's shape.
    private static func drawsLinearBar(_ style: any ProgressViewStyle) -> Bool {
        let styleType = type(of: style)
        let isLinear = styleType == DefaultProgressViewStyle.self || styleType == LinearProgressViewStyle.self
        assert(
            isLinear == (style is any LinearProgressViewStyleKind),
            "a LinearProgressViewStyleKind conformer drawsLinearBar does not name")
        return isLinear
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        let styles = context.environment.progressViewStyleChain
        if Self.drawsLinearBar(styles.style) {
            // In place, at this view's own identity and context: what the generic
            // `renderToBuffer` does for the core (not Animatable, so no
            // substitution) minus its clamp — which the render that reached this
            // one applies to the same context anyway, and a clamp is idempotent.
            return core.renderToBuffer(context: context)
        }
        return TUIView.renderToBuffer(styledBody(styles), context: context.withBranchIdentity("styled"))
    }

    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        let styles = context.environment.progressViewStyleChain
        if Self.drawsLinearBar(styles.style) {
            // In place, with no measure memo entry of its own. `measureChild` here
            // was a second entry at this view's identity, for the same proposal and
            // the same reads (the style chain is not volatile), so it could never
            // serve a miss of this view's own entry — it was only ever stored, at
            // the cost of a value hash, a key, a lookup, a lease and a store per
            // bar per pass. `isMeasuring` as `measureChild` would have set it.
            if context.isMeasuring { return core.sizeThatFits(proposal: proposal, context: context) }
            var measuring = context
            measuring.isMeasuring = true
            return core.sizeThatFits(proposal: proposal, context: measuring)
        }
        return measureChild(styledBody(styles), proposal: proposal, context: context.withBranchIdentity("styled"))
    }
}

extension ProgressView
where
    Label == ProgressViewStyleConfiguration.Label,
    CurrentValueLabel == ProgressViewStyleConfiguration.CurrentValueLabel
{
    /// Makes a progress view from the configuration a style was given.
    ///
    /// Use it inside a ``ProgressViewStyle``'s
    /// ``ProgressViewStyle/makeBody(configuration:)`` to draw the progress view
    /// as the style outside the custom one would, and add to it.
    ///
    /// - Parameter configuration: The properties of the progress view.
    public init(_ configuration: ProgressViewStyleConfiguration) {
        self.init(
            fractionCompleted: configuration.fractionCompleted, style: configuration.track,
            label: configuration.label, currentValueLabel: configuration.currentValueLabel)
    }
}
