//  🖥️ TUI — A Terminal UI framework for Swift
//  TextEditor+Indentation.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// MARK: - The modifier

extension View {
    /// Makes a ``TextEditor`` in this view indent as a code editor does — a
    /// TUI setting with no SwiftUI counterpart.
    ///
    /// With an indent given, Tab indents the line the caret is on, or every
    /// line the selection touches, by one `indent`, and Shift-Tab takes one
    /// away. Return starts the new line with the indentation of the line it
    /// breaks. Each is one step to undo. Option-Tab still types a tab, and
    /// F7 moves the focus on, as plain Tab does in an editor without one; so
    /// does Ctrl-Tab, where the terminal sends it. The status bar names F7
    /// while the editor has the focus.
    ///
    /// ```swift
    /// TextEditor(text: $source)
    ///     .textEditorIndentation("  ")
    /// ```
    ///
    /// Shift-Tab takes away one `indent` where a line starts with one, and
    /// otherwise a tab, or as many spaces as the indent is wide (a tab's
    /// width, for a tab indent). A line already at the margin is left as it
    /// is. A selected blank line isn't indented, as code editors leave them.
    ///
    /// - Parameter indent: One level of indentation, such as `"\t"` or four
    ///   spaces, or `nil` for none: Tab moves the focus, the default.
    /// - Returns: A view whose editors indent with `indent`.
    nonisolated public func textEditorIndentation(_ indent: String?) -> some View {
        environment(\.textEditorIndentation, indent.flatMap { $0.isEmpty ? nil : $0 })
    }
}

// MARK: - Environment

extension EnvironmentValues {
    private struct TextEditorIndentationKey: EnvironmentKey {
        static let defaultValue: String? = nil
    }

    /// One level of a ``TextEditor``'s indentation, or `nil` where Tab moves
    /// the focus — see ``View/textEditorIndentation(_:)``.
    var textEditorIndentation: String? {
        get { self[TextEditorIndentationKey.self] }
        set { self[TextEditorIndentationKey.self] = newValue }
    }
}
