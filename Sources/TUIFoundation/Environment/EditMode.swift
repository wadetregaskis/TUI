//  🖥️ TUI — A Terminal UI framework for Swift
//  EditMode.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUICore
import TUIView

/// The editing state of a view hierarchy. Mirrors SwiftUI's `EditMode`.
///
/// Views that support editing — an editable `List`, an `EditButton` — read the
/// current mode from the `\.editMode` environment binding and react to it.
///
/// Every window keeps a mode of its own and puts its binding in `\.editMode`,
/// as the system's containers do on iOS, so an `EditButton` works and
/// `@Environment(\.editMode)` reads a live binding with no code of the app's.
/// A binding the app writes with `.environment(\.editMode, $mode)` takes its
/// place for the views beneath.
///
/// > Important: TUI's own views do **nothing** with the mode. It is here so
/// > that code ported from SwiftUI compiles and behaves the same.
/// >
/// > TUI's `List` and `Table` follow the macOS style: they are not modal.
/// > Rows drag to reorder, <kbd>Delete</kbd> removes one and the keyboard move
/// > works whenever `onMove`/`onDelete` are present — there is no mode to enter
/// > first, and nothing in the framework reads this value. (SwiftUI agrees
/// > about the platform: it marks `EditMode` and `EditButton` unavailable on
/// > macOS.) It is the app's to read, for editing UI of its own.
public enum EditMode: Sendable, Equatable {
    /// The view is not editable.
    case inactive

    /// The view is temporarily editable (e.g. during a swipe).
    case transient

    /// The view is editable.
    case active

    /// Whether edits are currently allowed.
    public var isEditing: Bool {
        self == .transient || self == .active
    }
}

/// EnvironmentKey for the edit-mode binding an app writes.
///
/// A nil-default *optional binding* (not a shared mutable default): what the
/// app wrote with `.environment(\.editMode, $mode)`, or nothing. A view reads
/// the window's own where the app wrote none (``WindowEditMode``).
private struct EditModeKey: EnvironmentKey {
    // Computed: `Binding` is not `Sendable`, so a stored default is refused.
    static var defaultValue: Binding<EditMode>? { nil }
}

/// The edit mode a window keeps for its views, as the system's containers
/// keep one on iOS: the state it is kept in, which `\.editMode` reads as a
/// binding wherever the app wrote none of its own.
///
/// Its own environment value, and not a `Binding` written to `\.editMode` at
/// the window's root: a binding is two closures, which cannot be compared, so
/// every environment beneath one is uncomparable and nothing drawn under it
/// can be kept. This says what a render beneath depends on: which window's
/// mode it is, and the mode.
package struct WindowEditMode: _EnvironmentRenderComparing {
    private let box: StateBox<EditMode>

    /// - Parameter box: Where the window keeps its mode.
    package init(box: StateBox<EditMode>) {
        self.box = box
    }

    /// A binding to the window's mode. A write asks for a frame, as any
    /// state's does.
    var binding: Binding<EditMode> {
        Binding(get: { box.value }, set: { box.value = $0 })
    }

    package var renderProjection: (any Equatable)? {
        Projection(box: box, mode: box.value)
    }

    private struct Projection: Equatable {
        let box: StateBox<EditMode>
        let mode: EditMode

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.box === rhs.box && lhs.mode == rhs.mode
        }
    }
}

private struct WindowEditModeKey: EnvironmentKey {
    static var defaultValue: WindowEditMode? { nil }
}

extension EnvironmentValues {
    /// A binding to the edit mode of the view hierarchy: the window's own,
    /// unless the app wrote another above this view. `nil` only where there
    /// is no window.
    public var editMode: Binding<EditMode>? {
        // An app's `nil` is read as no binding of the app's, so the window's
        // shows through it: the two cannot be told apart here, and SwiftUI's
        // programs write a binding or nothing.
        get { self[EditModeKey.self] ?? windowEditMode?.binding }
        set { self[EditModeKey.self] = newValue }
    }

    /// The mode the window these views are drawn in keeps for them, or `nil`
    /// outside any window. Written by the window (`ScenePresenter`, in
    /// TUIApp), which is why the key is here and not beside `EditButton`.
    package var windowEditMode: WindowEditMode? {
        get { self[WindowEditModeKey.self] }
        set { self[WindowEditModeKey.self] = newValue }
    }
}
