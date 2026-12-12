//  🖥️ TUI — A Terminal UI framework for Swift
//  KeyEvent+CommandModifier.swift
//
//  Which keys are chords that only something asking for them takes.
//
//  Created by Wade Tregaskis
//  License: MIT

// MARK: - Command modifiers

extension KeyEvent {
    // Owner's ruling MODKEY-1 (2026-12-09): a key reported with a command
    // modifier never does the plain key's action where nothing claims it.
    /// Whether a command modifier is held: Control or ⌘ on any key, or Option
    /// on a key that types no text — Return, Tab, Escape, Backspace, an arrow.
    ///
    /// A key held with one does only what something asks for by its chord: an
    /// `onKeyPress` handler, a keyboard shortcut, a control that binds it.
    /// Nothing takes it for the plain key, so ⌃↩ does not press the default
    /// button and ⌃Space does not toggle a switch. Shift is not one, and nor is
    /// Option on Space or a character, which still types: whatever text the
    /// keyboard layout gave it. Caps Lock and the keypad are states, not
    /// modifiers.
    ///
    /// A legacy terminal sends ⌃M, ⌃J, ⌃H, ⌃I and ⌃[ as the bytes of Return,
    /// newline, Backspace, Tab and Escape, so those still act as those keys
    /// (``legacyControlEquivalent``).
    package var holdsCommandModifier: Bool {
        if ctrl || command { return true }
        guard alt else { return false }
        switch key {
        case .character, .space, .paste: return false
        default: return true
        }
    }
}
