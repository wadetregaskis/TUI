//  🖥️ TUI — A Terminal UI framework for Swift
//  ListedShortcut.swift
//
//  A row of the list of shortcuts F1 shows: a command, and every key for it.
//
//  Created by Wade Tregaskis
//  License: MIT

// Owner, 2026-12-24 (S1): one row for what several keys do, "Tab | F7  Next Control".
/// One command in force: the keys for it as they are drawn, what it is called,
/// and the menu it is on, or `nil` for the page's.
package struct ListedShortcut: Equatable, Sendable {
    /// What says two rows are one command's. Two actions can't be compared, so
    /// this is only what is known to be one: a single registration, which may
    /// be on two keys, or a thing TUI itself binds two keys to.
    package enum Command: Hashable, Sendable {
        /// The control or the menu item that registered, by the serial of its
        /// registration.
        case registration(Int)
        /// Moving the focus on, or back.
        case moveFocus(backwards: Bool)
    }

    /// What is drawn between two keys for one command, dimmer than they are.
    /// Its blanks tell it from a key that is itself a `|`.
    package static let keySeparator = " | "

    /// The keys, the main one first. One of these may name several keys side by
    /// side, those a labelled `onKeyPress` hears (`← →`).
    package var keys: [String]
    package let title: String
    package let menu: String?
    /// The command, where another row could be the same one's; `nil` for a row
    /// nothing joins.
    package let command: Command?

    /// The keys as one string, as the list draws them.
    package var key: String { keys.joined(separator: Self.keySeparator) }

    package init(keys: [String], title: String, menu: String? = nil, command: Command? = nil) {
        self.keys = keys
        self.title = title
        self.menu = menu
        self.command = command
    }
}
