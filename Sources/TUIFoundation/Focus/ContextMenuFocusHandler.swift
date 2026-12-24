//  🖥️ TUI — A Terminal UI framework for Swift
//  ContextMenuFocusHandler.swift
//
//  A focused control that opens a contextual menu itself, so the list of keys
//  can say so.
//
//  Created by Wade Tregaskis
//  License: MIT

/// A focused control that answers ⇧F10 (``KeyEvent/opensContextMenu``) itself:
/// a list or a table, with its row's menu, or a tab strip, with its tab's.
///
/// The list F1 shows asks, to name the key only where it opens something. A
/// `.contextMenu` on a view says so to the shortcut registry instead
/// (``KeyboardShortcutRegistry/noteContextMenu(_:)``).
@MainActor
package protocol ContextMenuFocusHandler: AnyObject {
    /// Whether ⇧F10 opens a menu now. Opens nothing.
    var hasContextMenu: Bool { get }
}
