//  🖥️ TUI — A Terminal UI framework for Swift
//  View+SelectionDisabled.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUIFoundation

// MARK: - Selection Disabled Modifier

extension View {
    // `@inlinable`, with the modifier's initializer (module split, step C3):
    // a sidebar tab view in TUITabs calls this for every row it lists,
    // and across the module boundary that call is generic over the row's
    // type, so it reached this module unspecialised. The result type is
    // public, so an app sees no more of it than it did.
    /// Disables selection for this view: a row of a `List`, or an option of a
    /// `Picker`.
    ///
    /// Applied to a list row, this row cannot become the `List`'s selection —
    /// Enter/Space and a click on it do nothing — and it renders with a
    /// dimmed foreground to show it, and Select All and a Shift range leave it
    /// out. Up/Down, Page Up/Page Down and Home/End route around it, on
    /// screen or off: like ``View/deleteDisabled(_:)`` /
    /// ``View/moveDisabled(_:)``, the refusal is reported to the enclosing
    /// `List` as the row draws, and the list remembers it while the row is
    /// out of sight. A row the list has never drawn is drawn as a measure,
    /// unseen, by a key that would select it or land the cursor on it.
    ///
    /// # Example
    ///
    /// ```swift
    /// List(selection: $selection) {
    ///     ForEach(items) { item in
    ///         Text(item.name)
    ///             .selectionDisabled(item.isLocked)
    ///     }
    /// }
    /// ```
    ///
    /// Applied to a picker's option, in any style, the option is drawn disabled
    /// and cannot be chosen: a click on it does nothing, and the arrows and
    /// typing pass over it. If it is selected already, it stays selected.
    ///
    /// ```swift
    /// Picker("Plan", selection: $plan) {
    ///     Text("Free").tag(Plan.free)
    ///     Text("Team").tag(Plan.team).selectionDisabled(!canUpgrade)
    /// }
    /// ```
    ///
    /// Of several on one view, the one nearest it wins.
    ///
    /// - Parameter isDisabled: Whether selection should be disabled. Default is `true`.
    /// - Returns: A view with selection disabled state applied.
    @inlinable
    nonisolated public func selectionDisabled(_ isDisabled: Bool = true) -> some View {
        SelectionDisabledModifier(content: self, isDisabled: isDisabled)
    }
}
