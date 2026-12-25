//  🖥️ TUI — A Terminal UI framework for Swift
//  MenuPresentedModifier.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIView

extension View {
    /// Controls whether a pop-up ``Menu`` or menu-style `Picker` in this view
    /// is open — a TUI modifier with no SwiftUI counterpart.
    ///
    /// Setting `isPresented` to `true` opens the menu or picker drop-down so
    /// keyboard navigation, type-select, and selection work immediately (even
    /// when the control is unfocused or inside `.focusable(false)`). Choosing
    /// an item, pressing Escape, or clicking outside resets `isPresented` to
    /// `false`.
    ///
    /// ```swift
    /// @State private var isOpen = false
    ///
    /// Menu("Actions") {
    ///     Button("Rename") { rename() }
    /// }
    /// .menuPresented($isOpen)
    /// ```
    ///
    /// - Parameter isPresented: A binding to whether the pop-up menu is open.
    /// - Returns: A view whose pop-up menu or picker syncs its open state with
    ///   `isPresented`.
    nonisolated public func menuPresented(_ isPresented: Binding<Bool>) -> some View {
        environment(\.menuPresented, isPresented)
    }
}

private struct MenuPresentedKey: EnvironmentKey {
    static let defaultValue: Binding<Bool>? = nil
}

extension EnvironmentValues {
    /// The programmatic presentation binding set by ``View/menuPresented(_:)``.
    package var menuPresented: Binding<Bool>? {
        get { self[MenuPresentedKey.self] }
        set { self[MenuPresentedKey.self] = newValue }
    }
}
