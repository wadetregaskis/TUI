//  🖥️ TUI — A Terminal UI framework for Swift
//  LabeledContentStyle.swift
//
//  How a ``LabeledContent`` lays out its label and its content — SwiftUI's
//  open style protocol, modelled on ``LabelStyle``: pure recomposition of two
//  views the caller supplied, so anything a custom style wants to do here a
//  terminal can do.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// MARK: - Configuration

/// What a labelled-content style is given to draw: a label and its content.
public struct LabeledContentStyleConfiguration {
    /// The type of the label, with the label's own type hidden.
    public typealias Label = AnyView

    /// The type of the content, with the content's own type hidden.
    public typealias Content = AnyView

    /// The label to draw.
    public let label: Label

    /// The value or control the label names.
    public let content: Content
}

// MARK: - Protocol

/// A way of drawing labelled content, which you can give every
/// ``LabeledContent`` in a part of your interface at once.
///
/// ```swift
/// struct StackedLabeledContentStyle: LabeledContentStyle {
///     func makeBody(configuration: Configuration) -> some View {
///         VStack(alignment: .leading) {
///             configuration.label.bold()
///             configuration.content
///         }
///     }
/// }
/// ```
///
/// Applied inside a ``Form`` too: a form lays its labelled rows out in a column
/// of right-aligned labels itself, and a custom style takes that row over.
@preconcurrency @MainActor
public protocol LabeledContentStyle {
    /// The type of view this style draws labelled content as.
    associatedtype Body: View

    /// Draws one label and its content in this style.
    ///
    /// - Parameter configuration: The label and content being styled.
    @MainActor @ViewBuilder
    func makeBody(configuration: Configuration) -> Body

    /// The label and content a style draws from.
    typealias Configuration = LabeledContentStyleConfiguration
}

extension LabeledContentStyle {
    /// This style's body for `configuration`, type-erased — opening the
    /// existential the environment holds, as ``LabelStyle`` does.
    @MainActor
    func makeAnyBody(configuration: Configuration) -> AnyView {
        AnyView(makeBody(configuration: configuration))
    }
}

// MARK: - The built-in style

// Probes: Tools/SwiftUIProbes/Foreground style on controls (FGSWEEP)/fgsweep.out (the foreground style
// on a value and a field); Tools/SwiftUIProbes/Trailing values and labels (trailing multi-line values).
// Measured on macOS 15.8:
// - Standalone hugs; list row has leading label + trailing value; grouped form starts fields/sliders at 45%
//   (`_GroupedLabeledRow`).
// - Explicit `.foregroundStyle` wins over the secondary tier, reaching value text and fields whole.
// - A row of a TUI `Form` is laid out directly by `_FormFieldRow`, not through this style.
// - In a list row the leftover goes to the CONTENT via a flexible frame, not a Spacer beside it, because
//   Spacer and TextField are both width-flexible and would split the line. The label goes through
//   `_CollapsingLabel` so `.labelsHidden()` collapses the gap too.
// - Trailing multi-line content trails line by line via `EnvironmentValues.unstatedMultilineTextAlignment`
//   (measured on macOS 15.8) so it yields to any explicit alignment and does not bleed into presented
//   surfaces (found by the BUGS13 lane's second review when `.multilineTextAlignment(.trailing)` was used).
/// The default labelled content style, adapting its layout to where the row
/// appears:
///
/// - **On its own**, the row hugs its content right after the label, with a
///   field or slider filling the rest of the line and multi-line values aligned
///   to the leading edge.
/// - **In a ``List`` row**, the label leads and a fixed value sits at the
///   trailing edge (with each line of a multi-line value trailing-aligned); a
///   field or slider fills the remaining space after the label.
/// - **In a grouped ``Form``**, as in a list row, except that a field or slider
///   starts at 45% of the row width.
///
/// In a list row or grouped form, the content's text uses the secondary
/// foreground tier (muting plain value text while leaving interactive controls
/// at full contrast). An explicit ``View/foregroundStyle(_:)-(S)`` overrides
/// that tier for both values and controls. An explicit
/// ``View/multilineTextAlignment(_:)`` overrides the trailing line alignment.
nonisolated public struct AutomaticLabeledContentStyle: LabeledContentStyle, Equatable, Sendable {
    public init() {}

    @MainActor public func makeBody(configuration: Configuration) -> some View {
        _AutomaticLabeledContent(configuration: configuration)
    }
}

/// The automatic style's row, which reads where it stands.
struct _AutomaticLabeledContent: View {
    let configuration: LabeledContentStyleConfiguration
    @Environment(\.labeledContentPlacement) private var placement

    @ViewBuilder var body: some View {
        switch placement {
        case .standalone:
            _LabelledControlRow {
                HStack(spacing: 0) {
                    _CollapsingLabel(label: configuration.label, controlDisabled: false)
                    configuration.content
                }
            }
        case .listRow:
            _LabelledControlRow {
                HStack(spacing: 0) {
                    _CollapsingLabel(label: configuration.label, controlDisabled: false)
                    configuration.content
                        // As a grouped form's value (`_GroupedLabeledRow`).
                        .defaultForegroundStyle(.palette.foregroundSecondary)
                        .environment(\.unstatedMultilineTextAlignment, .trailing)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        case .groupedFormRow:
            _GroupedLabeledRow(label: configuration.label, content: configuration.content)
        }
    }
}

extension _AutomaticLabeledContent: ResolvesOwnEnvironment {
    package func resolveOwnEnvironment(_ environment: EnvironmentValues) {
        _placement.resolveEnvironment(environment)
    }
}

extension LabeledContentStyle where Self == AutomaticLabeledContentStyle {
    /// The default: lays the label and content out to suit where they stand,
    /// on their own, in a list's row or in a grouped form.
    public static var automatic: AutomaticLabeledContentStyle { AutomaticLabeledContentStyle() }
}

// MARK: - Environment

extension EnvironmentValues {
    private struct LabeledContentStyleKey: EnvironmentKey {
        static var defaultValue: StyleChain<any LabeledContentStyle> { StyleChain(AutomaticLabeledContentStyle()) }
    }

    /// The style labelled content in this environment draws with, and the ones
    /// outside it. See ``StyleChain``.
    var labeledContentStyleChain: StyleChain<any LabeledContentStyle> {
        get { self[LabeledContentStyleKey.self] }
        set { self[LabeledContentStyleKey.self] = newValue }
    }
}

extension View {
    /// Sets a style for labelled content.
    ///
    /// - Parameter style: The style to use.
    /// - Returns: A view whose labelled content uses `style`.
    nonisolated public func labeledContentStyle<S: LabeledContentStyle>(_ style: S) -> some View {
        transformEnvironment(\.labeledContentStyleChain) { $0 = $0.pushing(style) }
    }
}

// MARK: - Drawing one

/// Labeled content drawn through the style in force: the body of
/// ``LabeledContent``, and of a ``Form`` row whose style is a custom one.
///
/// The style's body sees the style outside it, so a `LabeledContent(configuration)`
/// a custom style draws decorates the content as it would otherwise look rather
/// than recursing into the custom style.
struct _StyledLabeledContent: View {
    let configuration: LabeledContentStyleConfiguration
    @Environment(\.labeledContentStyleChain) private var styles

    /// At the root — no custom style anywhere above — the automatic style is
    /// drawn unerased, which is the case nearly every row is in.
    @ViewBuilder var body: some View {
        if styles.isRoot {
            AutomaticLabeledContentStyle().makeBody(configuration: configuration)
        } else {
            styles.style.makeAnyBody(configuration: configuration)
                .environment(\.labeledContentStyleChain, styles.inside)
        }
    }
}

// MARK: - Environment without reflection

extension _StyledLabeledContent: ResolvesOwnEnvironment {
    package func resolveOwnEnvironment(_ environment: EnvironmentValues) {
        _styles.resolveEnvironment(environment)
    }
}
