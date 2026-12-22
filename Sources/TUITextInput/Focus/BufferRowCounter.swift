//  🖥️ TUI — A Terminal UI framework for Swift
//  BufferRowCounter.swift
//
//  How many rows each of a `TextBuffer`'s lines wraps into, counted from its
//  chunks' bytes, a chunk at a time: what `RowCounts` counts a buffer's lines
//  by, as it counts a `String`'s from its bytes.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

/// Counts the rows of a ``TextBuffer``'s lines at one width, from its chunks'
/// bytes: a line of ASCII with no tab, vertical tab or form feed in it is told
/// without laying it out, and one no longer than a row without reading it
/// again. Any other line is counted from its characters
/// (``SoftWrapLayout/rowCount(of:width:tabWidth:)``), and only a line that
/// lies across chunks is copied.
struct BufferRowCounter {
    /// The cells a row may draw on, and how far a tab reaches.
    let width: Int
    let tabWidth: TabWidth
    /// The cells a row's text is wrapped within.
    private let budget: Int

    init(width: Int, tabWidth: TabWidth) {
        self.width = width
        self.tabWidth = tabWidth
        budget = SoftWrapLayout.budget(ofWidth: width)
    }

    /// The rows each of `buffer`'s lines `lines` wraps into, in order.
    func rows(ofLines lines: Range<Int>, in buffer: TextBuffer) -> [UInt32] {
        var rows: [UInt32] = []
        guard !lines.isEmpty else { return rows }
        rows.reserveCapacity(lines.count)
        // The start of a line that ends in a chunk after it.
        var carried: [UInt8] = []
        let start = buffer.lineStart(lines.lowerBound)
        var cursor = SummedTree<TextChunk>.LeafCursor(root: buffer.tree.root, at: start)
        while rows.count < lines.count, let (chunk, chunkStart) = cursor.next() {
            unsafe chunk.withBytes { (bytes: UnsafeRawBufferPointer) in
                let part = unsafe UnsafeRawBufferPointer(rebasing: bytes[max(0, start - chunkStart)...])
                unsafe count(
                    part, isPlain: chunk.summary.nonASCII == 0 && !Self.holdsTabOrFeed(part),
                    holdsReturn: chunk.summary.carriageReturns > 0, upTo: lines.count, carrying: &carried, into: &rows)
            }
        }
        // The text's last line, which no break ends.
        if rows.count < lines.count {
            rows.append(unsafe carried.withUnsafeBytes { unsafe self.rows(of: $0, isPlain: false) })
        }
        return rows
    }

    /// Appends to `rows` the rows of each line that ends in `bytes`, a
    /// chunk's from a line's start or a line's middle, until there are
    /// `wanted`; `carried` is what the chunks before hold of the first line,
    /// and is left holding what this one does of the last.
    private func count(
        _ bytes: UnsafeRawBufferPointer, isPlain: Bool, holdsReturn: Bool, upTo wanted: Int,
        carrying carried: inout [UInt8], into rows: inout [UInt32]
    ) {
        var offset = 0
        while rows.count < wanted {
            guard let line = unsafe Self.line(from: offset, in: bytes, holdsReturn: holdsReturn) else {
                unsafe carried += bytes[offset...]
                return
            }
            let part = unsafe UnsafeRawBufferPointer(rebasing: bytes[offset..<line.end])
            if carried.isEmpty {
                rows.append(unsafe self.rows(of: part, isPlain: isPlain))
            } else {
                unsafe carried += part
                rows.append(unsafe carried.withUnsafeBytes { unsafe self.rows(of: $0, isPlain: false) })
                carried.removeAll(keepingCapacity: true)
            }
            offset = line.next
        }
    }

    /// The rows a line of `bytes`, its break left out, wraps into. `isPlain`
    /// where it is known to be ASCII with no tab or feed in it.
    private func rows(of bytes: UnsafeRawBufferPointer, isPlain: Bool) -> UInt32 {
        if unsafe isPlain || Self.isPrintableASCII(bytes) {
            if bytes.count <= budget { return 1 }
            return UInt32(clamping: unsafe SoftWrapLayout.rowCount(ofPlain: bytes.assumingMemoryBound(to: UInt8.self), budget: budget))
        }
        // Whole scalars of a buffer's own bytes: valid UTF-8.
        // swiftlint:disable:next optional_data_string_conversion
        let line = TextCharacters(unsafe String(decoding: bytes, as: UTF8.self))
        return UInt32(clamping: SoftWrapLayout.rowCount(of: line, width: width, tabWidth: tabWidth))
    }

    /// Where the line at `offset` in `bytes` ends and the next starts, or
    /// `nil` where no break ends it there.
    private static func line(
        from offset: Int, in bytes: UnsafeRawBufferPointer, holdsReturn: Bool
    ) -> (end: Int, next: Int)? {
        let feed = unsafe index(of: TextBytes.lineFeed, from: offset, to: bytes.count, in: bytes)
        if holdsReturn {
            // B-CHUNK-4: a CRLF lies whole in one chunk, so a CR at its end is
            // a lone one.
            let end = feed ?? bytes.count
            if let mark = unsafe index(of: TextBytes.carriageReturn, from: offset, to: end, in: bytes) {
                return (mark, mark + 1 == feed ? mark + 2 : mark + 1)
            }
        }
        return feed.map { ($0, $0 + 1) }
    }

    /// The offset of the first `byte` in `bytes` from `start` to `end`.
    private static func index(of byte: UInt8, from start: Int, to end: Int, in bytes: UnsafeRawBufferPointer) -> Int? {
        guard start < end, let base = bytes.baseAddress,
            let found = unsafe memchr(base + start, Int32(byte), end - start)
        else { return nil }
        return unsafe base.distance(to: UnsafeRawPointer(found))
    }

    /// Whether `bytes` holds a tab, a vertical tab or a form feed.
    private static func holdsTabOrFeed(_ bytes: UnsafeRawBufferPointer) -> Bool {
        guard let base = bytes.baseAddress else { return false }
        return unsafe memchr(base, 0x09, bytes.count) != nil || memchr(base, 0x0B, bytes.count) != nil
            || memchr(base, 0x0C, bytes.count) != nil
    }

    /// Whether `bytes` are all ASCII from a space up: eight at a time.
    private static func isPrintableASCII(_ bytes: UnsafeRawBufferPointer) -> Bool {
        let count = bytes.count
        var offset = 0
        while offset + 8 <= count {
            let word = unsafe bytes.loadUnaligned(fromByteOffset: offset, as: UInt64.self)
            // A byte below a space borrows, which sets its top bit, or a
            // higher byte's: either way one is set.
            guard ((word &- 0x2020_2020_2020_2020) | word) & 0x8080_8080_8080_8080 == 0 else { return false }
            offset += 8
        }
        while offset < count {
            guard unsafe bytes[offset] >= 0x20 && bytes[offset] < 0x80 else { return false }
            offset += 1
        }
        return true
    }
}
