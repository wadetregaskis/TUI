//  🖥️ TUI — A Terminal UI framework for Swift
//  TextEdit.swift
//
//  One edit to a text as the bytes it changed: what an undo step keeps of a
//  String's text, and how it is undone and redone on the text alone.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

extension TextEdit: UndoableTextEdit {
    // Named, as a buffer's edit is a `TextEdit` too (`TextEdit+TextBuffer.swift`).
    typealias Text = String

    var reversed: TextEdit { TextEdit(offset: offset, removed: inserted, inserted: removed) }

    var changesNothing: Bool { removed == inserted }

    var keptBytes: Int { removed.count + inserted.count }

    var plainEdit: TextEdit? { self }

    init(plainEdit: TextEdit) { self = plainEdit }
}

/// One edit to a text, as the bytes it changed: from `offset` (in UTF-8 code
/// units), `removed` gave way to `inserted`. Everything before `offset` and
/// after the removed bytes is untouched, which is what lets the edit be undone
/// and redone on the text alone.
///
/// Byte-exact rather than in characters: splicing bytes back gives back the
/// very bytes there were, whatever grapheme clusters they were part of — a
/// flag split mid-pair, a combining mark on its own, a CRLF one half of which
/// was changed.
struct TextEdit: Equatable {
    /// Where the change starts, in UTF-8 code units from the text's start.
    let offset: Int
    /// The bytes the edit took away.
    let removed: [UInt8]
    /// The bytes it put there.
    let inserted: [UInt8]

    /// The edit that turns `before` into `after`: what lies between their
    /// common start and their common end. A scan of the two, a byte at a time
    /// from each end, and so as long as the text, when the step is recorded —
    /// not on every key.
    ///
    /// The scan reads the two texts' bytes where they lie — a native string's
    /// are contiguous — and copies only the middle that changed.
    init(from before: String, to after: String) {
        var old = before
        var new = after
        let edit =
            old.withUTF8 { oldBytes in
                new.withUTF8 { newBytes in unsafe Self.difference(oldBytes, newBytes) }
            }
        (offset, removed, inserted) = edit
    }

    /// The edit at `offset` of `removed` to `inserted`.
    init(offset: Int, removed: [UInt8], inserted: [UInt8]) {
        (self.offset, self.removed, self.inserted) = (offset, removed, inserted)
    }

    /// Where `old` and `new` differ: the common start's length, and the bytes
    /// of each between the common start and the common end.
    private static func difference(
        _ old: UnsafeBufferPointer<UInt8>, _ new: UnsafeBufferPointer<UInt8>
    ) -> (Int, [UInt8], [UInt8]) {
        let (start, end) = unsafe sharedEnds(old, new)
        return unsafe (start, Array(old[start..<(old.count - end)]), Array(new[start..<(new.count - end)]))
    }

    // A byte at a time until H-87.
    /// How many bytes `old` and `new` share at their start, and then at their
    /// end, the end not reaching into the start: the scan from each end that
    /// finds where two texts differ. By `memcmp`, a block at a time
    /// (`EditorWrittenText.commonEnds`), not a byte at a time; the end found
    /// apart from the start is the same end, cut short at the start.
    static func sharedEnds(_ old: UnsafeBufferPointer<UInt8>, _ new: UnsafeBufferPointer<UInt8>) -> (start: Int, end: Int) {
        let (start, end) = unsafe EditorWrittenText.commonEnds(old, new)
        return (start, min(end, min(old.count, new.count) - start))
    }

    // H-87.
    /// Whether `a` and `b` are the same bytes — not `==`, which takes two
    /// canonically equivalent texts for one (a precomposed "é" and an "e"
    /// with a combining accent): a history of byte edits has to see the text
    /// it left, byte for byte. Storage two strings share is answered at once;
    /// otherwise one `memcmp` of the bytes — not `elementsEqual`, a loop of
    /// a byte at a time, which was 22.7% of an undo-heavy session's time
    /// once an undo checked its splice with it.
    static func sameBytes(_ a: String, _ b: String) -> Bool {
        var a = a
        var b = b
        return a.withUTF8 { x in
            b.withUTF8 { y in
                guard x.count == y.count else { return false }
                guard let left = x.baseAddress, let right = y.baseAddress, unsafe left != right else { return true }
                return unsafe memcmp(left, right, x.count) == 0
            }
        }
    }

    /// `after` with the edit taken back — the text before it — or `nil` where
    /// `after` does not hold the inserted bytes at the edit's place, so is not
    /// the text the edit left.
    func reverted(_ after: String) -> String? {
        Self.splice(after, at: offset, expecting: inserted, putting: removed)
    }

    /// `before` with the edit made again, or `nil` where `before` is not the
    /// text the edit was made to.
    func applied(_ before: String) -> String? {
        Self.splice(before, at: offset, expecting: removed, putting: inserted)
    }

    // Until 2026-12-20 every splice copied the text into an array, built the
    // result in another and decoded it, checking every byte: most of an
    // undo's 33 ms at 100 MB in a release build, where a key, its text
    // spliced as blocks, cost 8.
    /// `text` with `expecting`, the bytes at `offset`, given way to `putting`,
    /// or `nil` where `text` does not hold `expecting` there.
    ///
    /// Made as a key's edit is (``EditorLayout/splicing(_:bytes:with:)``): the
    /// bytes kept copied once, as blocks, into a string made the size it ends
    /// up, the text checked for the expected bytes with a `memcmp`. Only where
    /// the edit starts and ends between two scalars and `putting` is UTF-8 of
    /// its own; an edit inside a scalar (an "é" made an "è" changes its last
    /// byte alone) is spliced as bytes and decoded whole, which gives back the
    /// very bytes there were.
    private static func splice(_ text: String, at offset: Int, expecting: [UInt8], putting: [UInt8]) -> String? {
        var source = text
        // Bridged text read as UTF-8 once, so the offsets below are bytes.
        source.makeContiguousUTF8()
        let end = offset + expecting.count
        let found: (holds: Bool, aligned: Bool) = source.withUTF8 { bytes in
            guard offset >= 0, end <= bytes.count else { return (false, false) }
            let holds = expecting.isEmpty || expecting.withUnsafeBufferPointer { wanted in
                unsafe memcmp(bytes.baseAddress! + offset, wanted.baseAddress!, wanted.count) == 0
            }
            // A scalar starts at a byte that is not a continuation byte
            // (10xxxxxx), and at the text's end.
            func startsScalar(_ index: Int) -> Bool { unsafe index == bytes.count || bytes[index] & 0xC0 != 0x80 }
            return (holds, startsScalar(offset) && startsScalar(end))
        }
        guard found.holds else { return nil }
        // Bytes, not `Data`: whether they are UTF-8 of their own is the question.
        // swiftlint:disable:next optional_data_string_conversion
        if found.aligned, String(decoding: putting, as: UTF8.self).utf8.elementsEqual(putting) {
            return EditorLayout.splicing(source, bytes: offset..<end, with: putting)
        }
        return splicedAsBytes(source, at: offset, removing: expecting.count, putting: putting)
    }

    /// `text` with the `removing` bytes at `offset` given way to `putting`,
    /// spliced as bytes and decoded: an edit inside a scalar.
    private static func splicedAsBytes(_ text: String, at offset: Int, removing: Int, putting: [UInt8]) -> String? {
        let bytes = Array(text.utf8)
        var result = [UInt8]()
        result.reserveCapacity(bytes.count - removing + putting.count)
        result += bytes[..<offset]
        result += putting
        result += bytes[(offset + removing)...]
        return String(bytes: result, encoding: .utf8)
    }
}
