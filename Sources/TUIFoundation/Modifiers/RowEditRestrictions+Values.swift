//  🖥️ TUI — A Terminal UI framework for Swift
//  RowEditRestrictions+Values.swift
//
//  The values a list and its rows pass each other through
//  `RowEditRestrictions`: what a row refuses, the focusable controls it holds,
//  and which row's swipe actions are revealed.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

/// What a list row refuses: the edits `.deleteDisabled()` and
/// `.moveDisabled()` refuse, and the selection `.selectionDisabled()` does.
package struct RowRefusals: OptionSet, Hashable, Sendable {
    package let rawValue: UInt8
    package init(rawValue: UInt8) { self.rawValue = rawValue }

    /// `.deleteDisabled()`.
    package static let delete = Self(rawValue: 1 << 0)
    /// `.moveDisabled()`.
    package static let move = Self(rawValue: 1 << 1)
    /// `.selectionDisabled()`.
    package static let selection = Self(rawValue: 1 << 2)
}

/// What a list row holds that the focus ring can reach: one control, or more.
/// See ``RowEditRestrictions/rowControls``.
package enum RowControls {
    /// The row's only focusable control.
    case one(any Focusable)
    /// Two or more.
    case several

    // Owner ruling NR-BUTTONROW (b), 2026-11-30.
    /// The `Button` that is the row's only focusable control, whether or not
    /// it is enabled, and `nil` for any other row: one with no control, with
    /// another kind of control (a toggle, a field, a menu's trigger), or with
    /// more than one.
    package var button: ActionHandler? {
        guard case .one(let control) = self, let handler = control as? ActionHandler, handler.isButton
        else { return nil }
        return handler
    }
}

/// A list row's swipe actions revealed: which row, which edge, and how to
/// slide them away again.
package struct ListRowSwipeReveal {
    /// The list row whose actions are revealed.
    package let row: Int
    /// The edge revealed.
    package let edge: HorizontalEdge
    /// Slides the actions away and gives the list its keys back.
    package let hide: @MainActor () -> Void

    package init(row: Int, edge: HorizontalEdge, hide: @escaping @MainActor () -> Void) {
        self.row = row
        self.edge = edge
        self.hide = hide
    }
}
