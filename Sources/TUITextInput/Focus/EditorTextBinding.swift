//  🖥️ TUI — A Terminal UI framework for Swift
//  EditorTextBinding.swift
//
//  The text a TextEditor is bound to, as its handler reads and writes it:
//  through the seam its layout reads (`EditorStorage`), so the handler holds
//  no `String` of its own.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

/// The binding a ``TextEditor`` edits: a `String`'s, which an editor of an
/// `AttributedString` makes over its value's characters, or a
/// ``TextBuffer``'s.
///
/// Read and written as ``EditorStorage``, the text its layout reads, so every
/// comparison of the bound text with the one the editor wrote, or laid out,
/// is the storage's own (``EditorStorage/hasSameBytes(as:)``).
enum EditorTextBinding {
    case string(Binding<String>)
    case buffer(Binding<TextBuffer>)

    /// Whether the binding is a buffer's.
    var isBuffer: Bool {
        if case .buffer = self { true } else { false }
    }

    /// The text the binding holds now.
    var storage: EditorStorage {
        switch self {
        case .string(let binding): .string(binding.wrappedValue)
        case .buffer(let binding): .buffer(binding.wrappedValue)
        }
    }

    /// Hands the binding `storage`, a text of the binding's own kind: the
    /// editor writes a buffer only to a buffer's binding.
    func write(_ storage: EditorStorage) {
        switch (self, storage) {
        case (.string(let binding), _): binding.wrappedValue = storage.string
        case (.buffer(let binding), .buffer(let buffer)): binding.wrappedValue = buffer
        case (.buffer(let binding), .string(let text)): binding.wrappedValue = TextBuffer(text)
        }
    }

    /// `text` as a text of the binding's kind: a buffer of it for a buffer's.
    func storage(of text: String) -> EditorStorage {
        isBuffer ? .buffer(TextBuffer(text)) : .string(text)
    }
}
