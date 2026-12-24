//  🖥️ TUI — A Terminal UI framework for Swift
//  SidewaysScrollFocusHandler.swift
//
//  A focused control that scrolls sideways on ⇧← and ⇧→, so the list of keys
//  can say so.
//
//  Created by Wade Tregaskis
//  License: MIT

/// A focused control that scrolls its contents sideways on ⇧← and ⇧→: a table
/// whose columns don't fit.
///
/// The list F1 shows asks, to name the keys only where they do something.
@MainActor
package protocol SidewaysScrollFocusHandler: AnyObject {
    /// Whether there is anything to scroll to now.
    var scrollsSideways: Bool { get }
}
