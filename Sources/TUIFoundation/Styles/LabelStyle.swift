//  🖥️ TUI — A Terminal UI framework for Swift
//  LabelStyle.swift
//
//  How a ``Label`` arranges its title and icon — and, more usefully in a
//  terminal, which of the two it shows at all.
//
//  Modelled on ``ButtonStyle``: an open protocol with `makeBody(configuration:)`,
//  because this is pure recomposition of two views the caller already supplied.
//  Anything a custom style wants to do here, a terminal can do.
//
//  Created by Wade Tregaskis
//  License: MIT

// MARK: - Configuration

/// The title and icon a ``LabelStyle`` arranges.
public struct LabelStyleConfiguration {
    /// A type-erased title view of a label.
    public typealias Title = AnyView

    /// A type-erased icon view of a label.
    public typealias Icon = AnyView

    /// The label's title view.
    public let title: Title

    /// The label's icon view.
    public let icon: Icon

    /// Whether the icon can actually be drawn.
    ///
    /// `false` when ``Label/init(_:systemImage:)-(LocalizedStringKey,_)`` could not resolve the SF
    /// Symbol — no glyph, or no font that carries it. A style that would show
    /// only the icon shows the title instead rather than rendering an empty
    /// label; see ``IconOnlyLabelStyle``.
    public let iconIsVisible: Bool
}

// MARK: - Protocol

/// A type that arranges a ``Label``'s title and icon, mirroring SwiftUI's
/// `LabelStyle`.
///
/// Apply one with ``View/labelStyle(_:)``:
///
/// ```swift
/// Label("Favourites", systemImage: "star.fill")
///     .labelStyle(.titleOnly)
/// ```
///
/// The style applies to every label in the subtree, which is the point: a whole
/// toolbar can drop to ``IconOnlyLabelStyle`` when the terminal is narrow
/// without every call site changing.
///
/// ## Styles and the render cache
///
/// ``View/labelStyle(_:)`` puts the style into the environment, and the render
/// cache keeps memoized subtrees honest by comparing each injected value with
/// the one applied there last frame. A value it cannot compare may have changed
/// under a buffer it is about to serve with nothing able to notice, so every
/// memo below one declines to cache at all.
///
/// All four built-in styles are therefore `Equatable`. Without that, the very
/// thing this protocol is for — a whole toolbar dropping to
/// ``IconOnlyLabelStyle`` — turned memoization off for that entire subtree.
/// None of them holds anything, so `==` within a type is vacuously true and
/// every instance of one arranges a label identically. Between types it is the
/// downcast in the comparison that answers, which is what a label needs: the
/// style's dynamic type is the whole of the arrangement, so a title replaced by
/// an icon must read as a change, and does.
///
/// A custom style need not conform: one that does not simply turns memoization
/// off below itself, which costs render time rather than correctness.
///
/// - Note: SwiftUI's label styles declare no such conformance, and this is one
///   of the places a terminal renderer has to differ. SwiftUI diffs the view
///   graph the compiler builds for it and never has to ask whether an
///   environment value changed; TUI re-runs `body` and compares values, so
///   here the question must be answerable.
@preconcurrency @MainActor
public protocol LabelStyle {
    /// A view that represents the body of a label.
    associatedtype Body: View

    /// Creates a view that represents the body of a label.
    ///
    /// - Parameter configuration: The title and icon being styled.
    /// - Returns: A view describing the label's appearance.
    @MainActor @ViewBuilder
    func makeBody(configuration: Configuration) -> Body

    /// The properties of a label.
    typealias Configuration = LabelStyleConfiguration
}

extension LabelStyle {
    /// This style's body for `configuration`, type-erased.
    ///
    /// Call sites hold the style as `any LabelStyle`; this opens the
    /// existential so ``makeBody(configuration:)`` can return its concrete
    /// ``Body``. The same trick ``ButtonStyle/makeBuffer(configuration:context:)``
    /// uses, erased rather than rendered because ``Label`` composes its result
    /// into a real `body`.
    @MainActor
    func makeAnyBody(configuration: Configuration) -> AnyView {
        AnyView(makeBody(configuration: configuration))
    }
}

// MARK: - Built-in Styles

/// The default: the icon, a cell of space, then the title.
///
/// The icon opts out of text decorations an enclosing view cascades — a
/// ``Link`` underlining its label, say — because an underline clashes with a
/// glyph's own strokes. The title still honours them.
///
/// `Equatable` for the reason given under ``LabelStyle``: a memo below a value
/// the render cache cannot compare declines to cache. It holds nothing, so
/// every instance arranges a label identically.
nonisolated public struct DefaultLabelStyle: LabelStyle, Equatable, Sendable {
    /// Creates the default label style.
    public init() {}

    @MainActor public func makeBody(configuration: Configuration) -> some View {
        _IconAndTitle(configuration: configuration)
    }
}

/// Where ``_IconAndTitle`` lines its icon up with its title: a view's middle,
/// unless it says otherwise, as the title does (the middle of its first line).
private enum IconOnFirstTitleLineID: AlignmentID {
    static func defaultValue(in context: ViewDimensions) -> Double { Double(context.height) / 2 }
}

extension VerticalAlignment {
    fileprivate static let iconOnFirstTitleLine = Self(IconOnFirstTitleLineID.self)
}

/// The icon, a gap, then the title — the default style's arrangement, with the
/// gap and the icon's reserved width read from the environment
/// (``View/labelIconToTitleSpacing(_:)``, ``View/labelReservedIconWidth(_:)``).
private struct _IconAndTitle: View {
    let configuration: LabelStyleConfiguration
    @Environment(\.labelIconToTitleSpacing) private var spacing
    @Environment(\.labelReservedIconWidth) private var reservedIconWidth
    /// The list item tint, in a sidebar list's row (``ListItemTint``).
    @Environment(\.labelIconTint) private var iconTint
    /// Read for whether it decorates text at all (``undecoratedIcon``).
    @Environment(\.styleCascade) private var cascade

    @ViewBuilder var body: some View {
        if configuration.iconIsVisible {
            // The icon's middle level with the middle of the title's FIRST
            // line, as SwiftUI's label draws it: a wrapped title keeps its
            // icon beside the first line, and a one-line title sits at a tall
            // icon's middle (measured, `Tools/SwiftUIProbes/Labels beside
            // wrapping text`). `.center` put the icon beside the middle of a
            // wrapped title. The first line is the title's first row, so its
            // middle is half a row below that row's top.
            HStack(alignment: .iconOnFirstTitleLine, spacing: max(0, spacing)) {
                if let reservedIconWidth {
                    icon.frame(width: max(0, reservedIconWidth), alignment: .leading)
                } else {
                    icon
                }
                configuration.title
                    .alignmentGuide(.iconOnFirstTitleLine) { $0[.firstTextBaseline] + 0.5 }
            }
        } else {
            configuration.title
        }
    }

    /// The icon, without the title's text decorations — and in a sidebar
    /// list's row, in the list item tint.
    @ViewBuilder private var icon: some View {
        if let iconTint {
            undecoratedIcon.foregroundStyle(iconTint)
        } else {
            undecoratedIcon
        }
    }

    // Bug hunt FSTY-5.
    /// The icon with any underline or strikethrough the cascade hands down
    /// taken off: a `Link`'s underline, a struck-through to-do's line, drawn
    /// or sweeping.
    ///
    /// One layer stating both, and only where the cascade states either: a
    /// label under no decoration — nearly every one — draws its icon bare, so
    /// its `Text` keeps the empty-cascade fast path. It was always
    /// `.underline(false).strikethrough(false)`: two layers, one of them the
    /// animatable sweep with a clip of its own, to undo what was almost never
    /// there. A static `false` is all the sweep at rest
    /// stated — the icon's own sweep never moves — and the ancestor's clip only
    /// takes a strike off.
    ///
    /// The branch changes only when an entry stating a decoration comes or
    /// goes: `.underline(flag)` and `.strikethrough(flag)` state one either
    /// way, so toggling them keeps the icon's identity.
    @ViewBuilder private var undecoratedIcon: some View {
        if cascade.statesLineDecoration {
            configuration.icon.style(.text, Self.undecorated)
        } else {
            configuration.icon
        }
    }

    /// Neither underlined nor struck through.
    private static let undecorated = StyleAttributes(underline: false, strikethrough: false)
}

/// Shows the title and hides the icon.
///
/// `Equatable` on the same terms as ``DefaultLabelStyle``, and this is where the
/// type earns it: a frame that swaps this for ``IconOnlyLabelStyle`` draws
/// something with no character in common, and the comparison's downcast is what
/// says so.
nonisolated public struct TitleOnlyLabelStyle: LabelStyle, Equatable, Sendable {
    /// Creates a title-only label style.
    public init() {}

    @MainActor public func makeBody(configuration: Configuration) -> some View {
        configuration.title
    }
}

/// Shows the icon and hides the title.
///
/// `Equatable` on the same terms as ``DefaultLabelStyle``. The fallback below
/// does not weaken the conformance: `iconIsVisible` is the ``Label``'s own
/// stored property, so it travels in the memoized view's value rather than in
/// this environment value, and the style's equality neither answers for it nor
/// has to.
///
/// - Important: When the icon cannot be drawn — an unresolved SF Symbol, or no
///   font carrying it — this shows the **title** instead. SwiftUI can rely on a
///   symbol always rendering; a terminal cannot, and a label that silently
///   disappears is a worse outcome than one that is wider than asked for. Both
///   ``Label`` and this style agree on that fallback.
nonisolated public struct IconOnlyLabelStyle: LabelStyle, Equatable, Sendable {
    /// Creates an icon-only label style.
    public init() {}

    @MainActor public func makeBody(configuration: Configuration) -> some View {
        if configuration.iconIsVisible {
            configuration.icon
        } else {
            configuration.title
        }
    }
}

/// Shows both the title and the icon, whatever the context would otherwise
/// prefer.
///
/// `Equatable` on the same terms as ``DefaultLabelStyle``. It draws exactly what
/// ``DefaultLabelStyle`` draws while being a different type, so a comparison
/// across the two answers "changed" and drops a cache entry that would have been
/// good — a missed hit, never a stale serve.
nonisolated public struct TitleAndIconLabelStyle: LabelStyle, Equatable, Sendable {
    /// Creates a title-and-icon label style.
    public init() {}

    @MainActor public func makeBody(configuration: Configuration) -> some View {
        DefaultLabelStyle().makeBody(configuration: configuration)
    }
}

// MARK: - Style Shorthands

extension LabelStyle where Self == DefaultLabelStyle {
    /// The default style: icon then title, or just the title when the icon
    /// cannot be drawn.
    public static var automatic: Self { DefaultLabelStyle() }
}

extension LabelStyle where Self == TitleOnlyLabelStyle {
    /// A style that shows only the title.
    public static var titleOnly: Self { TitleOnlyLabelStyle() }
}

extension LabelStyle where Self == IconOnlyLabelStyle {
    /// A style that shows only the icon — falling back to the title when the
    /// icon cannot be drawn.
    public static var iconOnly: Self { IconOnlyLabelStyle() }
}

extension LabelStyle where Self == TitleAndIconLabelStyle {
    /// A style that shows both the title and the icon.
    public static var titleAndIcon: Self { TitleAndIconLabelStyle() }
}

// MARK: - Environment

/// Environment key for the label style.
private struct LabelStyleKey: EnvironmentKey {
    static var defaultValue: StyleChain<any LabelStyle> { StyleChain(DefaultLabelStyle()) }
}

extension EnvironmentValues {
    /// The style ``Label`` views render with. Set via ``View/labelStyle(_:)``.
    /// Default: ``DefaultLabelStyle``.
    ///
    /// The render cache compares this value between frames to decide whether
    /// what it memoized below is still good, so a style that is not `Equatable`
    /// turns memoization off in its subtree — see ``LabelStyle``.
    public var labelStyle: any LabelStyle {
        get { self[LabelStyleKey.self].style }
        set { self[LabelStyleKey.self] = self[LabelStyleKey.self].pushing(newValue) }
    }

    /// The style in force and the ones outside it — what ``Label/init(_:)``
    /// inside a custom style's body draws with. See ``StyleChain``.
    var labelStyleChain: StyleChain<any LabelStyle> {
        get { self[LabelStyleKey.self] }
        set { self[LabelStyleKey.self] = newValue }
    }
}

// MARK: - Modifier

extension View {
    /// Sets the style for labels within this view.
    ///
    /// ```swift
    /// VStack {
    ///     Label("Inbox", systemImage: "tray")
    ///     Label("Sent", systemImage: "paperplane")
    /// }
    /// .labelStyle(.titleOnly)
    /// ```
    ///
    /// - Parameter style: The label style to apply.
    /// - Returns: A view whose labels use the specified style.
    nonisolated public func labelStyle<S: LabelStyle>(_ style: S) -> some View {
        environment(\.labelStyle, style)
    }
}

// MARK: - Spacing

private struct LabelIconToTitleSpacingKey: EnvironmentKey {
    static let defaultValue = 1
}

private struct LabelReservedIconWidthKey: EnvironmentKey {
    static let defaultValue: Int? = nil
}

extension EnvironmentValues {
    /// The gap, in cells, between a label's icon and its title — one unless
    /// something sets it.
    public var labelIconToTitleSpacing: Int {
        get { self[LabelIconToTitleSpacingKey.self] }
        set { self[LabelIconToTitleSpacingKey.self] = newValue }
    }

    /// The width, in cells, reserved for a label's icon, or `nil` for the
    /// icon's own width.
    public var labelReservedIconWidth: Int? {
        get { self[LabelReservedIconWidthKey.self] }
        set { self[LabelReservedIconWidthKey.self] = newValue }
    }
}

extension View {
    /// Sets the spacing between the icon and title in labels.
    ///
    /// - Parameter spacing: The gap, in cells — TUI measures in whole cells
    ///   where SwiftUI measures in points.
    /// - Returns: A view whose labels use `spacing`.
    nonisolated public func labelIconToTitleSpacing(_ spacing: Int) -> some View {
        environment(\.labelIconToTitleSpacing, spacing.heldToStatedLength)
    }

    /// Sets the width reserved for icons in labels, so that titles beside
    /// icons of different widths line up.
    ///
    /// - Parameter value: The width, in cells, the icon is placed in, leading.
    /// - Returns: A view whose labels reserve `value` cells for their icons.
    nonisolated public func labelReservedIconWidth(_ value: Int) -> some View {
        environment(\.labelReservedIconWidth, value.heldToStatedLength)
    }
}

// MARK: - Environment without reflection

extension _IconAndTitle: ResolvesOwnEnvironment {
    package func resolveOwnEnvironment(_ environment: EnvironmentValues) {
        _spacing.resolveEnvironment(environment)
        _reservedIconWidth.resolveEnvironment(environment)
        _iconTint.resolveEnvironment(environment)
        _cascade.resolveEnvironment(environment)
    }
}
