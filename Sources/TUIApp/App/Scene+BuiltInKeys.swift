//  🖥️ TUI — A Terminal UI framework for Swift
//  Scene+BuiltInKeys.swift
//
//  Moving the two keys TUI claims for every app: the quit key and the help
//  key.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// The owner's API-SERVICES (2026-12-28): in place of the status bar state's
// `quitShortcut` and the tooltip state's `helpKey`, which a view set.
extension Scene {
    /// Moves the key that quits the app, Control-Q by default.
    ///
    /// ```swift
    /// WindowGroup { ReaderView() }
    ///     .quitShortcut(.q)
    /// ```
    ///
    /// The status bar and the menu bar name the new key. A bare letter, such as
    /// ``QuitShortcut/q``, suits an app with nothing to type into: elsewhere a
    /// focused text field types the letter, and a focused list searches for it.
    /// `Control-\` and the menu bar's Quit still quit, whatever the key.
    ///
    /// For a key that changes as the app runs, keep it in the app's state, and
    /// hand a view a binding to it. A view reads the key in force from
    /// `\.quitShortcut`:
    ///
    /// ```swift
    /// @main
    /// struct ReaderApp: App {
    ///     @State private var quitKey = QuitShortcut.ctrlQ
    ///
    ///     var body: some Scene {
    ///         WindowGroup { ReaderView(quitKey: $quitKey) }
    ///             .quitShortcut(quitKey)
    ///     }
    /// }
    /// ```
    ///
    /// The scene of the window in front says which key quits. In an app of
    /// several scenes, write it on each, or on a `Group` of them.
    ///
    /// TUI-specific: a Mac app's windows close, and its Quit is always ⌘Q.
    ///
    /// - Parameter shortcut: The key, with the name and the label the status
    ///   bar draws.
    /// - Returns: A scene that quits on `shortcut`.
    public func quitShortcut(_ shortcut: QuitShortcut) -> some Scene {
        _EnvironmentScene(content: self) { $0.quitShortcut = shortcut }
    }

    /// Moves the key that shows the focused view's tooltip, `?` by default, or
    /// takes it away.
    ///
    /// ```swift
    /// WindowGroup { EditorView() }
    ///     .helpKey(.f1)
    /// ```
    ///
    /// A focused text field types a `?`, so an app that is mostly text may want
    /// a key that isn't typed. On ``Key/f1``, the key shows the tooltip in place
    /// of the list of the app's shortcuts. With `nil`, tooltips still show for
    /// the pointer, and no key is claimed.
    ///
    /// Read from the scene of the window in front, as ``quitShortcut(_:)`` is. A
    /// view reads the key in force from `\.helpKey`.
    ///
    /// TUI-specific: a Mac shows help for the pointer alone.
    ///
    /// - Parameter key: The key, or `nil` for none.
    /// - Returns: A scene whose tooltips show on `key`.
    public func helpKey(_ key: Key?) -> some Scene {
        _EnvironmentScene(content: self) { $0.helpKey = key }
    }
}
