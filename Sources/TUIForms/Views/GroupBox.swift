//  🖥️ TUI — A Terminal UI framework for Swift
//  GroupBox.swift
//
//  SwiftUI's GroupBox: a stylized view, with an optional label, that visually
//  collects a logical grouping of content — here its label, then the content
//  in a box drawn in the appearance's border, as ``Box`` draws one.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// MARK: - GroupBox

/// A box around content that belongs together, with a label above it if you
/// give one.
///
/// ```swift
/// GroupBox("Backups") {
///     Text(lastBackupSummary)
///     Toggle("Back up every night", isOn: $backsUpNightly)
/// }
/// ```
///
/// The default style draws the label, then the content in a bordered box — the
/// border the current ``Appearance`` draws, as `Box` uses. A style set with
/// ``View/groupBoxStyle(_:)`` lays it out instead.
nonisolated public struct GroupBox<Label: View, Content: View>: View {
    let label: Label
    let content: Content

    /// Creates a group box with a label of your own above it.
    ///
    /// - Parameters:
    ///   - content: A view builder producing the box's content.
    ///   - label: A view builder producing the label.
    public init(@ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label) {
        self.content = content()
        self.label = label()
    }

    @MainActor public var body: some View {
        _StyledGroupBox(
            configuration: GroupBoxStyleConfiguration(
                label: AnyView(label), content: _StyledContent(content)))
    }
}

extension GroupBox where Label == EmptyView {
    /// Creates a group box with no label: just the box around `content`.
    ///
    /// - Parameter content: A view builder producing the box's content.
    public init(@ViewBuilder content: () -> Content) {
        self.init(content: content, label: { EmptyView() })
    }
}

/// A group box with no label is a box round all it shows, so a detented
/// sheet's grabber goes into its top edge. A label sits above the box.
@MainActor extension GroupBox: DrawsBox where Label == EmptyView {}

extension GroupBox where Label == Text {
    /// Creates a group box titled with a localised string.
    ///
    /// A string **literal** binds here, so it is a lookup key — see
    /// ``LocalizedStringKey``.
    ///
    /// - Parameters:
    ///   - titleKey: The key for the group box's title.
    ///   - content: A view builder producing the box's content.
    public init(_ titleKey: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.init(content: content, label: { Text(titleKey) })
    }

    /// Creates a group box titled with a string, shown as written.
    ///
    /// - Parameters:
    ///   - title: The group box's title.
    ///   - content: A view builder producing the box's content.
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, @ViewBuilder content: () -> Content) {
        self.init(content: content, label: { Text(title) })
    }
}

extension GroupBox
where Label == GroupBoxStyleConfiguration.Label, Content == GroupBoxStyleConfiguration.Content {
    /// Makes the group box a style configuration describes.
    ///
    /// Use it inside a ``GroupBoxStyle``'s ``GroupBoxStyle/makeBody(configuration:)``
    /// to draw the box as the style outside the custom one would, and add to it.
    ///
    /// - Parameter configuration: What the style was given to draw.
    public init(_ configuration: GroupBoxStyleConfiguration) {
        self.label = configuration.label
        self.content = configuration.content
    }
}

// MARK: - Style

/// What a group box style is given to draw: the label and the content.
public struct GroupBoxStyleConfiguration {
    /// The type of the label, with the label's own type hidden.
    public typealias Label = AnyView

    /// The type of the content, with its own type hidden; its views lay out
    /// as separate children of a stack the style puts it in.
    public typealias Content = _StyledContent

    /// The group box's label: an empty view for a box with none.
    public let label: Label

    /// The views to draw inside the box.
    public let content: Content
}

/// A look for group boxes, which you can give every group box in a part of
/// your interface at once.
@preconcurrency @MainActor
public protocol GroupBoxStyle {
    /// The type of view this style draws a group box as.
    associatedtype Body: View

    /// Draws one group box in this style.
    ///
    /// - Parameter configuration: The group box's label and content.
    @MainActor @ViewBuilder
    func makeBody(configuration: Configuration) -> Body

    /// The label and content a style draws a group box from.
    typealias Configuration = GroupBoxStyleConfiguration
}

extension GroupBoxStyle {
    /// This style's body, type-erased — opening the existential the
    /// environment holds.
    @MainActor
    func makeAnyBody(configuration: Configuration) -> AnyView {
        AnyView(makeBody(configuration: configuration))
    }
}

/// The style a group box gets when none is chosen: the label, then the
/// content in a box with the appearance's border.
nonisolated public struct DefaultGroupBoxStyle: GroupBoxStyle, Equatable, Sendable {
    /// Creates the default group box style.
    public init() {}

    @MainActor public func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            configuration.label
            // Its rows past the lazy stack's threshold are built only while
            // on screen, in scroll content (`ImplicitColumnWindowing.swift`).
            Box {
                configuration.content.windowingItsRows()
            }
        }
    }
}

extension GroupBoxStyle where Self == DefaultGroupBoxStyle {
    /// The style a group box gets when none is chosen.
    public static var automatic: DefaultGroupBoxStyle { DefaultGroupBoxStyle() }
}

// MARK: - Environment

extension EnvironmentValues {
    private struct GroupBoxStyleKey: EnvironmentKey {
        static var defaultValue: StyleChain<any GroupBoxStyle> { StyleChain(DefaultGroupBoxStyle()) }
    }

    /// The group box style in force, and the ones outside it.
    var groupBoxStyleChain: StyleChain<any GroupBoxStyle> {
        get { self[GroupBoxStyleKey.self] }
        set { self[GroupBoxStyleKey.self] = newValue }
    }
}

extension View {
    /// Draws the group boxes in this view in `style`.
    ///
    /// - Parameter style: The style to draw them in.
    /// - Returns: A view whose group boxes use `style`.
    nonisolated public func groupBoxStyle<S: GroupBoxStyle>(_ style: S) -> some View {
        transformEnvironment(\.groupBoxStyleChain) { $0 = $0.pushing(style) }
    }
}

/// A group box drawn through the style in force. The style's body sees the
/// style outside it, so a `GroupBox(configuration)` in it draws as that style
/// would; with no custom style anywhere above, the default is drawn unerased.
private struct _StyledGroupBox: View {
    let configuration: GroupBoxStyleConfiguration
    @Environment(\.groupBoxStyleChain) private var styles

    @ViewBuilder var body: some View {
        if styles.isRoot {
            DefaultGroupBoxStyle().makeBody(configuration: configuration)
        } else {
            styles.style.makeAnyBody(configuration: configuration)
                .environment(\.groupBoxStyleChain, styles.inside)
        }
    }
}

// MARK: - Environment without reflection

extension _StyledGroupBox: ResolvesOwnEnvironment {
    package func resolveOwnEnvironment(_ environment: EnvironmentValues) {
        _styles.resolveEnvironment(environment)
    }
}
