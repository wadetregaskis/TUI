//  🖥️ TUI — A Terminal UI framework for Swift
//  UndoStepOwner.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore

/// Who a group of undo steps belongs to, so that they can be taken out of the
/// undo manager together: an editor panel that is cancelled, whose edits then
/// never happened (`_EditorPanelChrome`).
///
/// The manager files a step under its target, and takes out all of one
/// target's at once, undos and redos alike. A control's step is its own target
/// (`RestoringUndoStep`); inside a view that publishes one of these
/// (``EnvironmentValues/undoStepOwner``), this is the target of them all.
@MainActor
package final class UndoStepOwner {
    nonisolated package init() {}

    /// Takes every step filed under this owner out of `manager`.
    package func takeOut(of manager: UndoManager?) {
        manager?.removeAllActions(withTarget: self)
    }
}

extension EnvironmentValues {
    private struct UndoStepOwnerKey: EnvironmentKey {
        static var defaultValue: UndoStepOwner? { nil }
    }

    /// Who the steps the controls here register belong to; `nil`, each its
    /// own, outside a view that may take them all back.
    package var undoStepOwner: UndoStepOwner? {
        get { self[UndoStepOwnerKey.self] }
        set { self[UndoStepOwnerKey.self] = newValue }
    }
}
