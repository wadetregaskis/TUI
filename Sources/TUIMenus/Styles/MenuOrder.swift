//  🖥️ TUI — A Terminal UI framework for Swift
//  MenuOrder.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

// MARK: - Indicator and Order

/// Whether a menu may rearrange its items or must keep them as written.
public struct MenuOrder: Equatable, Hashable, Sendable {
    private let rawValue: Int

    /// Whatever order suits where the menu opens: here always top to bottom,
    /// as written — a terminal's menus open where they open and keep the order
    /// they were given.
    public static let automatic = Self(rawValue: 0)

    /// Keep the first items in the menu at the top: the order written.
    public static let fixed = Self(rawValue: 1)
}

extension EnvironmentValues {
    private struct MenuOrderKey: EnvironmentKey {
        static let defaultValue = MenuOrder.automatic
    }

    /// How the menus this view opens order their items.
    ///
    /// Both orders draw the items as written: ``MenuOrder/automatic`` resolves
    /// to ``MenuOrder/fixed`` here, as it does on iOS for menus in scrolling
    /// content and on macOS always.
    public var menuOrder: MenuOrder {
        get { self[MenuOrderKey.self] }
        set { self[MenuOrderKey.self] = newValue }
    }

    private struct MenuIndicatorVisibilityKey: EnvironmentKey {
        static let defaultValue = Visibility.automatic
    }

    /// Whether menus in this view show the caret beside their label.
    public var menuIndicatorVisibility: Visibility {
        get { self[MenuIndicatorVisibilityKey.self] }
        set { self[MenuIndicatorVisibilityKey.self] = newValue }
    }
}

extension View {
    /// Chooses how the menus this view opens order their items.
    ///
    /// - Parameter order: Whether the menus may rearrange their items.
    /// - Returns: A view that uses `order` for the menus it presents.
    nonisolated public func menuOrder(_ order: MenuOrder) -> some View {
        environment(\.menuOrder, order)
    }

    /// Shows or hides the caret each ``Menu`` inside this view draws beside
    /// its label.
    ///
    /// - Parameter visibility: `.hidden` takes the caret away; `.visible` and
    ///   `.automatic` show it.
    /// - Returns: A view whose menus show or hide their caret.
    nonisolated public func menuIndicator(_ visibility: Visibility) -> some View {
        environment(\.menuIndicatorVisibility, visibility)
    }
}
