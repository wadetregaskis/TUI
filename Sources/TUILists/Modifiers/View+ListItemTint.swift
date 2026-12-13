//  🖥️ TUI — A Terminal UI framework for Swift
//  View+ListItemTint.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIStyling
import TUIView

extension View {
    /// Sets the tint a list draws its rows' icons in.
    ///
    /// A ``SidebarListStyle`` list draws its rows' `Label` icons in the tint
    /// (the accent when none is set), as macOS sidebars do; the other styles
    /// leave icons in their row's foreground, as macOS's do.
    ///
    /// - Parameter tint: The tint, or `nil` to keep the one set further up.
    nonisolated public func listItemTint(_ tint: ListItemTint?) -> some View {
        transformEnvironment(\.listItemTint) { current in
            if let tint { current = tint }
        }
    }

    /// Tints a list's row icons with one colour: the same as
    /// ``listItemTint(_:)-(ListItemTint?)`` with ``ListItemTint/fixed(_:)``.
    ///
    /// - Parameter tint: The colour, or `nil` to keep the tint set further up.
    nonisolated public func listItemTint(_ tint: Color?) -> some View {
        listItemTint(tint.map { ListItemTint.fixed($0) })
    }
}
