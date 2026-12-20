//  🖥️ TUI — A Terminal UI framework for Swift
//  TextEdit+TextBuffer.swift
//
//  An undo step's edit of a buffer (B-CHUNK-6): found between two versions by
//  the subtrees they share, and undone and redone as an edit of the chunks
//  it reaches, so a step costs its own bytes and a path, not the document.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

extension TextEdit {
    /// The edit that turns `before` into `after`: what lies between their
    /// common start and common end, found by the subtrees the two share
    /// (``TextBuffer/sharedScalarEnds(_:_:)``), its bytes whole scalars.
    init(from before: TextBuffer, to after: TextBuffer) {
        let (start, end) = TextBuffer.sharedScalarEnds(before, after)
        self.init(
            offset: start, removed: EditorStorage.buffer(before).bytes(in: start..<(before.utf8Count - end)),
            inserted: EditorStorage.buffer(after).bytes(in: start..<(after.utf8Count - end)))
    }

    /// `after` with the edit taken back, or `nil` where it does not hold the
    /// inserted bytes at the edit's place.
    func reverted(_ after: TextBuffer) -> TextBuffer? {
        Self.splice(after, at: offset, expecting: inserted, putting: removed)
    }

    /// `before` with the edit made again, or `nil` where it is not the text
    /// the edit was made to.
    func applied(_ before: TextBuffer) -> TextBuffer? {
        Self.splice(before, at: offset, expecting: removed, putting: inserted)
    }

    /// `text` with `expecting`, the bytes at `offset`, given way to `putting`,
    /// or `nil` where `text` does not hold `expecting` there, or the bytes it
    /// would leave are not UTF-8.
    ///
    /// A buffer is changed a scalar at a time, so an edit that starts or ends
    /// inside one (an "é" made an "è" changes its last byte alone, as a
    /// `String`'s step can) is widened to the scalars it reaches, their other
    /// bytes put back as they were.
    private static func splice(_ text: TextBuffer, at offset: Int, expecting: [UInt8], putting: [UInt8]) -> TextBuffer? {
        let end = offset + expecting.count
        guard offset >= 0, end <= text.utf8Count else { return nil }
        let storage = EditorStorage.buffer(text)
        guard storage.bytes(in: offset..<end) == expecting else { return nil }
        let lower = text.scalarStart(atOrBefore: offset)
        var upper = end
        while upper < text.utf8Count, text.byte(at: upper) & 0xC0 == 0x80 { upper += 1 }
        var bytes = storage.bytes(in: lower..<offset)
        bytes += putting
        storage.appendBytes(in: end..<upper, to: &bytes)
        guard let string = String(validating: bytes, as: UTF8.self) else { return nil }
        var spliced = text
        spliced.replaceSubrange(TextBuffer.Index(lower)..<TextBuffer.Index(upper), with: string)
        return spliced
    }
}
