//  🖥️ TUI — A Terminal UI framework for Swift
//  TextBuffer+Lines.swift
//
//  A `TextBuffer`'s positions and lines: an index from a UTF-8 offset and
//  back, where a line starts, which line holds an index, and a line's range,
//  each found by the counts the tree keeps, in `O(log n)`.
//
//  Created by Wade Tregaskis
//  License: MIT

@_spi(TextBuffer)  // swiftlint:disable:this prefer_self_in_static_references
extension TextBuffer {
    /// The index `offset` UTF-8 bytes from the start, rounded down to the
    /// start of the scalar it falls in. `offset` must lie between 0 and
    /// ``utf8Count``.
    public func index(atUTF8Offset offset: Int) -> Index {
        precondition(offset >= 0 && offset <= utf8Count, "TextBuffer: a UTF-8 offset outside the text")
        return Index(scalarStart(atOrBefore: offset))
    }

    /// How many UTF-8 bytes come before `index`.
    public func utf8Offset(of index: Index) -> Int { offset(of: index) }

    /// Where line `line` starts, counting from 0: `line` must be less than
    /// ``lineCount``.
    public func index(ofLine line: Int) -> Index {
        precondition(line >= 0 && line < lineCount, "TextBuffer: a line outside the text")
        return Index(lineStart(line))
    }

    /// The line that holds `index`, counting from 0. An index between a
    /// line's break and the next line's start, such as between a CR and its
    /// LF, lies in the line before.
    public func line(containing index: Index) -> Int {
        let offset = offset(of: index)
        let (chunk, before) = tree.leaf { $0.bytes > offset }
        let breaks = unsafe chunk.withBytes { bytes in
            unsafe TextBytes.lineBreaks(before: offset - before.bytes, in: bytes)
        }
        return before.lineBreaks + breaks
    }

    /// Line `line`'s text, its break left out: `line` must be less than
    /// ``lineCount``.
    public func lineRange(_ line: Int) -> Range<Index> {
        precondition(line >= 0 && line < lineCount, "TextBuffer: a line outside the text")
        let start = lineStart(line)
        guard line + 1 < lineCount else { return Index(start)..<endIndex }
        let (chunk, before) = tree.leaf { $0.lineBreaks > line }
        let end = unsafe chunk.withBytes { bytes in
            // B-CHUNK-4: a break lies whole in one chunk, so the bytes before
            // its end are this chunk's.
            let end = unsafe TextBytes.end(ofBreak: line + 1 - before.lineBreaks, in: bytes) ?? bytes.count
            let isCRLF = unsafe end >= 2 && bytes[end - 1] == TextBytes.lineFeed
                && bytes[end - 2] == TextBytes.carriageReturn
            return end - (isCRLF ? 2 : 1)
        }
        return Index(start)..<Index(before.bytes + end)
    }

    // MARK: - Offsets

    /// `index`'s offset, rounded down to a scalar's start: an index of
    /// another buffer, or of this one before a change, may fall inside one.
    func offset(of index: Index) -> Int {
        precondition(index.offset >= 0 && index.offset <= utf8Count, "TextBuffer: an index outside the text")
        return scalarStart(atOrBefore: index.offset)
    }

    /// `bounds`' offsets, each rounded down to a scalar's start.
    func offsets(of bounds: some RangeExpression<Index>) -> Range<Int> {
        let range = bounds.relative(to: ScalarIndices(buffer: self))
        return offset(of: range.lowerBound)..<offset(of: range.upperBound)
    }

    /// The start of the scalar the byte at `offset` belongs to.
    func scalarStart(atOrBefore offset: Int) -> Int {
        guard offset < utf8Count else { return offset }
        let (chunk, before) = tree.leaf { $0.bytes > offset }
        // A chunk starts at a scalar, so the search stops inside it.
        var local = offset - before.bytes
        while local > 0, chunk.byte(at: local) & 0xC0 == 0x80 { local -= 1 }
        return before.bytes + local
    }

    /// The byte at `offset`, which lies before the end.
    func byte(at offset: Int) -> UInt8 {
        let (chunk, before) = tree.leaf { $0.bytes > offset }
        return chunk.byte(at: offset - before.bytes)
    }

    /// Where line `line` starts.
    func lineStart(_ line: Int) -> Int {
        guard line > 0 else { return 0 }
        let (chunk, before) = tree.leaf { $0.lineBreaks >= line }
        let end = unsafe chunk.withBytes { bytes in
            unsafe TextBytes.end(ofBreak: line - before.lineBreaks, in: bytes) ?? bytes.count
        }
        return before.bytes + end
    }
}

/// A buffer's scalar boundaries as a collection of its indices: what a
/// `RangeExpression` of indices is resolved against.
struct ScalarIndices: BidirectionalCollection {
    /// The buffer.
    let buffer: TextBuffer

    var startIndex: TextBuffer.Index { buffer.startIndex }

    var endIndex: TextBuffer.Index { buffer.endIndex }

    subscript(position: TextBuffer.Index) -> TextBuffer.Index { position }

    func index(after index: TextBuffer.Index) -> TextBuffer.Index {
        // From the scalar's start: an index made for another text, or before a
        // change, can be inside one, whose byte there is no scalar's first.
        let start = buffer.scalarStart(atOrBefore: index.offset)
        let lead = buffer.byte(at: start)
        let length = lead < 0x80 ? 1 : lead < 0xE0 ? 2 : lead < 0xF0 ? 3 : 4
        return TextBuffer.Index(start + length)
    }

    func index(before index: TextBuffer.Index) -> TextBuffer.Index {
        TextBuffer.Index(buffer.scalarStart(atOrBefore: index.offset - 1))
    }
}
