//  🖥️ TUI — A Terminal UI framework for Swift
//  EditorStorage.swift
//
//  The text a TextEditor's layout reads, behind one narrow seam (B-CHUNK-7):
//  a contiguous `String`, as every editor has had, or a `TextBuffer`, a tree
//  of chunks, for a document too large to copy on every key.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore

// B-CHUNK-7 (TEXT-BINDING-1 (c), stage 3): an enum rather than a generic
// parameter, so the editor's code is compiled once; a switch a line read is
// lost in the line's copy.
/// The text an editor's layout (``EditorLayout``, ``EditorLines``) reads:
/// what each of its readers asks of the text's bytes, answered from a
/// contiguous `String` or from a ``TextBuffer``.
///
/// Its questions are a line's characters, a run of bytes, one byte, the
/// length, an edit's splice, and whether two texts are the same. Where each
/// line starts is the lines' (``EditorLines``): an array beside a `String`,
/// the tree's own counts for a buffer.
enum EditorStorage {
    /// A `String`, its bytes read by offset where they are contiguous, as a
    /// native string's are.
    case string(String)
    /// A tree of chunks: an edit copies a chunk and the path to it, and a
    /// line is found by the counts the tree keeps.
    case buffer(TextBuffer)

    /// `text`, read as UTF-8 once where it is bridged, so its offsets are
    /// O(1).
    init(_ text: String) {
        var text = text
        text.makeContiguousUTF8()
        self = .string(text)
    }

    /// An empty text.
    static var empty: Self { .string("") }

    /// Whether the text is a buffer's.
    var isBuffer: Bool {
        if case .buffer = self { true } else { false }
    }

    /// How many UTF-8 bytes the text is.
    var utf8Count: Int {
        switch self {
        case .string(let text): text.utf8.count
        case .buffer(let buffer): buffer.utf8Count
        }
    }

    /// The whole text as one `String`: a `String`'s own; a buffer's copied
    /// out, as long as the text, which nothing on a buffer editor's key's
    /// path asks for.
    var string: String {
        switch self {
        case .string(let text): text
        case .buffer(let buffer): buffer.string
        }
    }

    /// Calls `body` with the text's bytes where they lie in one run in
    /// memory: `nil` for a buffer, whose bytes are in chunks.
    func withContiguousBytes<Result>(_ body: (UnsafeBufferPointer<UInt8>) -> Result) -> Result? {
        switch self {
        case .string(let text): text.utf8.withContiguousStorageIfAvailable(body)
        case .buffer: nil
        }
    }

    /// Whether the text's bytes lie in one run in memory: not a buffer's, nor
    /// a bridged `NSString`'s.
    var isContiguous: Bool { unsafe withContiguousBytes { _ in true } ?? false }

    /// The byte at `offset`, which lies before the end.
    func byte(at offset: Int) -> UInt8 {
        switch self {
        case .string(let text):
            let utf8 = text.utf8
            return utf8.withContiguousStorageIfAvailable { unsafe $0[offset] }
                ?? utf8[utf8.index(utf8.startIndex, offsetBy: offset)]
        case .buffer(let buffer):
            return buffer.byte(at: offset)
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
                TextCharacters(unsafe String.utf8Decoded(UnsafeBufferPointer(rebasing: buffer[range])))
            }) {
                return line
            }
            let lower = utf8.index(utf8.startIndex, offsetBy: range.lowerBound)
            return TextCharacters(text[lower..<utf8.index(lower, offsetBy: range.count)])
        case .buffer(let buffer):
            var chunks = buffer.chunks(in: Self.indices(range)).makeIterator()
            // A line in one chunk, as most are, is that chunk's substring: no
            // copy. A line across chunks is copied out, the edges' CRLFs whole.
            guard let first = chunks.next() else { return TextCharacters() }
            guard let second = chunks.next() else { return TextCharacters(first) }
            var line = String(first)
            line.reserveCapacity(range.count)
            line += second
            while let next = chunks.next() { line += next }
            return TextCharacters(line)
        }
    }

    /// Appends the bytes `range` to `bytes`.
    func appendBytes(in range: Range<Int>, to bytes: inout [UInt8]) {
        switch self {
        case .string(let text):
            let utf8 = text.utf8
            bytes += utf8[utf8.index(utf8.startIndex, offsetBy: range.lowerBound)..<utf8.index(utf8.startIndex, offsetBy: range.upperBound)]
        case .buffer(let buffer):
            guard !range.isEmpty else { return }
            for chunk in buffer.chunks(in: Self.indices(range)) { bytes += chunk.utf8 }
        }
    }

    /// Appends the text of the bytes `range`, which start and end on a
    /// character's edge, to `string`: copied as a block, or a chunk at a time.
    func append(_ range: Range<Int>, to string: inout String) {
        switch self {
        case .string(let text):
            let lower = text.utf8.index(text.utf8.startIndex, offsetBy: range.lowerBound)
            string += text[lower..<text.utf8.index(lower, offsetBy: range.count)]
        case .buffer(let buffer):
            guard !range.isEmpty else { return }
            for chunk in buffer.chunks(in: Self.indices(range)) { string += chunk }
        }
    }

    /// The bytes `range`, copied out.
    func bytes(in range: Range<Int>) -> [UInt8] {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(range.count)
        appendBytes(in: range, to: &bytes)
        return bytes
    }

    /// The text with the bytes in `span` given way to `inserted`, whole
    /// lines' UTF-8: a `String` copied once, as blocks, into a string made
    /// the size it ends up (``EditorLayout/splicing(_:bytes:with:)``); a
    /// buffer changed where the span lies, sharing the rest with this one.
    func splicing(bytes span: Range<Int>, with inserted: [UInt8]) -> Self {
        switch self {
        case .string(let text):
            return .string(EditorLayout.splicing(text, bytes: span, with: inserted))
        case .buffer(var buffer):
            // Bytes, not `Data`: whole lines' UTF-8, from their characters.
            buffer.replaceSubrange(Self.indices(span), with: String.utf8Decoded(inserted))
            return .buffer(buffer)
        }
    }

    /// The text with each of `matches`, UTF-8 offsets into it in order and
    /// apart, given way to `replacement`: a `String` built afresh in one pass
    /// (``FindMatches/replacing(_:in:with:)``), a buffer changed at each,
    /// the last first, so the offsets before it hold.
    func replacing(_ matches: [Range<Int>], with replacement: String) -> Self {
        switch self {
        case .string(let text):
            return .string(FindMatches.replacing(matches, in: text, with: replacement))
        case .buffer(var buffer):
            for match in matches.reversed() { buffer.replaceSubrange(Self.indices(match), with: replacement) }
            return .buffer(buffer)
        }
    }

    /// Whether `known` is this text with the bytes in `span` given way to
    /// `inserted`: two `String`s compared a block at a time by `memcmp`,
    /// never made (``EditorLayout/isSplice(_:of:bytes:with:)``); a buffer's
    /// splice made, which costs a chunk and a path, and compared with
    /// `known` by the subtrees the two do not share.
    func isSplice(_ known: Self, bytes span: Range<Int>, with inserted: [UInt8]) -> Bool {
        switch (self, known) {
        case (.string(let text), .string(let known)):
            return EditorLayout.isSplice(known, of: text, bytes: span, with: inserted)
        case (.buffer, .buffer(let known)):
            guard case .buffer(let spliced) = splicing(bytes: span, with: inserted) else { return false }
            return spliced == known
        default:
            return false
        }
    }

    /// Whether the two are the same text, byte for byte: two `String`s
    /// compared from their storage (``TextEdit/sameBytes(_:_:)``), two
    /// buffers by the subtrees they do not share. A `String` is never a
    /// buffer's text: an editor holds one or the other.
    func hasSameBytes(as other: Self) -> Bool {
        switch (self, other) {
        case (.string(let a), .string(let b)): TextEdit.sameBytes(a, b)
        case (.buffer(let a), .buffer(let b)): a == b
        default: false
        }
    }

    /// Whether the two are the same text, as the editor's marks and the find
    /// bar's matches tell a text they are of (``EditorMarkStore/isSameText(_:_:)``);
    /// two buffers byte for byte.
    func isSameText(as other: Self) -> Bool {
        switch (self, other) {
        case (.string(let a), .string(let b)): EditorMarkStore.isSameText(a, b)
        case (.buffer(let a), .buffer(let b)): a == b
        default: false
        }
    }

    /// The buffer indices of the bytes `range`.
    private static func indices(_ range: Range<Int>) -> Range<TextBuffer.Index> {
        TextBuffer.Index(range.lowerBound)..<TextBuffer.Index(range.upperBound)
    }
}
