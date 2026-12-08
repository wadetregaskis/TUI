//  🖥️ TUI — A Terminal UI framework for Swift
//  PickerStyle+Variants.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUIFoundation

/// A picker style that collapses to a single line and opens a drop-down
/// list of options when activated.
///
/// `Equatable` on the same terms as ``DefaultPickerStyle``, and this is the
/// half that earns the cross-type comparison: replacing it with an inline style
/// turns one line into a row per option, so the swap must read as a change.
public struct MenuPickerStyle: PickerStyle, Equatable, Sendable {
    /// Creates a menu picker style.
    public init() {}
}

/// A picker style that presents the options inline as a selectable list.
///
/// > Note: In TUI this renders identically to ``RadioGroupPickerStyle``.
///
/// `Equatable` on the same terms as ``DefaultPickerStyle``. Note that the
/// identical rendering does not make it compare equal to
/// ``RadioGroupPickerStyle`` — see ``PickerStyle``.
public struct InlinePickerStyle: PickerStyle, Equatable, Sendable {
    /// Creates an inline picker style.
    public init() {}
}

/// A picker style that presents the options as a radio-button group.
///
/// `Equatable` on the same terms as ``DefaultPickerStyle``.
public struct RadioGroupPickerStyle: PickerStyle, Equatable, Sendable {
    /// Creates a radio-group picker style.
    public init() {}
}

/// A picker style that shows the label and the current value on one row, and
/// opens the options on a screen of their own, as iOS's settings do.
///
/// Inside a ``NavigationStack`` the row is a navigation link: Return, Space or
/// a click pushes a screen listing the options, the selected one checked.
/// Choosing an option selects it and comes back; Escape comes back with the
/// selection as it was. Outside a stack the row has nowhere to go, so it is
/// drawn disabled, as a `NavigationLink` is there.
///
/// `Equatable` on the same terms as ``DefaultPickerStyle``.
public struct NavigationLinkPickerStyle: PickerStyle, Equatable, Sendable {
    /// Creates a navigation-link picker style.
    public init() {}
}

// MARK: - PickerStyle Static Accessors

extension PickerStyle where Self == DefaultPickerStyle {
    /// The default picker style — a drop-down menu in TUI.
    public static var automatic: DefaultPickerStyle { DefaultPickerStyle() }
}

extension PickerStyle where Self == MenuPickerStyle {
    /// A picker style that opens a drop-down list of options.
    public static var menu: MenuPickerStyle { MenuPickerStyle() }
}

extension PickerStyle where Self == InlinePickerStyle {
    /// A picker style that presents the options inline as a list.
    public static var inline: InlinePickerStyle { InlinePickerStyle() }
}

extension PickerStyle where Self == RadioGroupPickerStyle {
    /// A picker style that presents the options as a radio-button group.
    public static var radioGroup: RadioGroupPickerStyle { RadioGroupPickerStyle() }
}

extension PickerStyle where Self == NavigationLinkPickerStyle {
    /// A picker style that pushes its options onto the enclosing navigation
    /// stack.
    public static var navigationLink: NavigationLinkPickerStyle { NavigationLinkPickerStyle() }
}

// MARK: - PickerStyle Resolution

extension PickerStyle {
    /// Whether this style should render as a collapsing drop-down menu.
    ///
    /// ``DefaultPickerStyle`` and ``MenuPickerStyle`` resolve to the menu
    /// presentation; ``InlinePickerStyle`` and ``RadioGroupPickerStyle``
    /// resolve to the inline radio list.
    var resolvesToMenu: Bool {
        self is MenuPickerStyle || self is DefaultPickerStyle
    }
}

// MARK: - Picker Style Modifier

extension View {
    /// Sets the style for pickers within this view.
    ///
    /// ```swift
    /// Picker("Theme", selection: $theme) {
    ///     Text("Light").tag(Theme.light)
    ///     Text("Dark").tag(Theme.dark)
    /// }
    /// .pickerStyle(.radioGroup)
    /// ```
    ///
    /// - Parameter style: The picker style to apply.
    /// - Returns: A view whose pickers use the specified style.
    nonisolated public func pickerStyle<S: PickerStyle>(_ style: S) -> some View {
        environment(\.pickerStyle, style)
    }
}

// MARK: - Radio group layout

private struct HorizontalRadioGroupLayoutKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Whether radio-group pickers below lay their options out in a row —
    /// what ``View/horizontalRadioGroupLayout()`` sets.
    var horizontalRadioGroupLayout: Bool {
        get { self[HorizontalRadioGroupLayoutKey.self] }
        set { self[HorizontalRadioGroupLayoutKey.self] = newValue }
    }
}

extension View {
    /// Sets the style for radio group style pickers within this view to be
    /// horizontally positioned with the radio buttons inside the layout.
    ///
    /// ```swift
    /// Picker("Size", selection: $size) {
    ///     Text("S").tag(Size.small)
    ///     Text("M").tag(Size.medium)
    ///     Text("L").tag(Size.large)
    /// }
    /// .pickerStyle(.radioGroup)
    /// .horizontalRadioGroupLayout()
    /// // Size  (•) S  ( ) M  ( ) L
    /// ```
    ///
    /// Left and Right then walk the options, as in any horizontal radio group.
    ///
    /// - Returns: A view whose radio-group pickers lay out in a row.
    nonisolated public func horizontalRadioGroupLayout() -> some View {
        environment(\.horizontalRadioGroupLayout, true)
    }
}
