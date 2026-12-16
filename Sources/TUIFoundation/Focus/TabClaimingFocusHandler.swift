//  🖥️ TUI — A Terminal UI framework for Swift
//  TabClaimingFocusHandler.swift
//
//  A focused control that keeps Tab for itself, so the status bar can name
//  F7, which moves the focus wherever Tab does not.
//
//  Created by Wade Tregaskis
//  License: MIT

// Owner's ruling Q1215-A, 2026-12-15.
/// A focused control that takes Tab, and Shift-Tab, for something other than
/// moving the focus: an editor that indents, say.
///
/// F7 and Shift-F7 move the focus as Tab and Shift-Tab do, everywhere. While
/// a control like this holds the focus the status bar names F7, as the way
/// out (``StatusBarState/tabIsClaimed``).
package protocol TabClaimingFocusHandler: AnyObject {
    /// Whether it takes Tab now.
    var takesTab: Bool { get }
}
