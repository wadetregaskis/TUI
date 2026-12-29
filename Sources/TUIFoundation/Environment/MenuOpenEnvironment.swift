//  🖥️ TUI — A Terminal UI framework for Swift
//  MenuOpenEnvironment.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

// MARK: - onMenuOpen

// Made `@usableFromInline` in module split step A3.
/// The action a subtree's menus run when they open — see
/// ``View/onMenuOpen(_:)``.
///
/// An object the modifier keeps in `@State` and refreshes with the app's closure
/// each time its body runs, compared by identity — the shape ``DismissAction``'s
/// box and the searchable's `SearchDismissal` take, for their reason: an
/// environment value that cannot be compared turns every memo off beneath it,
/// and a closure cannot be compared. As a struct around the closure it was, and
/// nothing under an `.onMenuOpen` — the menu it watches, the page it wraps — was
/// ever stored or served. Equal-by-fiat would have been worse: a buffer served
/// from a memo replays the handlers captured when it was stored, and a stored
/// closure would be the one the app had then. Through one object, a menu opened
/// from a served buffer runs the closure the app gave most recently.
///
/// `@usableFromInline`: the type of an `@inlinable` environment accessor.
@usableFromInline
package final class MenuOpenAction: Equatable {
    /// What opening a menu runs: the closure the modifier's body was given last.
    var action: () -> Void

    init(_ action: @escaping () -> Void = {}) {
        self.action = action
    }

    package func callAsFunction() { action() }

    @usableFromInline
    nonisolated package static func == (lhs: MenuOpenAction, rhs: MenuOpenAction) -> Bool { lhs === rhs }
}

extension EnvironmentValues {
    // Made `@usableFromInline` in module split step A3.
    /// `@usableFromInline`, so internal rather than `private`, with its default: the
    /// `@inlinable` accessor reads it.
    @usableFromInline
    struct MenuOpenKey: EnvironmentKey {
        @usableFromInline static var defaultValue: MenuOpenAction? { nil }
    }

    /// What to run when a pop-up menu in this subtree opens. `nil` — do
    /// nothing — everywhere it has not been set.
    @inlinable
    package var menuOpenAction: MenuOpenAction? {
        get { self[MenuOpenKey.self] }
        set { self[MenuOpenKey.self] = newValue }
    }
}

extension View {
    /// Runs `action` each time a pop-up menu in this subtree opens: a `Menu`'s
    /// items appearing, or a ``View/contextMenu(menuItems:)``
    /// popping up.
    ///
    /// The use it exists for is clearing whatever the LAST choice from that menu
    /// left on screen, so that choosing the same item again reads as a new
    /// choice rather than as nothing having happened:
    ///
    /// ```swift
    /// Menu("Actions") {
    ///     Button("Rename") { lastAction = "Rename" }
    ///     Button("Duplicate") { lastAction = "Duplicate" }
    /// }
    /// .onMenuOpen { lastAction = "—" }
    /// ```
    ///
    /// TUI-specific: SwiftUI has no equivalent (its menus are system-drawn,
    /// and their open moment is not the app's to observe).
    ///
    /// It fires on the OPEN, never on the close, and never from a render — so it
    /// is safe to change state from, and it runs exactly once per opening,
    /// however the menu was opened (click, Return, or <kbd>Shift</kbd>+<kbd>F10</kbd>).
    ///
    /// - Parameter action: Run as the menu opens.
    nonisolated public func onMenuOpen(_ action: @escaping () -> Void) -> some View {
        _MenuOpenModifier(content: self, action: action)
    }
}

/// ``View/onMenuOpen(_:)``: the app's closure, handed to the subtree through
/// one ``MenuOpenAction`` for the modifier's life.
private struct _MenuOpenModifier<Content: View> {
    let content: Content
    let action: () -> Void

    /// The object the subtree's menus call, refreshed below.
    @State private var opening = MenuOpenAction()

    @MainActor var body: some View {
        // A write to the object, not to the state: the box stays the one the
        // environment compared equal last frame, and what it runs is now this
        // body's closure.
        opening.action = action
        return content.environment(\.menuOpenAction, opening)
    }
}
extension _MenuOpenModifier: View {}

// MARK: - Each Member of a Group

// Probe: Tools/SwiftUIProbes/Modified groups (GROUP-WRAPPERS)/.
/// SwiftUI puts a modifier written on a group round each of its members, so the
/// container round the group still lays out, lists or lays out as form rows
/// each member, this modifier on each.
@MainActor extension _MenuOpenModifier: ContentRewrapping {
    var wrappedContent: Content { content }

    /// A copy of it round `view`, a member of the group it is written on.
    func rewrapping<V: View>(_ view: V) -> any View {
        _MenuOpenModifier<V>(content: view, action: action)
    }
}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension _MenuOpenModifier: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension _MenuOpenModifier: GridRowProviding where Content: GridRowProviding {}
