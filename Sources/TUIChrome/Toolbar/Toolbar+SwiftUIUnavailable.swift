//  🖥️ TUI — A Terminal UI framework for Swift
//  Toolbar+SwiftUIUnavailable.swift
//
//  SwiftUI's iOS navigation-bar spellings that TUI's bars can't honour, each
//  with a compile error that says what to write instead. TUIFoundation's
//  View+SwiftUIUnavailable.swift says why these exist and how they are written.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// No documentation, and long lines. Nothing here reaches a reader except its message,
// and a message has to be one string literal.
// swiftlint:disable missing_docs line_length

extension ToolbarPlacement {
    // Not an alias of `.windowToolbar`. iOS's navigation bar is the one a pushed screen
    // sits under, with its Back button and title. TUI draws that bar inside the
    // NavigationStack, below the window's top bar, and `.toolbarVisibility` and
    // `.toolbarBackground` reach only the window's bars. The two are one bar only at the
    // stack's root, so an alias would hide or fill the wrong bar on every pushed screen
    // (lane IOS-ALIASES, 2026-12-07).
    @available(*, unavailable, message: "A pushed screen's bar belongs to its NavigationStack, which no bar modifier reaches. For the window's top bar, which shows the title, use .windowToolbar.")
    @_alwaysEmitIntoClient
    public static var navigationBar: ToolbarPlacement { .windowToolbar }
}

extension View {
    @available(*, unavailable, message: "A title is one line of text, so it has no display modes. Delete this.")
    @_alwaysEmitIntoClient
    nonisolated public func toolbarTitleDisplayMode(_ mode: ToolbarTitleDisplayMode) -> Self { self }

    @available(*, unavailable, message: "A bar is drawn in the app's palette, not a colour scheme of its own, so delete this. To colour a bar, use .toolbarBackground(_:for:).")
    @_alwaysEmitIntoClient
    nonisolated public func toolbarColorScheme(_ colorScheme: ColorScheme?, for bars: ToolbarPlacement...) -> Self { self }

    @available(*, unavailable, message: "Use .toolbar, with ToolbarItem(placement: .topBarLeading) and ToolbarItem(placement: .topBarTrailing). SwiftUI has deprecated navigationBarItems too.")
    @_alwaysEmitIntoClient
    nonisolated public func navigationBarItems<Leading: View, Trailing: View>(leading: Leading, trailing: Trailing) -> Self { self }

    @available(*, unavailable, message: "Use .toolbar, with ToolbarItem(placement: .topBarLeading). SwiftUI has deprecated navigationBarItems too.")
    @_alwaysEmitIntoClient
    nonisolated public func navigationBarItems<Leading: View>(leading: Leading) -> Self { self }

    @available(*, unavailable, message: "Use .toolbar, with ToolbarItem(placement: .topBarTrailing). SwiftUI has deprecated navigationBarItems too.")
    @_alwaysEmitIntoClient
    nonisolated public func navigationBarItems<Trailing: View>(trailing: Trailing) -> Self { self }
}

/// The display modes `toolbarTitleDisplayMode(_:)` offers, there only for that
/// modifier's compile error.
@available(*, unavailable, message: "A title is one line of text, so it has no display modes.")
public enum ToolbarTitleDisplayMode {
    case automatic, inline, inlineLarge, large
}

// swiftlint:enable missing_docs line_length
