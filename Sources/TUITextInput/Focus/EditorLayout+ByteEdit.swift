//  🖥️ TUI — A Terminal UI framework for Swift
//  EditorLayout+ByteEdit.swift
//
//  A byte edit of a TextEditor's text — an undo's or a redo's, or the app's
//  own write of a new text — as the lines it leaves, so it is spliced into the
//  layout as a key's edit is rather than the text laid out again whole (H-87,
//  TEXTIN-8, EDITOR-REWRAP).
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

extension EditorLayout {
    /// The lines `edit`, a byte edit of this layout's text, leaves: the lines
    /// its bytes reach, from the start of the first to the break after the
    /// last, made again from their bytes with the edit's spliced in, and every
    /// other line this layout's own. What an undo or a redo hands the layout
    /// (``TextUndoHistory``'s steps are byte edits, ``TextEdit``), to be
    /// spliced in as a key's edit is (``replacing(_:)``): so it costs the
    /// lines it reached, where writing its text whole cost the document laid
    /// out and wrapped again.
    ///
    /// The lines are found by the byte span alone, so an edit that splits a
    /// character or a CRLF in two is still placed: whatever its bytes make of
    /// the lines it reaches is what they are split into.
    ///
    /// - Returns: `nil` where the text mixes kinds of line break, or where the
    ///   lines the edit reached break by any but ``lineEnding`` once it is
    ///   made — it put in or took out a break of another kind, or half a
    ///   CRLF: there joining the lines would not give back the edit's bytes,
    ///   and the caller writes the text whole. `nil` too for an edit that
    ///   reaches past the text, which is not one of this text's, and for one
    ///   that leaves a single line in a text whose ending is not LF, which a
    ///   layout made afresh gives LF.
    func lines(after edit: TextEdit) -> EditedLines? {
        guard hasOneLineEnding else { return nil }
        var source = text
        // Bridged text read as UTF-8 once, so the offsets below are bytes.
        source.makeContiguousUTF8()
        let utf8 = source.utf8
        let end = edit.offset + edit.removed.count
        guard end <= utf8.count else { return nil }
        let first = line(containingUTF8Offset: edit.offset)
        let last = line(containingUTF8Offset: end)
        // The span of the lines reached, with the break after the last where
        // a line follows it: so an edit at a line's very end, or to its break,
        // is inside it.
        let followed = last + 1 < lineStarts.count
        let lower = lineStarts[first]
        let upper = followed ? lineStarts[last + 1] : utf8.count
        var bytes: [UInt8] = []
        bytes.reserveCapacity(upper - lower - edit.removed.count + edit.inserted.count)
        bytes += utf8[utf8.index(utf8.startIndex, offsetBy: lower)..<utf8.index(utf8.startIndex, offsetBy: edit.offset)]
        bytes += edit.inserted
        bytes += utf8[utf8.index(utf8.startIndex, offsetBy: end)..<utf8.index(utf8.startIndex, offsetBy: upper)]
        // Bytes, not `Data`: lines' UTF-8 and an edit's, which the text was.
        // swiftlint:disable:next optional_data_string_conversion
        let spliced = String(decoding: bytes, as: UTF8.self)
        let breaks = Self.lineBreaks(in: spliced)
        // One line, or lines broken as the text's are.
        guard breaks.starts.count == 1 || (breaks.isUniform && breaks.ending == lineEnding) else { return nil }
        // A text of one line is laid out afresh with LF as its ending, whatever
        // breaks it had, and the next Return puts in an LF: so the step that
        // leaves one is written whole, as it was until H-87, rather than keep
        // this layout's CRLF or CR. One line is cheap to lay out.
        if lineEnding != "\n", first == 0, last == lineStarts.count - 1, breaks.starts.count == 1 { return nil }
        var lines = Self.lines(of: spliced, startingAt: breaks.starts)
        // The break after the last line reached ends the span: what follows
        // it is the next line's, kept.
        if followed { lines.removeLast() }
        return EditedLines(base: self.lines, replacing: first..<(last + 1), with: lines)
    }

    // EDITOR-REWRAP (2026-12-05) made this; before it such a text was laid out
    // and wrapped again whole: 22% of the frame of Stress's
    // `app-shapes/text-editor-typing`.
    /// The edit of this layout's text that `text`, the app's write of a new
    /// one, makes: the bytes between the two texts' common start and common
    /// end (``TextEdit/sharedEnds(_:_:)``, a `memcmp` a block at a time),
    /// whose lines are made again and spliced in as an undo's are
    /// (``lines(after:)``, ``replacing(_:)``). So the layout of a text the
    /// app wrote a keystroke's change into — as a binding that hands back a
    /// new string for each key does, and SwiftUI's own `TextEditor` lets it —
    /// keeps every line the change did not reach, and their rows, rather than
    /// being laid out and wrapped again whole.
    ///
    /// The layout it leaves (``laidOut(_:reusingStorage:)``) is the one the
    /// text laid out afresh makes, line for line and row for row
    /// (`EditorAppWriteLayoutTests`).
    ///
    /// - Returns: `nil` where ``lines(after:)`` can't place the change, where
    ///   the splice is not `text` byte for byte, and where the change is most
    ///   of the text — a text replaced whole, which costs less laid out afresh
    ///   than read twice to be spliced. The caller lays those out afresh.
    func edit(writing text: String) -> Edit? {
        guard hasOneLineEnding else { return nil }
        var old = self.text
        var new = text
        let step: TextEdit? = old.withUTF8 { oldBytes in
            new.withUTF8 { newBytes in
                let (start, end) = unsafe TextEdit.sharedEnds(oldBytes, newBytes)
                let (oldEnd, newEnd) = (oldBytes.count - end, newBytes.count - end)
                guard 2 * max(oldEnd - start, newEnd - start) <= max(oldBytes.count, newBytes.count) else { return nil }
                return unsafe TextEdit(
                    offset: start, removed: Array(oldBytes[start..<oldEnd]), inserted: Array(newBytes[start..<newEnd]))
            }
        }
        // The splice compared with the text written, byte for byte, by memcmp,
        // and the edit's text that string: the binding's, which the layout
        // it leaves then shares, so the next frame's check of the text
        // answers from its storage.
        guard let step, let lines = lines(after: step) else { return nil }
        return replacing(lines, known: text)
    }

    // Until 2026-12-20 an undo, a redo and the app's write each made the
    // splice's text afresh and compared it with theirs: a second copy of
    // the document, 6.6 ms of a 100 MB one's undo in a release build.
    /// Whether `known` is `text` with the bytes in `span` given way to
    /// `inserted`: compared a block at a time by `memcmp`, never made.
    static func isSplice(_ known: String, of text: String, bytes span: Range<Int>, with inserted: [UInt8]) -> Bool {
        var (old, new) = (text, known)
        // The comparison is in functions of its own, each closure a single call: written as one expression of
        // nested closures it took the type checker past the gate's solver budget.
        return old.withUTF8 { before in
            new.withUTF8 { after in unsafe isSplice(after, of: before, bytes: span, with: inserted) }
        }
    }

    /// ``isSplice(_:of:bytes:with:)`` over the two texts' bytes.
    private static func isSplice(
        _ after: UnsafeBufferPointer<UInt8>, of before: UnsafeBufferPointer<UInt8>, bytes span: Range<Int>,
        with inserted: [UInt8]
    ) -> Bool {
        guard after.count == before.count - span.count + inserted.count else { return false }
        return inserted.withUnsafeBufferPointer { middle in unsafe isSplice(after, of: before, bytes: span, middle: middle) }
    }

    /// ``isSplice(_:of:bytes:with:)`` with the inserted bytes as a buffer too: the head, the middle and the tail.
    private static func isSplice(
        _ after: UnsafeBufferPointer<UInt8>, of before: UnsafeBufferPointer<UInt8>, bytes span: Range<Int>,
        middle: UnsafeBufferPointer<UInt8>
    ) -> Bool {
        guard unsafe sameBytes(before, at: 0, after, at: 0, count: span.lowerBound) else { return false }
        guard unsafe sameBytes(middle, at: 0, after, at: span.lowerBound, count: middle.count) else { return false }
        let tail = before.count - span.upperBound
        return unsafe sameBytes(before, at: span.upperBound, after, at: span.lowerBound + middle.count, count: tail)
    }

    /// Whether the `count` bytes of `a` from `i` are those of `b` from `j`:
    /// no bytes always are, whatever the buffers.
    private static func sameBytes(
        _ a: UnsafeBufferPointer<UInt8>, at i: Int, _ b: UnsafeBufferPointer<UInt8>, at j: Int, count: Int
    ) -> Bool {
        guard count > 0 else { return true }
        guard let left = a.baseAddress, let right = b.baseAddress else { return false }
        return unsafe memcmp(left + i, right + j, count) == 0
    }
}
