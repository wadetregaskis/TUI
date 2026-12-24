//  🖥️ TUI — A Terminal UI framework for Swift
//  StatusBarState+ListedKeys.swift
//
//  What the common keys do now, for the list F1 shows, whether or not a
//  status bar is drawn to say it.
//
//  Created by Wade Tregaskis
//  License: MIT

extension StatusBarState {
    /// Tab and F7, or `backwards` ⇧⇥ and ⇧F7, those of them that move the
    /// focus now: not one an app's shortcut has where the focus is, nor one a
    /// labelled or keyed `onKeyPress` on the way to the focused view hears
    /// first, nor Tab while the focused control keeps it
    /// (``TabClaimingFocusHandler``).
    package func focusMovingKeys(backwards: Bool) -> [KeyEvent] {
        let keys = [KeyEvent(key: .tab, shift: backwards), KeyEvent(key: .f7, shift: backwards)]
        guard let focusManager else { return keys }
        let takesTab = (focusManager.currentFocused as? any TabClaimingFocusHandler)?.takesTab == true
        return keys.filter { key in
            if takesTab, key.key == .tab { return false }
            if appShortcutTakes(key, focusManager) { return false }
            guard let keyEventDispatcher, let focused = focusManager.focusedIdentity else { return true }
            return !keyEventDispatcher.declaresFocusPathBinding(forAnyOf: [key], focusedIdentity: focused)
        }
    }

    /// What Escape does now, as the status bar's item says it, or `nil` where
    /// nothing has said: what claimed it, or the fallback name where no
    /// shortcut of the app's has the key.
    package var escapeLabelInForce: String? {
        escapeLabelOverride
            ?? escapeFallbackLabel.flatMap { label in
                focusManager.map { appShortcutTakes(Self.escape, $0) } == true ? nil : label
            }
    }
}
