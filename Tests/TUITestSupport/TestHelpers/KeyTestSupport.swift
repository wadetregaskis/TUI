//  🖥️ TUI — A Terminal UI framework for Swift
//  KeyTestSupport.swift
//
//  Created by LAYERED.work
//  License: MIT

#if TUI_TEST_SUPPORT && canImport(Testing)

import TUICore

/// Builds a Control-chord `KeyEvent` for `character`.
func ctrl(_ character: Character, alt: Bool = false, shift: Bool = false) -> KeyEvent {
    KeyEvent(key: .character(character), ctrl: true, alt: alt, shift: shift)
}

#endif
