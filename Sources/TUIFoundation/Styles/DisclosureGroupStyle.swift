//  🖥️ TUI — A Terminal UI framework for Swift
//  DisclosureGroupStyle.swift
//
//  How a DisclosureGroup draws its label, its content and the control that
//  shows and hides the content — SwiftUI's open style protocol.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIView

// MARK: - Configuration

/// What a ``DisclosureGroupStyle`` is given to draw one disclosure group with.
public struct DisclosureGroupStyleConfiguration {
    /// The group's label, type-erased, for a style to place.
    nonisolated public struct Label: View {
        let content: AnyView

        @MainActor public var body: some View { content }
    }

    /// The group's content, type-erased, built only when a style
    /// places it — a style that shows it only while expanded builds nothing for
    /// a collapsed group, as the automatic style does.
    nonisolated public struct Content: View {
        let make: @MainActor () -> AnyView

        @MainActor public var body: some View { make() }
    }

    /// The label for the disclosure group.
    public let label: Label

    /// The content of the disclosure group.
    public let content: Content

    /// Whether the group is open, showing its content. A style sets it to open
    /// or close the group.
    @Binding public var isExpanded: Bool
}

// MARK: - The label's guides

// An `AnyView` passes no guide out of itself (B-LAYOUT-2, `Documentation/Historical/Layout and geometry/Alignment
// guides that travel out of their view.md`). A disclosure group's label is always held in one, by the framework and
// not by the app that wrote the label, and there is one to a header, so it is opened here. Measured:
// `Tools/SwiftUIProbes/Small parity items (1228)/smallbits.out`, "disclosure".
/// The label answers with the guides the app's own view sets, through its
/// erasure, as SwiftUI's does: `.alignmentGuide(VerticalAlignment.center) { _ in 0 }`
/// on a label of several lines puts the triangle at its first.
@MainActor extension DisclosureGroupStyleConfiguration.Label: AlignmentGuideQuerying {
    public static var _providesAlignmentGuide: Bool { true }

    package func explicitGuide(
        _ query: AlignmentGuideQuery, in dimensions: ViewDimensions, context: RenderContext
    ) -> Double? {
        // Where the body's `AnyView` draws, and its content with it.
        let contentContext = context.withChildIdentity(type: AnyView.self)
        func ask<V: View>(_ view: V) -> Double? {
            TUIFoundation.explicitGuide(of: view, query, in: dimensions, context: contentContext)
        }
        return ask(content.erasedView)
    }
}

// MARK: - Protocol

/// A way of drawing disclosure groups, and of opening and closing them,
/// which you can give every group in a part of your interface at once.
///
/// ```swift
/// struct ArrowDisclosureStyle: DisclosureGroupStyle {
///     func makeBody(configuration: Configuration) -> some View {
///         VStack(alignment: .leading, spacing: 0) {
///             Button(configuration.isExpanded ? "▼" : "▶") {
///                 configuration.isExpanded.toggle()
///             }
///             if configuration.isExpanded {
///                 configuration.content.padding(.leading, 2)
///             }
///         }
///     }
/// }
/// ```
@preconcurrency @MainActor
public protocol DisclosureGroupStyle {
    /// The type of view this style draws a disclosure group as.
    associatedtype Body: View

    /// Draws one disclosure group in this style.
    ///
    /// - Parameter configuration: The group's label, content and open state.
    @MainActor @ViewBuilder
    func makeBody(configuration: Configuration) -> Body

    /// What the style is given to draw a group with.
    typealias Configuration = DisclosureGroupStyleConfiguration
}

extension DisclosureGroupStyle {
    /// This style's body, type-erased — opening the existential the
    /// environment holds.
    @MainActor
    func makeAnyBody(configuration: Configuration) -> AnyView {
        AnyView(makeBody(configuration: configuration))
    }
}

// MARK: - The automatic style

/// The default disclosure group style: a triangle beside the label that shows
/// and hides the content, indented under the label.
///
/// The header is one button: Return, Space or a click toggles it, Right opens
/// and Left closes — as an outline row does everywhere else in this framework.
nonisolated public struct AutomaticDisclosureGroupStyle: DisclosureGroupStyle, Equatable, Sendable {
    /// Creates an automatic disclosure group style.
    public init() {}

    @MainActor public func makeBody(configuration: Configuration) -> some View {
        // Captured once: the closures below run on a later key or click, long
        // after this body returned, and must write through the same binding
        // this frame read. A `Binding` is a pair of closures, so this is a copy
        // of two references, not a snapshot of the value.
        let expansion = configuration.$isExpanded
        VStack(alignment: .leading, spacing: 0) {
            Button(
                action: { expansion.wrappedValue.toggle() },
                label: {
                    HStack(spacing: DisclosureMetrics.glyphSpacing) {
                        // `verbatim`: a triangle is a glyph, not a localization key.
                        Text(verbatim: expansion.wrappedValue
                            ? TerminalSymbols.disclosureExpanded
                            : TerminalSymbols.disclosureCollapsed)
                        configuration.label
                    }
                }
            )
            // Borderless, in the secondary tier rather than the accent: a
            // disclosure stays quieter than the controls beside it (owner,
            // 2026-11-21, O-17 (a)).
            .buttonStyle(.disclosure)
            // Left closes and Right opens, which is what an outline view does
            // everywhere else in this framework — a `List(_:children:)` has
            // answered these keys since it gained a tree, and a disclosure that
            // did not was the odd one out. They SET rather than toggle, so
            // holding Right on an open group does nothing rather than shutting
            // it.
            .buttonKeyExtras(keys: [.left, .right]) { event in
                let wanted = event.key == .right
                guard expansion.wrappedValue != wanted else {
                    // Nothing to do here. Right is still the disclosure's — a
                    // group that is already open should not hand the key on and
                    // move the focus sideways. Left is not: once there is
                    // nothing left to close, it belongs to whatever encloses
                    // this group.
                    return wanted
                }
                expansion.wrappedValue = wanted
                return true
            }

            if expansion.wrappedValue {
                // Its rows past the lazy stack's threshold are built only
                // while on screen, in scroll content
                // (`ImplicitColumnWindowing.swift`).
                configuration.content.windowingItsRows().padding(.leading, DisclosureMetrics.contentIndent)
            }
        }
    }
}

extension DisclosureGroupStyle where Self == AutomaticDisclosureGroupStyle {
    /// The style a disclosure group gets when none is chosen: a triangle
    /// beside the label, with the content indented under it.
    public static var automatic: AutomaticDisclosureGroupStyle { AutomaticDisclosureGroupStyle() }
}

// MARK: - Environment

extension EnvironmentValues {
    private struct DisclosureGroupStyleKey: EnvironmentKey {
        static var defaultValue: any DisclosureGroupStyle { AutomaticDisclosureGroupStyle() }
    }

    /// The style disclosure groups in this environment draw with.
    var disclosureGroupStyle: any DisclosureGroupStyle {
        get { self[DisclosureGroupStyleKey.self] }
        set { self[DisclosureGroupStyleKey.self] = newValue }
    }
}

extension View {
    /// Gives every disclosure group inside this view the style you pass.
    ///
    /// - Parameter style: The style to apply.
    /// - Returns: A view whose disclosure groups use `style`.
    nonisolated public func disclosureGroupStyle<S: DisclosureGroupStyle>(_ style: S) -> some View {
        environment(\.disclosureGroupStyle, style)
    }
}

/// A disclosure group drawn through the style in force: the automatic one
/// unerased, which is the case nearly every group is in.
struct _StyledDisclosureGroup: View {
    let configuration: DisclosureGroupStyleConfiguration
    @Environment(\.disclosureGroupStyle) private var style

    @ViewBuilder var body: some View {
        if style is AutomaticDisclosureGroupStyle {
            AutomaticDisclosureGroupStyle().makeBody(configuration: configuration)
        } else {
            style.makeAnyBody(configuration: configuration)
        }
    }
}

// MARK: - Environment without reflection

extension _StyledDisclosureGroup: ResolvesOwnEnvironment {
    package func resolveOwnEnvironment(_ environment: EnvironmentValues) {
        _style.resolveEnvironment(environment)
    }
}
