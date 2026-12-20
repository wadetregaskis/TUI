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
/// `AttributedString` makes over its value's characters.
///
/// Read and written as ``EditorStorage``, the text its layout reads, so every
/// comparison of the bound text with the one the editor wrote, or laid out,
/// is the storage's own (``EditorStorage/hasSameBytes(as:)``).
enum EditorTextBinding {
    case string(Binding<String>)

    /// The text the binding holds now.
    var storage: EditorStorage {
        switch self {
        case .string(let binding): .string(binding.wrappedValue)
        }
    }

    /// Hands the binding `storage`, a text of the binding's own kind.
    func write(_ storage: EditorStorage) {
        switch self {
        case .string(let binding): binding.wrappedValue = storage.string
        }
    }
}
