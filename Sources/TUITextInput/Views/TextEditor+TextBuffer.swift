//  🖥️ TUI — A Terminal UI framework for Swift
//  TextEditor+TextBuffer.swift
//
//  `TextEditor(text:selection:)` over a `TextBuffer` (TEXT-BINDING-1 (c),
//  stage 4): TUI's own initialiser, for a document too large to edit as a
//  `String`, behind `@_spi(TextBuffer)` until stage 7 makes it public.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// B-CHUNK-1 to 3: an initialiser of TUI's own, beside SwiftUI's three, with a
// parameter type SwiftUI doesn't have, so no SwiftUI call resolves to it or
// becomes ambiguous. Find works over a buffer as over a `String`; an app's
// marks and a highlighter are not drawn over one until stage 6.
@_spi(TextBuffer)
extension TextEditor {
    /// TUI-specific. Creates a text editor over a ``TextBuffer``: for a
    /// document too large to edit as a `String`, where a key costs the same
    /// at any size.
    ///
    /// ```swift
    /// @State private var log = TextBuffer(loadedText)
    /// @State private var selection = TextBufferSelection()
    ///
    /// TextEditor(text: $log, selection: $selection)
    /// ```
    ///
    /// The editor changes the buffer where a key reaches it, and shares the
    /// rest with the value it was given, so a key costs microseconds whatever
    /// the document's size, with the app, the undo history and the editor
    /// each holding a version. Text the app writes is told from the editor's
    /// own by the parts the two versions share, and the caret and selection
    /// are carried through it, as through a change to a `String`.
    ///
    /// - Parameters:
    ///   - text: The text to edit.
    ///   - selection: The current selection, or `nil` to keep it to the
    ///     editor.
    public init(text: Binding<TextBuffer>, selection: Binding<TextBufferSelection>? = nil) {
        self.text = .buffer(text)
        self.focusID = nil
        self.isDisabled = false
        self.bufferSelection = selection
    }
}
