//  🖥️ TUI — A Terminal UI framework for Swift
//  DragEnvironment.swift
//
//  What a drag beginning in a subtree does, as the environment carries it:
//  read by every view that starts one, `.draggable` and the rows of a list,
//  a table and a tab strip alike, and set by the drag modifiers.
//
//  Created by Wade Tregaskis
//  License: MIT

/// How the floating preview of a drag anchors to the cursor.
public enum DragPreviewAnchor: Sendable, Equatable {
    /// The cell that was pressed stays under the cursor — the preview sits
    /// exactly where it would conceptually land, like macOS. The default.
    case grabPoint

    /// The preview's top-left corner rides at a fixed offset from the
    /// cursor. `.offset(x: 1, y: 1)` trails below-right, keeping the
    /// pointed-at cell itself uncovered — clearer, but the image no longer
    /// shows the true drop position.
    case offset(x: Int, y: Int)
}

extension EnvironmentValues {
    private struct DragPreviewAnchorKey: EnvironmentKey {
        static let defaultValue: DragPreviewAnchor = .grabPoint
    }

    /// How drag previews started in this scope anchor to the cursor.
    package var dragPreviewAnchor: DragPreviewAnchor {
        get { self[DragPreviewAnchorKey.self] }
        set { self[DragPreviewAnchorKey.self] = newValue }
    }
}

extension EnvironmentValues {
    private struct DragPreviewRowLimitKey: EnvironmentKey {
        static let defaultValue: Int? = 1
    }

    /// How many carried rows the preview of a selection's drag shows before it
    /// sums up the rest in a "+N more" line; `nil` for every row. Already
    /// clamped to at least 1 (``View/dragPreviewRowLimit(_:)``).
    package var dragPreviewRowLimit: Int? {
        get { self[DragPreviewRowLimitKey.self] }
        set { self[DragPreviewRowLimitKey.self] = newValue }
    }
}

extension EnvironmentValues {
    private struct AllowedDragOperationsKey: EnvironmentKey {
        static let defaultValue: DropOperation.Set = [.copy]
    }

    /// The operations a drag beginning here allows within the app: a copy,
    /// unless ``View/dragConfiguration(_:)`` said otherwise.
    package var allowedDragOperations: DropOperation.Set {
        get { self[AllowedDragOperationsKey.self] }
        set { self[AllowedDragOperationsKey.self] = newValue }
    }
}
