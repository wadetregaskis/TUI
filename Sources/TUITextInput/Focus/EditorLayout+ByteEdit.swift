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
        let total = storage.utf8Count
        let end = edit.offset + edit.removed.count
        guard end <= total else { return nil }
        let first = line(containingUTF8Offset: edit.offset)
        let last = line(containingUTF8Offset: end)
        // The span of the lines reached, with the break after the last where
        // a line follows it: so an edit at a line's very end, or to its break,
        // is inside it.
        let followed = last + 1 < self.lines.count
        let lower = lineStart(first)
        let upper = followed ? lineStart(last + 1) : total
        var bytes: [UInt8] = []
        bytes.reserveCapacity(upper - lower - edit.removed.count + edit.inserted.count)
        storage.appendBytes(in: lower..<edit.offset, to: &bytes)
        bytes += edit.inserted
        storage.appendBytes(in: end..<upper, to: &bytes)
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
        if lineEnding != "\n", first == 0, last == self.lines.count - 1, breaks.starts.count == 1 { return nil }
        var lines = Self.lines(of: spliced, startingAt: breaks.starts)
        // The break after the last line reached ends the span: what follows
        // it is the next line's, kept.
        if followed { lines.removeLast() }
        return EditedLines(base: self.lines, replacing: first..<(last + 1), with: lines)
    }

    // EDITOR-REWRAP (2026-12-05) made this; before it such a text was laid out
    // and wrapped again whole: 22% of the frame of Stress's
    // `app-shapes/text-editor-typing`.
    /// The edit of this layout's text that `written`, the app's write of a new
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
    /// Two buffers' common start and end are found by the subtrees they
    /// share (``TextBuffer/sharedScalarEnds(_:_:)``), so an app's write of a
    /// buffer it edited costs the change, whatever the buffer's size.
    ///
    /// - Returns: `nil` where ``lines(after:)`` can't place the change, where
    ///   the splice is not `written` byte for byte, and where the change is most
    ///   of the text — a text replaced whole, which costs less laid out afresh
    ///   than read twice to be spliced. The caller lays those out afresh.
    func edit(writing written: EditorStorage) -> Edit? {
        guard hasOneLineEnding else { return nil }
        let step: TextEdit?
        switch (storage, written) {
        case (.string(var old), .string(var new)):
            step = old.withUTF8 { oldBytes in
                new.withUTF8 { newBytes in
                    let (start, end) = unsafe TextEdit.sharedEnds(oldBytes, newBytes)
                    let (oldEnd, newEnd) = (oldBytes.count - end, newBytes.count - end)
                    guard Self.isSmall(start, oldEnd, newEnd, of: oldBytes.count, newBytes.count) else { return nil }
                    return unsafe TextEdit(
                        offset: start, removed: Array(oldBytes[start..<oldEnd]), inserted: Array(newBytes[start..<newEnd]))
                }
            }
        case (.buffer(let old), .buffer(let new)):
            let (start, end) = TextBuffer.sharedScalarEnds(old, new)
            let (oldEnd, newEnd) = (old.utf8Count - end, new.utf8Count - end)
            step =
                Self.isSmall(start, oldEnd, newEnd, of: old.utf8Count, new.utf8Count)
                ? TextEdit(offset: start, removed: storage.bytes(in: start..<oldEnd), inserted: written.bytes(in: start..<newEnd))
                : nil
        default:
            return nil
        }
        // The splice compared with the text written, byte for byte, by memcmp,
        // and the edit's text that string: the binding's, which the layout
        // it leaves then shares, so the next frame's check of the text
        // answers from its storage.
        guard let step, let lines = lines(after: step) else { return nil }
        return replacing(lines, known: written)
    }

    /// Whether a change of the bytes `start..<oldEnd` of a text `oldCount`
    /// long to `start..<newEnd` of one `newCount` long is less than half of
    /// the longer: a text the app changed, not one it replaced whole.
    private static func isSmall(_ start: Int, _ oldEnd: Int, _ newEnd: Int, of oldCount: Int, _ newCount: Int) -> Bool {
        2 * max(oldEnd - start, newEnd - start) <= max(oldCount, newCount)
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
