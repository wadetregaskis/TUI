//  🖥️ TUI — A Terminal UI framework for Swift
//  ListTestHelpers.swift
//
//  Shared test helpers for TUIListsTests.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation
@testable import TUILists

/// Dispatches a key event directly to an ``ItemListHandler``.
@MainActor
@discardableResult
func pressListKey<ID: Hashable>(
    _ handler: ItemListHandler<ID>, _ key: Key, ctrl: Bool = false
) -> Bool {
    handler.handleKeyEvent(KeyEvent(key: key, ctrl: ctrl))
}

/// Sends Ctrl+R to pick up the cursor row (or selection) for keyboard reordering.
@MainActor
@discardableResult
func pickUpListRow<ID: Hashable>(_ handler: ItemListHandler<ID>) -> Bool {
    pressListKey(handler, .character("r"), ctrl: true)
}
