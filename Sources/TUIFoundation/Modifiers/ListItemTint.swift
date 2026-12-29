//  🖥️ TUI — A Terminal UI framework for Swift
//  ListItemTint.swift
//
//  The tint a sidebar list gives its rows' label icons.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIStyling
import TUIView

/// The colour a list draws its rows' icons in.
///
/// Use one of these with ``View/listItemTint(_:)-(ListItemTint?)``. The
/// containing list applies the tint as its style says: a ``SidebarListStyle``
/// list draws its rows' `Label` icons in it, as a macOS sidebar does, and the
/// other styles draw icons in the rows' own foreground, as macOS's do.
public struct ListItemTint: Equatable, Sendable {
    /// What the tint is.
    private enum Kind: Equatable, Sendable {
        case fixed(Color)
        case preferred(Color)
        case monochrome
    }

    private let kind: Kind

    /// Always this colour.
    ///
    /// - Parameter tint: The colour for the icons.
    public static func fixed(_ tint: Color) -> Self {
        Self(kind: .fixed(tint))
    }

    /// This colour, unless the system would rather use its own — on macOS,
    /// the accent colour the user picked.
    ///
    /// A terminal has no system accent of its own to override it with, so it
    /// draws as ``fixed(_:)`` does.
    ///
    /// - Parameter tint: The colour for the icons.
    public static func preferred(_ tint: Color) -> Self {
        Self(kind: .preferred(tint))
    }

    /// No colour at all: the icons take the palette's secondary foreground.
    public static let monochrome = Self(kind: .monochrome)

    /// The colour this tint draws in, against `palette`.
    func color(in palette: any Palette) -> Color {
        switch kind {
        case .fixed(let color), .preferred(let color): color
        case .monochrome: palette.foregroundSecondary
        }
    }
}

extension EnvironmentValues {
    // `@usableFromInline` since module split step A3.
    /// `@usableFromInline`, so internal rather than `private`, with its default: the
    /// `@inlinable` accessor reads it.
    @usableFromInline
    struct ListItemTintKey: EnvironmentKey {
        @usableFromInline static let defaultValue: ListItemTint? = nil
    }

    /// The list item tint in force (``View/listItemTint(_:)-(ListItemTint?)``),
    /// or `nil` for the accent.
    @inlinable
    package var listItemTint: ListItemTint? {
        get { self[ListItemTintKey.self] }
        set { self[ListItemTintKey.self] = newValue }
    }

    // `@usableFromInline` since module split step A3.
    /// Whether a view is in a row of a ``SidebarListStyle`` list, which draws its
    /// `Label` icons in the list item tint. Set by the list for its rows.
    ///
    /// `@usableFromInline`, so internal rather than `private`, with its default: the
    /// `@inlinable` accessor reads it.
    @usableFromInline
    struct SidebarListRowKey: EnvironmentKey {
        @usableFromInline static let defaultValue = false
    }

    /// Whether this is a row of a sidebar-style list (``SidebarListStyle``).
    @inlinable
    package var isSidebarListRow: Bool {
        get { self[SidebarListRowKey.self] }
        set { self[SidebarListRowKey.self] = newValue }
    }

    /// The colour a `Label`'s icon draws in here: the list item tint — the
    /// accent when none is set — in a sidebar list's row, and `nil`, its own
    /// foreground, anywhere else.
    var labelIconTint: Color? {
        guard isSidebarListRow else { return nil }
        return listItemTint?.color(in: palette) ?? palette.accent
    }
}
