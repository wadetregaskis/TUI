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

/// Related controls drawn together as one, in a form that suits where the
/// group sits.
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

    /// Makes a control group of `content`, with no label.
    ///
    /// - Parameter content: The group's controls.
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
    /// Makes a control group of `content`, named by `label`.
    ///
    /// - Parameters:
    ///   - content: The group's controls.
    ///   - label: What the group is for; the menu styles open their menu
    ///     from it.
    public init<C: View, L: View>(
        @ViewBuilder content: () -> C, @ViewBuilder label: () -> L
    ) where Content == LabeledControlGroupContent<C, L> {
        self.content = LabeledControlGroupContent(content: content(), label: label())
    }

    /// Makes a control group of `content`, named by a localised title.
    ///
    /// - Parameters:
    ///   - titleKey: The key for the group's title.
    ///   - content: The group's controls.
    public init<C: View>(
        _ titleKey: LocalizedStringKey, @ViewBuilder content: () -> C
    ) where Content == LabeledControlGroupContent<C, Text> {
        self.init(content: content, label: { Text(titleKey) })
    }

    /// Makes a control group of `content`, named by a title shown as written.
    ///
    /// - Parameters:
    ///   - title: The group's title.
    ///   - content: The group's controls.
    @_disfavoredOverload
    public init<C: View, S: StringProtocol>(
        _ title: S, @ViewBuilder content: () -> C
    ) where Content == LabeledControlGroupContent<C, Text> {
        self.init(content: content, label: { Text(title) })
    }

    /// Makes a control group of `content`, named by a localised title and an
    /// SF Symbol.
    ///
    /// - Parameters:
    ///   - titleKey: The key for the group's title.
    ///   - systemImage: The SF Symbol name for the label's icon.
    ///   - content: The group's controls.
    public init<C: View>(
        _ titleKey: LocalizedStringKey, systemImage: String, @ViewBuilder content: () -> C
    ) where Content == LabeledControlGroupContent<C, Label<Text, _SymbolIcon>> {
        self.init(content: content, label: { Label(titleKey, systemImage: systemImage) })
    }

    /// Makes a control group of `content`, named by a title shown as written
    /// and an SF Symbol.
    ///
    /// - Parameters:
    ///   - title: The group's title.
    ///   - systemImage: The SF Symbol name for the label's icon.
    ///   - content: The group's controls.
    @_disfavoredOverload
    public init<C: View, S: StringProtocol>(
        _ title: S, systemImage: String, @ViewBuilder content: () -> C
    ) where Content == LabeledControlGroupContent<C, Label<Text, _SymbolIcon>> {
        self.init(content: content, label: { Label(title, systemImage: systemImage) })
    }
}

extension ControlGroup where Content == ControlGroupStyleConfiguration.Content {
    /// Draws a control group as the style outside a custom one would.
    ///
    /// Use it inside a ``ControlGroupStyle``'s
    /// ``ControlGroupStyle/makeBody(configuration:)`` to draw the group as the
    /// style outside the custom one would, and add to it. Its label goes with
    /// it.
    ///
    /// - Parameter configuration: The group's label and controls, as the
    ///   style was handed them.
    nonisolated public init(_ configuration: ControlGroupStyleConfiguration) {
        self.content = _StyledContent(
            LabeledControlGroupContent(content: configuration.content, label: configuration.label))
    }
}

// MARK: - Style

/// What a control group hands its style to draw.
public struct ControlGroupStyleConfiguration {
    /// The group's label, type-erased.
    public typealias Label = AnyView

    /// The group's controls, type-erased, whose views lay out as
    /// separate children of a stack the style puts it in.
    public typealias Content = _StyledContent

    /// What the group is for: empty for a group built without a label.
    public let label: Label

    /// The group's controls.
    public let content: Content
}

/// A look for control groups: how each ``ControlGroup`` inside a view is drawn.
@preconcurrency @MainActor
public protocol ControlGroupStyle {
    /// The view this style makes a control group into.
    associatedtype Body: View

    /// Makes the view that draws a control group in this style.
    ///
    /// - Parameter configuration: The group's label and controls.
    @MainActor @ViewBuilder
    func makeBody(configuration: Configuration) -> Body

    /// What a control group hands its style to draw.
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
    /// Renders the controls as a segmented face, or as a submenu when inside a menu.
    @MainActor public func makeBody(configuration: Configuration) -> some View {
        _SegmentedControlGroup(configuration: configuration, kind: .automatic)
    }
}

/// The controls behind a menu that the group's label opens.
nonisolated public struct MenuControlGroupStyle: ControlGroupStyle, Equatable, Sendable {
    /// Makes the menu style, which has no options.
    public init() {}

    /// Renders a ``Menu`` labelled with `configuration.label` containing `configuration.content`.
    @MainActor public func makeBody(configuration: Configuration) -> some View {
        Menu {
            configuration.content
        } label: {
            configuration.label
        }
    }
}

/// The controls behind a menu, as under `.menu`: a terminal's menu is already
/// as compact as it gets.
nonisolated public struct CompactMenuControlGroupStyle: ControlGroupStyle, Equatable, Sendable {
    /// Makes the compact menu style, which has no options.
    public init() {}

    /// Renders the same ``Menu`` body as ``MenuControlGroupStyle``.
    @MainActor public func makeBody(configuration: Configuration) -> some View {
        MenuControlGroupStyle().makeBody(configuration: configuration)
    }
}

/// A style for back/forward and similar pairs: the controls as one segmented
/// face. In a menu, a submenu that the group's label opens.
nonisolated public struct NavigationControlGroupStyle: ControlGroupStyle, Equatable, Sendable {
    /// Makes the navigation style, which has no options.
    public init() {}

    /// Renders the controls as a navigation-style segmented face, or as a submenu inside a menu.
    @MainActor public func makeBody(configuration: Configuration) -> some View {
        _SegmentedControlGroup(configuration: configuration, kind: .navigation)
    }
}

/// The controls as a palette: in a menu, one row of them side by side, showing
/// their icons where they have them; elsewhere, a segmented control, as SwiftUI
/// draws it there too.
nonisolated public struct PaletteControlGroupStyle: ControlGroupStyle, Equatable, Sendable {
    /// Makes the palette style, which has no options.
    public init() {}

    /// Renders a side-by-side palette row inside a menu, or a segmented face elsewhere.
    @MainActor public func makeBody(configuration: Configuration) -> some View {
        _SegmentedControlGroup(configuration: configuration, kind: .palette)
    }
}

extension ControlGroupStyle where Self == AutomaticControlGroupStyle {
    /// The style a control group gets when none is set.
    public static var automatic: AutomaticControlGroupStyle { AutomaticControlGroupStyle() }
}

extension ControlGroupStyle where Self == MenuControlGroupStyle {
    /// The controls behind a menu that the group's label opens.
    public static var menu: MenuControlGroupStyle { MenuControlGroupStyle() }
}

extension ControlGroupStyle where Self == CompactMenuControlGroupStyle {
    /// The controls behind a menu, as under `.menu`.
    public static var compactMenu: CompactMenuControlGroupStyle { CompactMenuControlGroupStyle() }
}

extension ControlGroupStyle where Self == NavigationControlGroupStyle {
    /// For back/forward and similar pairs: the controls as one segmented face.
    public static var navigation: NavigationControlGroupStyle { NavigationControlGroupStyle() }
}

extension ControlGroupStyle where Self == PaletteControlGroupStyle {
    /// The controls as a palette: one row of them in a menu, a segmented
    /// control elsewhere.
    public static var palette: PaletteControlGroupStyle { PaletteControlGroupStyle() }
}

// MARK: - Environment

extension EnvironmentValues {
    private struct ControlGroupStyleKey: EnvironmentKey {
        static var defaultValue: StyleChain<any ControlGroupStyle> { StyleChain(AutomaticControlGroupStyle()) }
    }

    /// The control group style in force, and the ones outside it.
    var controlGroupStyleChain: StyleChain<any ControlGroupStyle> {
        get { self[ControlGroupStyleKey.self] }
        set { self[ControlGroupStyleKey.self] = newValue }
    }
}

extension View {
    /// Chooses how every ``ControlGroup`` inside this view is drawn.
    ///
    /// - Parameter style: The look to draw the groups with, such as `.menu`.
    /// - Returns: This view, its control groups drawn in `style`.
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
