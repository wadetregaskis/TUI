//  🖥️ TUI — A Terminal UI framework for Swift
//  TextFieldHandler+FocusLog.swift
//
//  What a text field writes to the focus log (`TUI_DEBUG_FOCUS=1`), and what
//  it keeps out of it: hidden text.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

extension TextFieldHandler {
    /// The focus log's stand-in for hidden text: a fixed word, the same for
    /// every text, which says neither what it is nor how long.
    nonisolated static let hiddenInFocusLog = "<hidden>"

    // The owner, 2026-11-10: hidden text "should not reveal its contents in
    // any way".
    /// `string` as the field's focus-log lines show it: quoted, or, where the
    /// field hides its text (``isSecure``: a ``SecureField``, or a
    /// ``TextField`` whose text is redacted), ``hiddenInFocusLog``. Hidden text
    /// reveals nothing of its contents, and a log a user turned on to report a
    /// focus bug goes into the report.
    func focusLogText(_ string: String) -> String {
        isSecure ? Self.hiddenInFocusLog : string.debugDescription
    }

    /// Writes `message` to the focus log: only under `TUI_DEBUG_FOCUS=1`, to
    /// its file (`FocusDebugLog.write`), or, where ``focusLogDestination`` names a
    /// file, always to that one, for a test to read what the field logs.
    func logFocus(_ message: @autoclosure () -> String) {
        if let focusLogDestination {
            DiagnosticChannel.emit(message() + "\n", to: focusLogDestination)
        } else {
            FocusDebugLog.write(message())
        }
    }
}
