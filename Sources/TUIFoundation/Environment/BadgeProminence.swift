//  🖥️ TUI — A Terminal UI framework for Swift
//  BadgeProminence.swift
//
//  How much attention a list row's badge draws to itself.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIStyling
import TUIView

/// How much a badge stands out.
///
/// A badge may say something you can safely ignore, such as how many items a
/// folder holds, or something that wants doing, such as how many errors need
/// fixing. Set a list's badge prominence to match, so its badges call for as
/// much attention as they deserve, and no more.
///
/// Badges default to ``standard`` prominence:
///
/// ```swift
/// List(folders) { folder in
///     Text(folder.name)
///         .badge(folder.numberOfItems)
/// }
/// .badgeProminence(.decreased)
/// ```
///
/// A `List` draws its badges in the palette's tertiary foreground, and a
/// ``decreased`` badge in its quaternary, the dimmest text it has. An
/// ``increased`` badge is a ``standard`` one with its text in bold. Measured on
/// macOS 15.8, a list's `.increased` badge is the same capsule as its
/// `.standard` one, in the default style and the sidebar style alike; here the
/// level says something, or nobody could tell which they had asked for.
public struct BadgeProminence: Hashable, Sendable {
    /// Where this prominence sits: below, at or above the standard.
    private let level: Int8

    /// The quietest badge.
    ///
    /// Use it for a count that is there to be glanced at and needs nothing
    /// from the reader, such as how many messages a mailbox holds.
    public static let decreased = Self(level: -1)

    /// The usual badge, and the default.
    ///
    /// Use it for a count the reader will probably want to act on, such as
    /// unread messages or new invitations.
    public static let standard = Self(level: 0)

    /// The loudest badge.
    ///
    /// Use it for a count that needs the reader to do something, such as
    /// updates waiting to be installed or problems with an account.
    public static let increased = Self(level: 1)

    /// The ink a list draws a badge of this prominence in.
    package func badgeInk(in palette: any Palette) -> Color {
        self == .decreased ? palette.foregroundQuaternary : palette.foregroundTertiary
    }
}

// Made `@usableFromInline` in module split step A3.
/// Environment key for ``View/badgeProminence(_:)``.
///
/// `@usableFromInline`, so internal rather than `private`, with its default: the
/// `@inlinable` accessor reads it.
@usableFromInline
struct BadgeProminenceKey: EnvironmentKey {
    @usableFromInline static let defaultValue: BadgeProminence = .standard
}

extension EnvironmentValues {
    /// How prominently the badges written in this environment are drawn.
    ///
    /// Read by a `List` for the badges on its rows: the value in the
    /// environment each badge is written in — the list's own, so
    /// `.badgeProminence(_:)` applies to a list from the list or from anything
    /// containing it, or one written around a row's `.badge(_:)`.
    @inlinable
    public var badgeProminence: BadgeProminence {
        get { self[BadgeProminenceKey.self] }
        set { self[BadgeProminenceKey.self] = newValue }
    }
}

extension View {
    // Decisions B72 (where the prominence reaches, measured on macOS 15.8) and
    // B-LISTS-1 (a `.badge(_:)` with another modifier after it is not the row's badge).
    /// Sets how prominently the badges in this view are drawn.
    ///
    /// ```swift
    /// List(folders) { folder in
    ///     Text(folder.name)
    ///         .badge(folder.numberOfItems)
    /// }
    /// .badgeProminence(.decreased)
    /// ```
    ///
    /// A badge is drawn in the prominence of the environment its `.badge(_:)`
    /// is written in, as any view sees its environment: on the list or on
    /// anything containing it, it reaches every row's badge; written on a row
    /// around its `.badge(_:)` — `.badge(5).badgeProminence(.decreased)` — it
    /// reaches that badge, and wins over the list's; written inside it —
    /// `.badgeProminence(.decreased).badge(5)` — it does not, as measured on
    /// macOS 15.8. Between the badge and the prominence only other
    /// environment writes are seen through: a `.badge(_:)` with any other
    /// modifier after it is not seen as the row's badge at all.
    ///
    /// - Parameter prominence: The prominence to apply to badges.
    nonisolated public func badgeProminence(_ prominence: BadgeProminence) -> some View {
        environment(\.badgeProminence, prominence)
    }
}
