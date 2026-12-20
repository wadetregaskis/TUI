//  🖥️ TUI — A Terminal UI framework for Swift
//  EditorUndoText.swift
//
//  What a TextEditor's undo keeps of its text: the String, or the
//  AttributedString of an editor bound to one (G3 L4).
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

// Decisions G3 L4 (attributed steps); owner ruling B-PASTE-1-EDITOR (edits,
// not snapshots, for a `String`).
// A buffer's steps are the chunked text model's B-CHUNK-6.
/// The text a ``TextEditor``'s undo history keeps: its `String`, kept as byte
/// edits (``TextEdit``), or the `AttributedString` of an editor bound to one,
/// whose steps give back its attributes with its characters.
///
/// An attributed step keeps the values before and after it whole. That is not
/// the copy a `String`'s whole text would be:
/// an `AttributedString` is a tree, and a value edited in place shares every
/// part of it the edit did not touch with the value before.
///
/// A ``TextBuffer``'s steps are byte edits, as a `String`'s are, found and
/// made by the subtrees two versions share; the newest step's text, kept
/// whole, is a version of the buffer, which shares its chunks.
enum EditorUndoText: UndoableText {
    case plain(String)
    case attributed(AttributedString)
    case buffer(TextBuffer)

    typealias UndoEdit = EditorUndoEdit

    /// The text an editor bound to `storage` keeps.
    init(_ storage: EditorStorage) {
        switch storage {
        case .string(let text): self = .plain(text)
        case .buffer(let buffer): self = .buffer(buffer)
        }
    }

    /// Two `String`s byte for byte; two `AttributedString`s by their
    /// characters, byte for byte, so a value the app recoloured is still the
    /// text the history's edits left.
    static func sameContent(_ a: Self, _ b: Self) -> Bool {
        switch (a, b) {
        case (.plain(let a), .plain(let b)): String.sameContent(a, b)
        case (.attributed(let a), .attributed(let b)):
            AttributedTextSource.isIdentical(a, b)
                || TextEdit.sameBytes(AttributedTextSource.characters(of: a), AttributedTextSource.characters(of: b))
        case (.buffer(let a), .buffer(let b)): a == b
        default: false
        }
    }

    /// An attributed value and a buffer share their storage with the text,
    /// and are counted as nothing.
    var undoKeptBytes: Int {
        switch self {
        case .plain(let text): text.undoKeptBytes
        case .attributed, .buffer: 0
        }
    }

    /// Between two `String`s; an `AttributedString`'s steps keep the value
    /// whole, and are forgotten rather than carried through the app's edit.
    func byteEdit(to other: Self) -> TextEdit? {
        switch (self, other) {
        case (.plain(let text), .plain(let other)): TextEdit(from: text, to: other)
        case (.buffer(let text), .buffer(let other)): TextEdit(from: text, to: other)
        default: nil
        }
    }

    func applying(_ edit: TextEdit) -> Self? {
        switch self {
        case .plain(let text): edit.applied(text).map { .plain($0) }
        case .buffer(let text): edit.applied(text).map { .buffer($0) }
        case .attributed: nil
        }
    }
}

/// The edit between two of an editor's texts (``EditorUndoText``): a
/// `String`'s or a buffer's as the bytes it changed.
enum EditorUndoEdit: UndoableTextEdit {
    case plain(TextEdit)
    case attributed(before: AttributedString, after: AttributedString)
    /// Between texts of two kinds, which no editor makes:
    /// neither undone nor redone.
    case none

    init(from before: EditorUndoText, to after: EditorUndoText) {
        switch (before, after) {
        case (.plain(let before), .plain(let after)): self = .plain(TextEdit(from: before, to: after))
        case (.buffer(let before), .buffer(let after)): self = .plain(TextEdit(from: before, to: after))
        case (.attributed(let before), .attributed(let after)): self = .attributed(before: before, after: after)
        default: self = .none
        }
    }

    func reverted(_ after: EditorUndoText) -> EditorUndoText? {
        switch (self, after) {
        case (.plain(let edit), .plain(let text)): edit.reverted(text).map { .plain($0) }
        case (.plain(let edit), .buffer(let text)): edit.reverted(text).map { .buffer($0) }
        case (.attributed(let before, let left), .attributed):
            EditorUndoText.sameContent(.attributed(left), after) ? .attributed(before) : nil
        default: nil
        }
    }

    func applied(_ before: EditorUndoText) -> EditorUndoText? {
        switch (self, before) {
        case (.plain(let edit), .plain(let text)): edit.applied(text).map { .plain($0) }
        case (.plain(let edit), .buffer(let text)): edit.applied(text).map { .buffer($0) }
        case (.attributed(let from, let after), .attributed):
            EditorUndoText.sameContent(.attributed(from), before) ? .attributed(after) : nil
        default: nil
        }
    }

    var reversed: Self {
        switch self {
        case .plain(let edit): .plain(edit.reversed)
        case .attributed(let before, let after): .attributed(before: after, after: before)
        case .none: .none
        }
    }

    var changesNothing: Bool {
        switch self {
        case .plain(let edit): edit.changesNothing
        case .attributed(let before, let after): EditorUndoText.sameContent(.attributed(before), .attributed(after))
        case .none: false
        }
    }

    var keptBytes: Int {
        switch self {
        case .plain(let edit): edit.keptBytes
        case .attributed, .none: 0
        }
    }

    var plainEdit: TextEdit? {
        if case .plain(let edit) = self { edit } else { nil }
    }

    init(plainEdit: TextEdit) { self = .plain(plainEdit) }
}
