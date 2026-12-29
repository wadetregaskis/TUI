//  🖥️ TUI — A Terminal UI framework for Swift
//  BuiltInKeysEnvironment.swift
//
//  The two of TUI's own keys a scene can move, the quit key and the help key,
//  for a view to read.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

// MARK: - Comparing

/// A ``QuitShortcut`` held so it can be compared with a later one, for the
/// environment and for what a frame compares with the last
/// (`EnvironmentSnapshot`): a value with no equality in the environment turns
/// off every memo below it.
///
/// Not a conformance of `QuitShortcut`'s own, which would be public API.
package struct ComparableQuitShortcut: Equatable, Sendable {
    package let shortcut: QuitShortcut

    package init(_ shortcut: QuitShortcut) {
        self.shortcut = shortcut
    }

    package static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.shortcut.key == rhs.shortcut.key && lhs.shortcut.ctrl == rhs.shortcut.ctrl
            && lhs.shortcut.shortcutSymbol == rhs.shortcut.shortcutSymbol && lhs.shortcut.label == rhs.shortcut.label
    }
}

// MARK: - Environment

extension EnvironmentValues {
    /// Environment key for the app's quit key.
    private struct QuitShortcutKey: EnvironmentKey {
        static let defaultValue = ComparableQuitShortcut(.ctrlQ)
    }

    /// The key that quits the app: Control-Q, unless the scene moves it with
    /// `Scene.quitShortcut(_:)`.
    ///
    /// To read. For example, to name the key in the app's own words:
    ///
    /// ```swift
    /// @Environment(\.quitShortcut) private var quitShortcut
    ///
    /// Text("Press \(quitShortcut.shortcutSymbol) to leave.")
    /// ```
    public package(set) var quitShortcut: QuitShortcut {
        get { self[QuitShortcutKey.self].shortcut }
        set { self[QuitShortcutKey.self] = ComparableQuitShortcut(newValue) }
    }

    /// Environment key for the app's help key.
    private struct HelpKeyKey: EnvironmentKey {
        static let defaultValue: Key? = .character("?")
    }

    /// The key that shows the focused view's tooltip: `?`, unless the scene
    /// moves it with `Scene.helpKey(_:)`, or `nil` where it takes it away.
    public package(set) var helpKey: Key? {
        get { self[HelpKeyKey.self] }
        set { self[HelpKeyKey.self] = newValue }
    }
}
