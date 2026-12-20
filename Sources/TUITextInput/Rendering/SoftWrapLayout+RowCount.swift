//  🖥️ TUI — A Terminal UI framework for Swift
//  SoftWrapLayout+RowCount.swift
//
//  How many rows a line wraps into, counted without laying it out where its
//  characters are one cell each: what a document's rows are counted by, its
//  lines laid out only as a frame reaches them (`WrappedRows`).
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

extension SoftWrapLayout {
    /// How many rows `characters` wraps into at `width`, as
    /// ``init(_:width:tabWidth:)`` would lay them out.
    ///
    /// A line of ASCII with no tab and no break of a paragraph in it (a
    /// vertical tab, a form feed, a CR) is one cell a character, so its rows
    /// are found by where each must break, looked for back from the end of
    /// its room, with nothing made or kept: its bytes are read once, to find
    /// no tab among them, and its breaks cost a few more. Any other line is
    /// laid out, and only its count kept.
    static func rowCount(of characters: TextCharacters, width: Int, tabWidth: TabWidth) -> Int {
        let counted = unsafe characters.withASCIIBytes { bytes in
            unsafe plainRowCount(of: bytes, budget: budget(ofWidth: width))
        }
        if case let count?? = counted { return count }
        return SoftWrapLayout(characters, width: width, tabWidth: tabWidth).rowCount
    }

    /// The rows `bytes` wraps into, `budget` cells to a row, as
    /// ``rowCount(ofPlain:budget:)`` counts them; `nil` where a byte is a tab
    /// or breaks a paragraph, which only the walk measures.
    private static func plainRowCount(of bytes: UnsafeBufferPointer<UInt8>, budget: Int) -> Int? {
        if unsafe holdsTabOrBreak(bytes) { return nil }
        return unsafe rowCount(ofPlain: bytes, budget: budget)
    }

    /// The rows `bytes` — ASCII, with no tab or paragraph break — wraps into,
    /// `budget` cells to a row: each byte one cell and a space the only place
    /// a row may break, where spaces hang past the budget, `rowBreak`'s rule
    /// for such text.
    ///
    /// A row breaks at the first character that is not a space and starts
    /// `budget` cells or more into it: after the last space before that
    /// character, or at the character itself where the row has none.
    static func rowCount(ofPlain bytes: UnsafeBufferPointer<UInt8>, budget: Int) -> Int {
        let end = bytes.count
        var rows = 1
        var rowStart = 0
        while end - rowStart > budget {
            let room = rowStart + budget
            // The spaces at the room's end hang; the first character after
            // them breaks the row.
            var first = room
            while first < end, unsafe bytes[first] == 0x20 { first += 1 }
            guard first < end else { break }
            if first > room {
                rowStart = first
            } else {
                var space = room - 1
                while space >= rowStart, unsafe bytes[space] != 0x20 { space -= 1 }
                rowStart = space >= rowStart ? space + 1 : room
            }
            rows += 1
        }
        return rows
    }

    /// The cells a row of `width` wraps its text within: one fewer, the
    /// margin, and at least one, of a width at most what 32 bits hold.
    static func budget(ofWidth width: Int) -> Int {
        max(1, min(max(1, width), Int(Int32.max)) - 1)
    }

    /// Whether `bytes` holds a tab, an LF, a VT, an FF or a CR (0x09 to
    /// 0x0D), each looked for by `memchr`: at the C library's speed in a debug
    /// build too, where a loop over every byte of 100 MB of lines took most
    /// of the second their rows took to count.
    private static func holdsTabOrBreak(_ bytes: UnsafeBufferPointer<UInt8>) -> Bool {
        guard let base = bytes.baseAddress else { return false }
        var byte: Int32 = 0x09
        while byte <= 0x0D {
            if unsafe memchr(base, byte, bytes.count) != nil { return true }
            byte += 1
        }
        return false
    }
}
