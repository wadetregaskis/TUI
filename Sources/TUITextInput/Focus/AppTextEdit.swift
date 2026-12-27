//  🖥️ TUI — A Terminal UI framework for Swift
//  AppTextEdit.swift
//
//  An edit the app made to the text bound to a field or an editor, found from
//  the text before and after it, and how the control's selection moves
//  through it, as NSTextView moves its own (owner ruling O-28 (a),
//  2026-11-22).
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// Measured on macOS 15.8: `Tools/SwiftUIProbes/SELECTION-REPLACE/`,
// Parts 1 and 1b; owner ruling O-28 (a), 2026-11-22. Compared as bytes per the
// owner's ruling of 2026-11-22: no collections of `Character` for a document.
/// An edit the app made to a text control's bound text — a log line appended,
/// another user's change synced in, a reformat — found from the text before
/// and the text after, and where the control's selection goes through it.
///
/// The selection moves as an `NSTextView`'s does when its text storage is
/// edited (measured on macOS 15.8):
/// - an edit wholly before the selection shifts it, an insertion at its start
///   or at a caret included;
/// - an edit wholly after it leaves it, an insertion at a selection's end
///   included;
/// - an edit that touches it collapses it to a caret at the end of the text
///   put in: one inside it, across either end, over all of it, or starting at
///   a caret;
/// - so a text replaced whole leaves a caret at the end of the new text.
///
/// A binding hands over only the text after, so the edit is what lies between
/// the two texts' common start and common end. A text that shares a start or
/// an end with the one before is taken as edited between them, as a
/// `replaceCharacters` of the middle would be. Compared as bytes, never as
/// `Character`s, by the scan an undo step records its edit with
/// (``TextEdit/sharedEnds(_:_:)``).
struct AppTextEdit: Equatable {
    /// The edit as the bytes it changed, placed as far towards the text's end
    /// as the two texts allow: the bytes `start..<oldEnd` of the text before
    /// gave way to `start..<newEnd`.
    let change: EditorMarkEdit

    /// The leftmost start the same edit could have: an insertion or a deletion
    /// next to bytes like its own ("aa" to "aaa") could have been made
    /// anywhere from here to ``change``'s start, and is placed among them to
    /// leave the selection be where one does (``carry(_:)``). ``change``'s
    /// start where the edit replaced something.
    let earliestStart: Int

    /// The edit that turns `old` into `new`, or `nil` where they are the same
    /// bytes.
    init?(from old: String, to new: String) {
        var old = old
        var new = new
        let found = old.withUTF8 { oldBytes in
            new.withUTF8 { newBytes in unsafe Self.edit(oldBytes, newBytes) }
        }
        guard let found else { return nil }
        self = found.aligned(old: CharacterEdges(old), new: CharacterEdges(new))
    }

    /// The edit that turns `old` into `new`, two of an editor's texts, or
    /// `nil` where they are the same bytes.
    init?(from old: EditorStorage, to new: EditorStorage) {
        switch (old, new) {
        case (.buffer(let old), .buffer(let new)): self.init(from: old, to: new)
        default: self.init(from: old.string, to: new.string)
        }
    }

    /// The edit that turns `old` into `new`, two buffers, or `nil` where they
    /// are the same bytes: found by the subtrees the two share
    /// (``TextBuffer/sharedEnds(_:_:)``), not by reading them.
    init?(from old: TextBuffer, to new: TextBuffer) {
        let (start, end) = TextBuffer.sharedEnds(old, new)
        let (oldEnd, newEnd) = (old.utf8Count - end, new.utf8Count - end)
        guard start < oldEnd || start < newEnd else { return nil }
        var earliest = start
        // As ``edit(_:_:)`` slides an insertion or a deletion left.
        if start == oldEnd || start == newEnd {
            var shared = end
            let shorter = min(old.utf8Count, new.utf8Count)
            while shared < shorter, old.byte(at: old.utf8Count - 1 - shared) == new.byte(at: new.utf8Count - 1 - shared) {
                shared += 1
            }
            earliest = shorter - shared
        }
        let found = Self(change: EditorMarkEdit(start: start, oldEnd: oldEnd, newEnd: newEnd), earliestStart: earliest)
        self = found.aligned(old: CharacterEdges(old), new: CharacterEdges(new))
    }

    /// This edit with its UTF-8 byte bounds rounded outward to valid
    /// `Character` (grapheme cluster) boundaries in both `old` and `new`, so
    /// callers never split a multi-byte scalar or combining sequence.
    ///
    /// The two ends move out by the same number of bytes, so they still name
    /// one place in the tail the texts share and the edit's change in length
    /// is the texts': rounded each by itself, an end inside a character of one
    /// text only (the LF of a CRLF, where the other text has a lone LF) moved
    /// alone, and everything carried past the edit landed a byte off.
    private func aligned(old: CharacterEdges, new: CharacterEdges) -> Self {
        let start = min(old.roundDown(change.start), new.roundDown(change.start))
        let earliest = min(start, min(old.roundDown(earliestStart), new.roundDown(earliestStart)))
        var (oldEnd, newEnd) = (change.oldEnd, change.newEnd)
        while true {
            // How far each end is from the next edge of a character in its
            // own text: nothing at the texts' ends, which the two reach
            // together.
            let step = max(old.roundUp(oldEnd) - oldEnd, new.roundUp(newEnd) - newEnd)
            guard step > 0 else { break }
            oldEnd += step
            newEnd += step
        }
        return Self(
            change: EditorMarkEdit(start: start, oldEnd: max(start, oldEnd), newEnd: max(start, newEnd)),
            earliestStart: earliest)
    }

    init(change: EditorMarkEdit, earliestStart: Int) {
        self.change = change
        self.earliestStart = earliestStart
    }

    /// The edit between `old` and `new`, or `nil` where they are the same.
    private static func edit(_ old: UnsafeBufferPointer<UInt8>, _ new: UnsafeBufferPointer<UInt8>) -> Self? {
        let (start, end) = unsafe TextEdit.sharedEnds(old, new)
        let oldEnd = old.count - end
        let newEnd = new.count - end
        guard start < oldEnd || start < newEnd else { return nil }
        var earliest = start
        // An insertion or a deletion (one side empty) may slide left while the
        // bytes it leaves behind match from the end too.
        if start == oldEnd || start == newEnd {
            var shared = end
            let shorter = min(old.count, new.count)
            while shared < shorter, unsafe old[old.count - 1 - shared] == new[new.count - 1 - shared] { shared += 1 }
            earliest = shorter - shared
        }
        return Self(change: EditorMarkEdit(start: start, oldEnd: oldEnd, newEnd: newEnd), earliestStart: earliest)
    }

    /// Where a selection goes through the edit.
    enum Carried: Equatable {
        /// To these bytes of the new text: shifted or left as it was. Empty
        /// for a caret.
        case moved(Range<Int>)
        /// To a caret at this byte of the new text: the end of what the edit
        /// put in.
        case collapsed(Int)
    }

    /// Where `selection`, bytes of the text before (empty for a caret), goes:
    /// moved where the edit leaves it be, else collapsed. The edit is placed,
    /// among the places it could equally have been made (``earliestStart``),
    /// as far towards the end as leaves the selection be, if any does.
    func carry(_ selection: Range<Int>) -> Carried {
        placed(around: selection).carry(selection)
    }

    /// The edit placed for `selection` (``carry(_:)``), every other holder of
    /// offsets moved by the same placement.
    func placed(around selection: Range<Int>) -> Placed {
        let rightmost = Placed(change: change)
        guard earliestStart < change.start, case .collapsed = rightmost.carry(selection) else { return rightmost }
        // Wholly before it, as far right as that can be.
        let removed = change.oldEnd - change.start
        let start = min(change.start, selection.lowerBound - removed)
        guard start >= earliestStart else { return rightmost }
        let shift = change.start - start
        return Placed(
            change: EditorMarkEdit(start: start, oldEnd: change.oldEnd - shift, newEnd: change.newEnd - shift))
    }

    /// The edit at one of the places it could have been made.
    struct Placed: Equatable {
        let change: EditorMarkEdit

        /// How far the bytes after the edit moved.
        var delta: Int { change.newEnd - change.oldEnd }

        /// Where `selection` goes through this edit (``AppTextEdit``'s rules).
        func carry(_ selection: Range<Int>) -> Carried {
            if change.oldEnd <= selection.lowerBound {
                return .moved((selection.lowerBound + delta)..<(selection.upperBound + delta))
            }
            if change.start > selection.upperBound || (change.start == selection.upperBound && !selection.isEmpty) {
                return .moved(selection)
            }
            return .collapsed(change.newEnd)
        }
    }
}

/// Where a text's characters start, for rounding an edit's bounds to them
/// (``AppTextEdit``): a `String`'s, or a buffer's, read a line at a time.
private struct CharacterEdges {
    /// The start of the character the byte at an offset is in.
    let roundDown: (Int) -> Int
    /// The first character's start at or after an offset.
    let roundUp: (Int) -> Int

    init(_ string: String) {
        let total = string.utf8.count
        roundDown = { offset in
            guard offset > 0 else { return 0 }
            guard offset < total else { return total }
            let index = string.utf8.index(string.startIndex, offsetBy: offset)
            let aligned = string.index(before: string.index(after: index))
            return string.utf8.distance(from: string.startIndex, to: aligned)
        }
        roundUp = { offset in
            guard offset > 0 else { return 0 }
            guard offset < total else { return total }
            let index = string.utf8.index(string.startIndex, offsetBy: offset)
            let down = string.index(before: string.index(after: index))
            if down == index { return offset }
            return string.utf8.distance(from: string.startIndex, to: string.index(after: down))
        }
    }

    /// A buffer's, each found in the few characters about the offset, copied
    /// out: a buffer knows no characters.
    init(_ buffer: TextBuffer) {
        let total = buffer.utf8Count
        roundDown = { offset in
            guard offset > 0 else { return 0 }
            guard offset < total else { return total }
            let around = buffer.characters(around: offset)
            return around.start + Self(around.text).roundDown(offset - around.start)
        }
        roundUp = { offset in
            guard offset > 0 else { return 0 }
            guard offset < total else { return total }
            let around = buffer.characters(around: offset)
            return around.start + Self(around.text).roundUp(offset - around.start)
        }
    }
}
