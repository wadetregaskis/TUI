//  🖥️ TUI — A Terminal UI framework for Swift
//  EditorStorage.swift
//
//  The text a TextEditor's layout reads, behind one narrow seam (B-CHUNK-7):
//  what each of the editor's readers asks of the text's bytes, in one place,
//  so that a second kind of text can stand behind it.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

// B-CHUNK-7 (TEXT-BINDING-1 (c), stage 3): an enum rather than a generic
// parameter, so the editor's code is compiled once; a switch a line read is
// lost in the line's copy.
/// The text an editor's layout (``EditorLayout``, ``EditorLines``) reads:
/// what each of its readers asks of the text's bytes.
///
/// Its questions are a line's characters, a run of bytes, one byte, the
/// length, an edit's splice, and whether two texts are the same. Where each
/// line starts is the lines' (``EditorLines``).
enum EditorStorage {
    /// A `String`, its bytes read by offset where they are contiguous, as a
    /// native string's are.
    case string(String)

    /// `text`, read as UTF-8 once where it is bridged, so its offsets are
    /// O(1).
    init(_ text: String) {
        var text = text
        text.makeContiguousUTF8()
        self = .string(text)
    }

    /// An empty text.
    static var empty: Self { .string("") }

    /// How many UTF-8 bytes the text is.
    var utf8Count: Int {
        switch self {
        case .string(let text): text.utf8.count
        }
    }

    /// The whole text as one `String`.
    var string: String {
        switch self {
        case .string(let text): text
        }
    }

    /// Calls `body` with the text's bytes where they lie in one run in
    /// memory.
    func withContiguousBytes<Result>(_ body: (UnsafeBufferPointer<UInt8>) -> Result) -> Result? {
        switch self {
        case .string(let text): text.utf8.withContiguousStorageIfAvailable(body)
        }
    }

    /// The byte at `offset`, which lies before the end.
    func byte(at offset: Int) -> UInt8 {
        switch self {
        case .string(let text):
            let utf8 = text.utf8
            return utf8.withContiguousStorageIfAvailable { unsafe $0[offset] }
                ?? utf8[utf8.index(utf8.startIndex, offsetBy: offset)]
        }
    }

    /// The characters of the bytes `range`, which start and end on a
    /// character's edge, as a line's do: a string of their own.
    func characters(in range: Range<Int>) -> TextCharacters {
        switch self {
        case .string(let text):
            let utf8 = text.utf8
            if let line = utf8.withContiguousStorageIfAvailable({ buffer in
                // Whole lines of a string's own bytes: valid UTF-8.
                // swiftlint:disable:next optional_data_string_conversion
                TextCharacters(unsafe String(decoding: UnsafeBufferPointer(rebasing: buffer[range]), as: UTF8.self))
            }) {
                return line
            }
            let lower = utf8.index(utf8.startIndex, offsetBy: range.lowerBound)
            return TextCharacters(text[lower..<utf8.index(lower, offsetBy: range.count)])
        }
    }

    /// Appends the bytes `range` to `bytes`.
    func appendBytes(in range: Range<Int>, to bytes: inout [UInt8]) {
        switch self {
        case .string(let text):
            let utf8 = text.utf8
            bytes += utf8[utf8.index(utf8.startIndex, offsetBy: range.lowerBound)..<utf8.index(utf8.startIndex, offsetBy: range.upperBound)]
        }
    }

    /// The text with the bytes in `span` given way to `inserted`, whole
    /// lines' UTF-8: copied once, as blocks, into a string made the size it
    /// ends up (``EditorLayout/splicing(_:bytes:with:)``).
    func splicing(bytes span: Range<Int>, with inserted: [UInt8]) -> Self {
        switch self {
        case .string(let text): .string(EditorLayout.splicing(text, bytes: span, with: inserted))
        }
    }

    /// Whether `known` is this text with the bytes in `span` given way to
    /// `inserted`: compared a block at a time by `memcmp`, never made
    /// (``EditorLayout/isSplice(_:of:bytes:with:)``).
    func isSplice(_ known: Self, bytes span: Range<Int>, with inserted: [UInt8]) -> Bool {
        switch (self, known) {
        case (.string(let text), .string(let known)): EditorLayout.isSplice(known, of: text, bytes: span, with: inserted)
        }
    }

    /// Whether the two are the same text, byte for byte, compared from their
    /// storage (``TextEdit/sameBytes(_:_:)``).
    func hasSameBytes(as other: Self) -> Bool {
        switch (self, other) {
        case (.string(let a), .string(let b)): TextEdit.sameBytes(a, b)
        }
    }

    /// Whether the two are the same text, as the editor's marks and the find
    /// bar's matches tell a text they are of (``EditorMarkStore/isSameText(_:_:)``).
    func isSameText(as other: Self) -> Bool {
        switch (self, other) {
        case (.string(let a), .string(let b)): EditorMarkStore.isSameText(a, b)
        }
    }
}
