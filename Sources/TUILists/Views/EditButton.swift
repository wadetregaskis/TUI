//  🖥️ TUI — A Terminal UI framework for Swift
//  EditButton.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUIFoundation

/// A button that toggles the environment's edit mode. Mirrors SwiftUI's
/// `EditButton`.
///
/// It reads and drives the `\.editMode` binding. Every window supplies one,
/// so the button works wherever it is put, and your own views read the mode
/// it sets:
///
/// ```swift
/// @Environment(\.editMode) private var editMode
///
/// var body: some View {
///     VStack {
///         EditButton()
///         if editMode?.wrappedValue.isEditing == true { Text("Editing") }
///         List { … }
///     }
/// }
/// ```
///
/// To keep the mode in state of your own, write its binding above the button
/// and what reads it: `.environment(\.editMode, $editMode)`. Under
/// `.environment(\.editMode, nil)` the button has no mode to set, and is
/// disabled.
///
/// Its title is TUI's own Edit or Done (`button.edit`, `button.done`), in the
/// app's language and in a subtree's `\.locale`, as SwiftUI's is the system's.
/// > Important: TUI's own views do **nothing** with the mode. The button is
/// > here so that code ported from SwiftUI compiles and behaves the same.
/// >
/// > TUI's `List` and `Table` follow the macOS style: they are not modal.
/// > Rows drag to reorder, <kbd>Delete</kbd> removes one and the keyboard move
/// > works whenever `onMove`/`onDelete` are present — there is no mode to enter
/// > first, and nothing in the framework reads this value. (SwiftUI agrees
/// > about the platform: it marks `EditMode` and `EditButton` unavailable on
/// > macOS.) It is the app's to read, for editing UI of its own.
public struct EditButton {
    @Environment(\.editMode) private var editMode

    /// Creates an edit button.
    public init() {}

    /// The views that make up this one.
    @MainActor public var body: some View {
        let isEditing = editMode?.wrappedValue.isEditing ?? false
        return Button(localized: isEditing ? LocalizationKey.Button.done : .edit) {
            guard let editMode else { return }
            editMode.wrappedValue = editMode.wrappedValue.isEditing ? .inactive : .active
        }
        // Where the app wrote `nil`, or outside a window, which is where the
        // binding comes from when the app writes nothing: a view drawn by
        // itself, in a test.
        .disabled(editMode == nil)
    }
}
extension EditButton: View {}

// MARK: - Environment without reflection

@MainActor extension EditButton: ResolvesOwnEnvironment {
    package func resolveOwnEnvironment(_ environment: EnvironmentValues) {
        _editMode.resolveEnvironment(environment)
    }
}
