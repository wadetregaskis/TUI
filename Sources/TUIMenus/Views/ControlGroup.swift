//  🖥️ TUI — A Terminal UI framework for Swift
//  ControlGroup.swift
//
//  SwiftUI's ControlGroup: semantically related controls, displayed in a way
//  that suits the context — side by side, or behind a menu.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// MARK: - ControlGroup

/// A container view that displays semantically-related controls in a
/// visually-appropriate manner for the context.
///
/// ```swift
/// ControlGroup {
///     Button("Bold") { … }
///     Button("Italic") { … }
/// } label: {
///     Text("Format")
/// }
/// ```
///
/// The default style draws the controls as one segmented face, caps at the
/// two ends and a rule between each pair, as a segmented `Picker` is drawn;
/// `.menu` and `.compactMenu` put them behind a menu that the group's label
/// opens.
///
/// In a pop-up menu, a group draws as it does in a Mac's menus. A `.palette`
/// group is one row of its controls side by side: the Left and Right arrows
/// move along it, and Up and Down leave it. Every other style is a submenu
/// that the group's label opens. With no label, a group in the default style
/// titles its submenu with its controls' titles joined by " / ", such as
/// "Cut / Copy"; in another style, its submenu has no title.
nonisolated public struct ControlGroup<Content: View>: View {
    let content: Content

    /// Creates a new control group with the specified children.
    ///
    /// - Parameter content: The views to display inside the group.
    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    @MainActor public var body: some View {
        // Through the configuration's content too: `ControlGroup(configuration)`
        // holds its labelled content in one.
        let parts =
            content as? any LabeledControlGroupParts
            ?? (content as? _StyledContent)?.underlying as? any LabeledControlGroupParts
        _StyledControlGroup(
            configuration: ControlGroupStyleConfiguration(
                label: parts?.erasedLabel ?? AnyView(EmptyView()),
                content: parts?.styledContent ?? _StyledContent(content)))
    }
}

/// A control group's content together with the label that describes it — what
/// ``ControlGroup/init(content:label:)`` holds, as SwiftUI's does.
nonisolated public struct LabeledControlGroupContent<Content: View, Label: View>: View {
    let content: Content
    let label: Label

    @MainActor public var body: some View {
        content
    }
}

/// How a control group finds a label in its content.
@MainActor
private protocol LabeledControlGroupParts {
    var erasedLabel: AnyView { get }
    var styledContent: _StyledContent { get }
}

@MainActor extension LabeledControlGroupContent: LabeledControlGroupParts {
    var erasedLabel: AnyView { AnyView(label) }
    var styledContent: _StyledContent { _StyledContent(content) }
}

extension ControlGroup {
    /// Creates a new control group with the specified content and a label.
    ///
    /// - Parameters:
    ///   - content: The views to display inside the group.
    ///   - label: A view that describes the purpose of the group.
    public init<C: View, L: View>(
        @ViewBuilder content: () -> C, @ViewBuilder label: () -> L
    ) where Content == LabeledControlGroupContent<C, L> {
        self.content = LabeledControlGroupContent(content: content(), label: label())
    }

    /// Creates a new control group with the specified content and a localized
    /// title for its label.
    ///
    /// - Parameters:
    ///   - titleKey: The key for the group's title.
    ///   - content: The views to display inside the group.
    public init<C: View>(
        _ titleKey: LocalizedStringKey, @ViewBuilder content: () -> C
    ) where Content == LabeledControlGroupContent<C, Text> {
        self.init(content: content, label: { Text(titleKey) })
    }

    /// Creates a new control group with the specified content and a title,
    /// shown as written.
    ///
    /// - Parameters:
    ///   - title: The group's title.
    ///   - content: The views to display inside the group.
    @_disfavoredOverload
    public init<C: View, S: StringProtocol>(
        _ title: S, @ViewBuilder content: () -> C
    ) where Content == LabeledControlGroupContent<C, Text> {
        self.init(content: content, label: { Text(title) })
    }

    /// Creates a new control group with the specified content, and a label from
    /// a localized title and an SF Symbol.
    ///
    /// - Parameters:
    ///   - titleKey: The key for the group's title.
    ///   - systemImage: The SF Symbol name for the label's icon.
    ///   - content: The views to display inside the group.
    public init<C: View>(
        _ titleKey: LocalizedStringKey, systemImage: String, @ViewBuilder content: () -> C
    ) where Content == LabeledControlGroupContent<C, Label<Text, _SymbolIcon>> {
        self.init(content: content, label: { Label(titleKey, systemImage: systemImage) })
    }

    /// Creates a new control group with the specified content, and a label from
    /// a title shown as written and an SF Symbol.
    ///
    /// - Parameters:
    ///   - title: The group's title.
    ///   - systemImage: The SF Symbol name for the label's icon.
    ///   - content: The views to display inside the group.
    @_disfavoredOverload
    public init<C: View, S: StringProtocol>(
        _ title: S, systemImage: String, @ViewBuilder content: () -> C
    ) where Content == LabeledControlGroupContent<C, Label<Text, _SymbolIcon>> {
        self.init(content: content, label: { Label(title, systemImage: systemImage) })
    }
}

extension ControlGroup where Content == ControlGroupStyleConfiguration.Content {
    /// Creates a control group based on a style configuration.
    ///
    /// Use it inside a ``ControlGroupStyle``'s
    /// ``ControlGroupStyle/makeBody(configuration:)`` to draw the group as the
    /// style outside the custom one would, and add to it. Its label goes with
    /// it.
    ///
    /// - Parameter configuration: The properties of the control group.
    nonisolated public init(_ configuration: ControlGroupStyleConfiguration) {
        self.content = _StyledContent(
            LabeledControlGroupContent(content: configuration.content, label: configuration.label))
    }
}

// MARK: - Style

/// The properties of a control group.
public struct ControlGroupStyleConfiguration {
    /// A type-erased label of a control group.
    public typealias Label = AnyView

    /// A type-erased content of a control group, whose views lay out as
    /// separate children of a stack the style puts it in.
    public typealias Content = _StyledContent

    /// A view that describes the effect of interacting with the control group:
    /// empty for a group built without one.
    public let label: Label

    /// A view that represents the content of the control group.
    public let content: Content
}

/// Defines the implementation of all control groups within a view hierarchy.
@preconcurrency @MainActor
public protocol ControlGroupStyle {
    /// A view representing the body of a control group.
    associatedtype Body: View

    /// Creates a view representing the body of a control group.
    ///
    /// - Parameter configuration: The properties of the control group instance
    ///   being created.
    @MainActor @ViewBuilder
    func makeBody(configuration: Configuration) -> Body

    /// The properties of a control group.
    typealias Configuration = ControlGroupStyleConfiguration
}

extension ControlGroupStyle {
    /// This style's body, type-erased — opening the existential the
    /// environment holds.
    @MainActor
    func makeAnyBody(configuration: Configuration) -> AnyView {
        AnyView(makeBody(configuration: configuration))
    }
}

// The look: the owner's ruling CONTROLGROUP-LOOK (a), 2026-10-23.
/// The controls as one segmented face, as macOS draws a control group and a
/// segmented `Picker` is drawn: caps only at the two ends, a rule between
/// each pair, `▐ − │ 100% │ + ▌` — or `( − │ 100% │ + )` under
/// `.controlStyle(.lines)` — the caps and rules a segmented picker's in the
/// family in force (``ControlEnds``). Each control is drawn as a segment
/// (``EnvironmentValues/isControlSegment``): a button's face without its
/// caps, on one row at any size, showing the focus in its label as a capless
/// face does. A group with no controls draws nothing, not two bare caps.
private struct _ControlStrip: View {
    let content: _StyledContent

    var body: some View {
        Group(subviews: content) { subviews in
            if !subviews.isEmpty {
                HStack(spacing: 0) {
                    ControlFaceCap(opening: true)
                    ForEach(subviews) { subview in
                        if subview.id != subviews.first?.id {
                            ControlFaceRule()
                        }
                        subview
                    }
                    .environment(\.isControlSegment, true)
                    ControlFaceCap(opening: false)
                }
            }
        }
    }
}

// Measured on macOS 15.8: Tools/SwiftUIProbes/Control groups in menus/groups.out.
/// A group of the segmented styles, which in a pop-up menu draws as macOS
/// draws it there: `.palette` as one row of its controls side by side, with no
/// title, and `.automatic` and `.navigation` as a submenu that the group's
/// label opens, as `.menu` does. An unlabelled `.automatic` group's submenu is
/// titled by its controls' titles, joined by " / "; an unlabelled
/// `.navigation` one's has no title, as macOS draws both.
private struct _SegmentedControlGroup: View {
    /// Which of the segmented styles the group is drawn in.
    enum Kind {
        case automatic, navigation, palette
    }

    let configuration: ControlGroupStyleConfiguration
    let kind: Kind

    @Environment(\.isInPopUpMenu) private var isInPopUpMenu

    @ViewBuilder var body: some View {
        if !isInPopUpMenu {
            _ControlStrip(content: configuration.content)
        } else if kind == .palette {
            _MenuPaletteRow(content: configuration.content)
        } else if kind == .automatic, configuration.isUnlabelled {
            Menu {
                configuration.content
            } label: {
                _MenuItemTitlesLabel(content: configuration.content)
            }
        } else {
            MenuControlGroupStyle().makeBody(configuration: configuration)
        }
    }
}

extension ControlGroupStyleConfiguration {
    /// Whether the group was built with no label: its label an `EmptyView`,
    /// however many times erased on the way here.
    @MainActor fileprivate var isUnlabelled: Bool {
        var current: any View = label
        while let erased = current as? AnyView { current = erased.erasedView }
        return current is EmptyView
    }
}

extension _SegmentedControlGroup: ResolvesOwnEnvironment {
    package func resolveOwnEnvironment(_ environment: EnvironmentValues) {
        _isInPopUpMenu.resolveEnvironment(environment)
    }
}

/// The default control group style: the controls as one segmented face, as a
/// segmented control. In a menu, a submenu that the group's label opens, or,
/// for a group with no label, titled by its controls' titles: "Cut / Copy".
nonisolated public struct AutomaticControlGroupStyle: ControlGroupStyle, Equatable, Sendable {
    @MainActor public func makeBody(configuration: Configuration) -> some View {
        _SegmentedControlGroup(configuration: configuration, kind: .automatic)
    }
}

/// A control group style that presents its content as a menu, which the
/// group's label opens.
nonisolated public struct MenuControlGroupStyle: ControlGroupStyle, Equatable, Sendable {
    /// Creates a menu control group style.
    public init() {}

    @MainActor public func makeBody(configuration: Configuration) -> some View {
        Menu {
            configuration.content
        } label: {
            configuration.label
        }
    }
}

/// A control group style that presents its content as a compact menu: the same
/// menu here, where a menu is already as compact as it gets.
nonisolated public struct CompactMenuControlGroupStyle: ControlGroupStyle, Equatable, Sendable {
    /// Creates a compact menu control group style.
    public init() {}

    @MainActor public func makeBody(configuration: Configuration) -> some View {
        MenuControlGroupStyle().makeBody(configuration: configuration)
    }
}

/// The navigation control group style, for back/forward and similar pairs: the
/// controls as one segmented face. In a menu, a submenu that the group's label
/// opens.
nonisolated public struct NavigationControlGroupStyle: ControlGroupStyle, Equatable, Sendable {
    /// Creates a navigation control group style.
    public init() {}

    @MainActor public func makeBody(configuration: Configuration) -> some View {
        _SegmentedControlGroup(configuration: configuration, kind: .navigation)
    }
}

/// A control group style that presents its content as a palette: in a menu,
/// one row of its controls side by side, showing their icons where they have
/// them; elsewhere, a segmented control, as SwiftUI draws it there too.
nonisolated public struct PaletteControlGroupStyle: ControlGroupStyle, Equatable, Sendable {
    /// Creates a palette control group style.
    public init() {}

    @MainActor public func makeBody(configuration: Configuration) -> some View {
        _SegmentedControlGroup(configuration: configuration, kind: .palette)
    }
}

extension ControlGroupStyle where Self == AutomaticControlGroupStyle {
    /// The default control group style.
    public static var automatic: AutomaticControlGroupStyle { AutomaticControlGroupStyle() }
}

extension ControlGroupStyle where Self == MenuControlGroupStyle {
    /// A control group style that presents its content as a menu.
    public static var menu: MenuControlGroupStyle { MenuControlGroupStyle() }
}

extension ControlGroupStyle where Self == CompactMenuControlGroupStyle {
    /// A control group style that presents its content as a compact menu.
    public static var compactMenu: CompactMenuControlGroupStyle { CompactMenuControlGroupStyle() }
}

extension ControlGroupStyle where Self == NavigationControlGroupStyle {
    /// The navigation control group style.
    public static var navigation: NavigationControlGroupStyle { NavigationControlGroupStyle() }
}

extension ControlGroupStyle where Self == PaletteControlGroupStyle {
    /// A control group style that presents its content as a palette.
    public static var palette: PaletteControlGroupStyle { PaletteControlGroupStyle() }
}

// MARK: - Environment

private struct ControlGroupStyleKey: EnvironmentKey {
    static var defaultValue: StyleChain<any ControlGroupStyle> { StyleChain(AutomaticControlGroupStyle()) }
}

extension EnvironmentValues {
    /// The control group style in force, and the ones outside it.
    var controlGroupStyleChain: StyleChain<any ControlGroupStyle> {
        get { self[ControlGroupStyleKey.self] }
        set { self[ControlGroupStyleKey.self] = newValue }
    }
}

extension View {
    /// Sets the style for control groups within this view.
    ///
    /// - Parameter style: The style to apply to control groups within this view.
    /// - Returns: A view whose control groups use `style`.
    nonisolated public func controlGroupStyle<S: ControlGroupStyle>(_ style: S) -> some View {
        transformEnvironment(\.controlGroupStyleChain) { $0 = $0.pushing(style) }
    }
}

/// A control group drawn through the style in force; see `_StyledGroupBox` for
/// the shape.
private struct _StyledControlGroup: View {
    let configuration: ControlGroupStyleConfiguration
    @Environment(\.controlGroupStyleChain) private var styles

    @ViewBuilder var body: some View {
        if styles.isRoot {
            AutomaticControlGroupStyle().makeBody(configuration: configuration)
        } else {
            styles.style.makeAnyBody(configuration: configuration)
                .environment(\.controlGroupStyleChain, styles.inside)
        }
    }
}

// MARK: - Environment without reflection

extension _StyledControlGroup: ResolvesOwnEnvironment {
    package func resolveOwnEnvironment(_ environment: EnvironmentValues) {
        _styles.resolveEnvironment(environment)
    }
}
