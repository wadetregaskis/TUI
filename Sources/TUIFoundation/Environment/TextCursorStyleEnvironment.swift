//  🖥️ TUI — A Terminal UI framework for Swift
//  TextCursorStyleEnvironment.swift
//
//  The text cursor's style in the environment: what `.textCursor(_:)`
//  (TUITextInput) sets, and what the run loop sets at the root of every frame
//  from the person's own settings, which is why it is here and not beside the
//  text fields that read it.
//
//  Created by LAYERED.work
//  License: MIT

import TUIStyling

// MARK: - Environment Key

extension EnvironmentValues {
    /// Environment key for the text cursor style.
    private struct TextCursorStyleKey: EnvironmentKey {
        static let defaultValue = TextCursorStyle()
    }

    /// The text cursor style for text fields.
    ///
    /// Set this value using the `.textCursor(_:)` modifier:
    ///
    /// ```swift
    /// TextField("Name", text: $name)
    ///     .textCursor(.bar, animation: .blink)
    /// ```
    ///
    /// Still, whatever was set, where the user turned the text cursor's
    /// blinking off in the host's own settings (`textCursorBlinks`).
    public var textCursorStyle: TextCursorStyle {
        get {
            let style = self[TextCursorStyleKey.self]
            guard !textCursorBlinks, style.animation != .none else { return style }
            return TextCursorStyle(shape: style.shape, animation: .none)
        }
        set { self[TextCursorStyleKey.self] = newValue }
    }
}
