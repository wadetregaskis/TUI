//  🖥️ TUI — A Terminal UI framework for Swift
//  Scene+TextSelection.swift
//
//  The scene's settings for TUI's own selection of what is on the screen.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// MARK: - Public Modifier

extension Scene {
    // Where a copy goes: `Documentation/Terminals/Terminal compatibility
    // survey.md`, "OSC 52 clipboard writes".
    /// Copies a selection made with the mouse as soon as the drag that made it
    /// ends, as tmux and iTerm2 do by default — a TUI setting with no
    /// SwiftUI counterpart.
    ///
    /// By default a selection is copied only when asked: by the app's ⌘C,
    /// which a terminal delivers as Ctrl-C (⌘C itself never reaches an app —
    /// the terminal takes it for its own selection, empty here), as on a Mac,
    /// where an accidental drag leaves the clipboard alone. With this, every
    /// selection the user drags or double-clicks goes to the clipboard at the
    /// release, and the status bar says what became of it. Terminals differ in
    /// where such a copy goes.
    ///
    /// ```swift
    /// WindowGroup { LogView() }
    ///     .textSelectionCopiesOnRelease()
    /// ```
    ///
    /// - Parameter copies: Whether a selection is copied at the release.
    /// - Returns: A scene that copies its selections at the release.
    public func textSelectionCopiesOnRelease(_ copies: Bool = true) -> some Scene {
        _EnvironmentScene(content: self) { $0.textSelectionCopiesOnRelease = copies }
    }
}

// MARK: - Environment

extension EnvironmentValues {
    private struct TextSelectionCopiesOnReleaseKey: EnvironmentKey {
        static let defaultValue = false
    }

    /// Whether a selection made with the mouse is copied at the release — the
    /// scene's ``Scene/textSelectionCopiesOnRelease(_:)``, read by the run
    /// loop from the scene's root environment.
    var textSelectionCopiesOnRelease: Bool {
        get { self[TextSelectionCopiesOnReleaseKey.self] }
        set { self[TextSelectionCopiesOnReleaseKey.self] = newValue }
    }
}

// MARK: - Adopting the scene's settings

extension ScreenSelection {
    /// Takes this frame's scene settings: whether a release copies, and the key
    /// that copies — the app's ⌘C, resolved through the scene's `commandKey`.
    /// Resolved again only when the binding changes.
    func adopt(commandKey: CommandKeyBinding, copiesOnRelease: Bool) {
        self.copiesOnRelease = copiesOnRelease
        guard commandKey != adoptedCommandKey else { return }
        adoptedCommandKey = commandKey
        copyTrigger = KeyboardShortcut("c", modifiers: .command).resolved(commandKey: commandKey)?.trigger
    }

    /// What a key does while something is selected: the copy key copies, and
    /// keeps the selection, as a Mac does; a bare Escape clears it. `nil` for
    /// any other key, which goes on through the chain.
    ///
    /// Only while the highlight is drawn. A selection whose cells have
    /// changed under it — a log scrolled on, a list that moved — is not on
    /// the screen, and the keys it would take ahead of every layer are the
    /// app's again: a Ctrl-C meant for the focused list copied the invisible
    /// text, and an Escape meant for an `onExitCommand` cleared it instead.
    ///
    /// Nor a key the app has a keyboard shortcut of its own on where the focus
    /// is (`appShortcutClaims`): its ⌘C, or a cancel button's Escape, goes on
    /// down the chain to that.
    ///
    /// But for a notification with the focus, which the user has gone to: the
    /// copy key is its, ahead of the app's own shortcut on it, and copies the
    /// selection, or with none the notification's whole text.
    func handleKey(_ event: KeyEvent, appShortcutClaims: (KeyEvent) -> Bool = { _ in false }) -> Bool? {
        // While its menu is open the keys are the menu's: Escape closes it,
        // Return chooses.
        guard menuAnchor == nil else { return nil }
        let isHighlighted = current?.isHighlighted == true
        if let copyTrigger, KeyboardShortcut.trigger(for: event) == copyTrigger {
            // S3 (owner, 2026-12-24): "a simple control-c while the
            // notification has focus".
            if copyFromFocusedToast() { return true }
            // Q1215-TABKEY (owner, 2026-12-15): app shortcuts win.
            return !isHighlighted || appShortcutClaims(event) ? nil : copySelection()
        }
        guard isHighlighted else { return nil }
        if event.key == .escape, !event.ctrl, !event.alt, !appShortcutClaims(event) {
            clear()
            return true
        }
        return nil
    }
}
