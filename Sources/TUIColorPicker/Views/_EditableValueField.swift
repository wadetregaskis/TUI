//  🖥️ TUI — A Terminal UI framework for Swift
//  _EditableValueField.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUIFoundation
import TUITextInput

// MARK: - Editable value field

/// A text field that edits a value through free-form text.
///
/// While focused it shows exactly what you type — it never reformats the text
/// out from under you — and parses each keystroke to update the model live
/// (best-effort: input with no value characters simply doesn't move the value,
/// via the caller's `commit`). When focus is lost it shows the canonical
/// ``format`` again, "prettying" the entry (e.g. `0xF` → `0x0F`, `9` → `9%`).
///
/// This decouples the *displayed* text from the *stored* value: the previous
/// binding-based fields re-derived the formatted text every render, so a
/// backspace or a digit was immediately reformatted/clamped, fighting the edit
/// (typing `9` into `5%` produced `90%`; backspacing `0xFF` gave `0x0F`).
/// Internal rather than file-private since ``_ChannelRow`` moved out: the row and
/// the field it is built from are one control split across two files, and the
/// only alternative was to keep a 100-line duplicate of the row so that a
/// `private` could stand.
struct _EditableValueField: View {
    let focusID: String
    let width: Int
    let format: () -> String
    let commit: (String) -> Void

    @Environment(\.focusManager) private var focusManager
    /// The text being edited. Shown only while focused; seeded from `format()`.
    @State private var draft: String

    init(focusID: String, width: Int, format: @escaping () -> String, commit: @escaping (String) -> Void) {
        self.focusID = focusID
        self.width = width
        self.format = format
        self.commit = commit
        _draft = State(wrappedValue: format())
    }

    var body: some View {
        let focused = focusManager?.isFocused(id: focusID) ?? false
        return TextField("", text: Binding(
            get: { focused ? draft : format() },
            set: { draft = $0; commit($0) }))
            .focusID(focusID)
            .frame(width: width)
            .onChange(of: focused) { _, nowFocused in
                // Re-seed the editing text from the current value on focus-gain,
                // so editing starts from what was displayed.
                if nowFocused { draft = format() }
            }
    }
}

extension _EditableValueField: ResolvesOwnEnvironment {
    package func resolveOwnEnvironment(_ environment: EnvironmentValues) {
        _focusManager.resolveEnvironment(environment)
    }
}
