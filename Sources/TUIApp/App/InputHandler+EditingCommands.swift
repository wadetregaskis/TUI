//  🖥️ TUI — A Terminal UI framework for Swift
//  InputHandler+EditingCommands.swift
//
//  What the Edit menu's Cut, Copy and Paste do: their keys, offered only to
//  what such a command acts on.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

extension InputHandler {
    // macOS: the items are disabled where nothing in the responder chain takes
    // them, and never run the page's own ⌘X
    // (Tools/SwiftUIProbes/The menu bar (O13)/pageCut.out).
    /// Cut, Copy or Paste, whose key is `event`, as the Edit menu asks for it
    /// (`KeysAfterFrame.Owed.edit`): the selection on the screen, which Copy
    /// copies, then the focused view, by its own keys and its commands
    /// (`onCutCommand`, `copyable`). The bell where none of them takes it.
    ///
    /// Not the whole chain. A key the focused view leaves goes on to an
    /// `onKeyPress` around it, to the status bar and to the app's shortcuts,
    /// and an app may have a command of its own on ⌃X: Cut would have run it.
    @MainActor
    func runEditingCommand(_ event: KeyEvent) {
        let taken = StateRegistration.dispatching(from: focusManager.focusedIdentity) {
            if let taken = screenSelection?.handleKey(event) { return taken }
            return focusManager.dispatchKeyEvent(event, commands: focusedViewCommands)
        }
        if !taken { unhandledKeyBell?.ring() }
    }
}
