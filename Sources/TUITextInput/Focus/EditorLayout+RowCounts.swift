//  🖥️ TUI — A Terminal UI framework for Swift
//  EditorLayout+RowCounts.swift
//
//  Where each of a document's lines starts among its rows at a width, counted
//  from the text's bytes and the layout's starts, without reading a line that
//  fits its row: what a new width costs a large document.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

extension EditorLayout {
    /// The first row of each line wrapped at `width`, and one past the last
    /// row at the end, as ``WrappedRows/init(lines:width:tabWidth:)`` counts
    /// them.
    ///
    /// Read from the text's bytes and the lines' starts in bytes and in
    /// characters, not from each line's characters: a line whose bytes are
    /// as many as its characters is ASCII, one that holds no tab, vertical
    /// tab or form feed is one cell a character (`memchr` finds the few that
    /// do, through the whole text, once each), and such a line no longer than
    /// a row is one row, told without its bytes; a longer one is counted from
    /// its bytes in the text. Any other line is counted from its characters.
    /// Reading each line's characters to count its rows took 0.5 s of
    /// 100 MB of Markdown's first frame, once for each of its two widths, in a
    /// debug build.
    func rowStarts(width: Int, tabWidth: TabWidth) -> [Int] {
        // The starts are the lines' own, or the lines are counted one by one.
        guard lineStarts.count == lines.count, characterStarts.count == lines.count else {
            return WrappedRows.rowStarts(of: lines, width: width, tabWidth: tabWidth)
        }
        var source = text
        source.makeContiguousUTF8()
        return source.utf8.withContiguousStorageIfAvailable { unsafe rowStarts(in: $0, width: width, tabWidth: tabWidth) }
            ?? WrappedRows.rowStarts(of: lines, width: width, tabWidth: tabWidth)
    }

    /// ``rowStarts(width:tabWidth:)`` of the text's bytes, `bytes`.
    private func rowStarts(in bytes: UnsafeBufferPointer<UInt8>, width: Int, tabWidth: TabWidth) -> [Int] {
        let count = lines.count
        let total = bytes.count
        let budget = SoftWrapLayout.budget(ofWidth: width)
        /// The offset of the first `byte` from `start` on, or the text's end.
        func next(_ byte: UInt8, from start: Int) -> Int {
            guard start < total, let base = bytes.baseAddress,
                let found = unsafe memchr(base + start, Int32(byte), total - start)
            else { return total }
            return unsafe UnsafeRawPointer(base).distance(to: UnsafeRawPointer(found))
        }
        // The next tab, vertical tab and form feed: never before the line
        // being counted.
        var (tab, verticalTab, formFeed) = (next(0x09, from: 0), next(0x0B, from: 0), next(0x0C, from: 0))
        var starts: [Int] = [0]
        starts.reserveCapacity(count + 1)
        var rows = 0
        var line = 0
        while line < count {
            let start = lineStarts[line]
            let nextStart = line + 1 < count ? lineStarts[line + 1] : total
            var end = nextStart
            let characters: Int
            if line + 1 < count {
                end -= unsafe Self.breakLength(endingAt: nextStart, from: start, in: bytes)
                characters = characterStarts[line + 1] - characterStarts[line] - 1
            } else {
                characters = lines[line].count
            }
            if end - start == characters, tab >= end, verticalTab >= end, formFeed >= end {
                if characters <= budget {
                    rows += 1
                } else {
                    rows += unsafe SoftWrapLayout.rowCount(
                        ofPlain: UnsafeBufferPointer(rebasing: bytes[start..<end]), budget: budget)
                }
            } else {
                rows += SoftWrapLayout.rowCount(of: lines[line], width: width, tabWidth: tabWidth)
            }
            starts.append(rows)
            if tab < nextStart { tab = next(0x09, from: nextStart) }
            if verticalTab < nextStart { verticalTab = next(0x0B, from: nextStart) }
            if formFeed < nextStart { formFeed = next(0x0C, from: nextStart) }
            line += 1
        }
        return starts
    }

    /// The bytes of the line break that ends at `end`, in a line that starts
    /// at `start`: a CRLF's two, or a lone CR's or LF's one.
    private static func breakLength(endingAt end: Int, from start: Int, in bytes: UnsafeBufferPointer<UInt8>) -> Int {
        guard end - 2 >= start, unsafe bytes[end - 1] == 0x0A else { return 1 }
        return unsafe bytes[end - 2] == 0x0D ? 2 : 1
    }
}
