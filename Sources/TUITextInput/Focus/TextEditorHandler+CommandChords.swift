//  🖥️ TUI — A Terminal UI framework for Swift
//  TextEditorHandler+CommandChords.swift
//
//  Which keys held with a command modifier the editor is offered.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

extension TextEditorHandler {
    // MODKEY-1 (owner, 2026-12-09).
    /// Whether the editor takes `event`, a key held with Control, or with
    /// Option on a key that types nothing: a letter's chord, which the
    /// editor's tables read and an unbound one of which it lets go; ⌃↩ and
    /// ⌥↩, which break the line, as `NSTextView`'s line break and
    /// field-editor newline do; and ⌥⇥, ⌥← and ⌥→, ⌥⌫ and ⌥⌦, a tab and the
    /// word's motions and deletions, Shift selecting with the motions. Never
    /// another, which the editor would take for the plain key: ⌃Space typed a
    /// space, and ⌃↓ moved the caret.
    func takesCommandChord(_ event: KeyEvent) -> Bool {
        switch event.key {
        case .character: !event.command
        case .enter: true
        case .tab, .left, .right, .backspace, .delete: event.alt && !event.ctrl
        default: false
        }
    }
}
