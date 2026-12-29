//  🖥️ TUI — A Terminal UI framework for Swift
//  TextWrapping+Bytes.swift
//
//  The wrap by a text's bytes: what every wrap at a width goes through. A
//  paragraph whose every character is one scalar and one cell is wrapped here,
//  and the others by the character, each paragraph on its own.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

extension TextWrapping {
    /// Wraps `text` at `width`, above 0, stopping as soon as `lineLimit` lines
    /// are known, where there is a limit.
    ///
    /// A paragraph at a time, by its bytes while each character is one cell
    /// (``cellLength(at:in:)``), which gives the lines
    /// ``wrapParagraph(_:width:firstLineWidth:)`` gives. At the first character
    /// that is not (a tab, an escape sequence, a combining mark, a wide
    /// character), that paragraph is wrapped again by the character, and the
    /// bytes go on after it: a paragraph wraps alone, whatever is around it,
    /// and a line break never joins the characters beside it.
    ///
    /// - Returns: The lines, and whether it stopped with text left.
    static func wrapByBytes(
        _ text: String, width: Int, lineLimit: Int?
    ) -> (wrapped: Wrapped, stoppedEarly: Bool) {
        var text = text
        var state = ByteWrapState(width: width, lineLimit: lineLimit)
        while true {
            switch text.withUTF8({ bytes in unsafe wrapParagraphs(&state, bytes: bytes) }) {
            case .finished:
                return (state.wrapped, false)
            case .hitLimit:
                return (state.wrapped, true)
            case .needsCharacters(let paragraph):
                let lower = text.utf8.index(text.utf8.startIndex, offsetBy: paragraph.lowerBound)
                let characters = text[lower..<text.utf8.index(lower, offsetBy: paragraph.count)]
                let result =
                    if let lineLimit {
                        wrapParagraphBounded(characters, width: width, lineLimit: lineLimit - state.lines.count)
                    } else {
                        (wrapped: wrapParagraph(String(characters), width: width), stoppedEarly: false)
                    }
                state.append(result.wrapped)
                if result.stoppedEarly { return (state.wrapped, true) }
                (state.cursor, state.isAtBreak) = (paragraph.upperBound, true)
            }
        }
    }

    private enum ByteWrapOutcome {
        /// The text is wrapped to its end.
        case finished
        /// The line limit is reached.
        case hitLimit
        /// The paragraph of these bytes holds a character that is not one cell.
        case needsCharacters(Range<Int>)
    }

    private struct ByteWrapState {
        let width: Int
        let lineLimit: Int?
        var cursor = 0
        /// Whether ``cursor`` is at the end of a paragraph already wrapped.
        var isAtBreak = false
        var lines: [String] = []
        var widths: [Int] = []
        var brokeAWord = false

        init(width: Int, lineLimit: Int?) {
            self.width = width
            self.lineLimit = lineLimit
        }

        var wrapped: Wrapped { Wrapped(lines: lines, widths: widths, brokeAWord: brokeAWord) }

        var isAtLimit: Bool { lineLimit.map { lines.count >= $0 } ?? false }

        mutating func append(_ paragraph: Wrapped) {
            lines += paragraph.lines
            widths += paragraph.widths
            brokeAWord = brokeAWord || paragraph.brokeAWord
        }

        /// Adds the line of the bytes `start..<end`, `cells` cells wide, after
        /// the indent still to be written, and answers whether to go on.
        @inline(__always)
        mutating func emit(
            _ start: Int, _ end: Int, cells: Int, from bytes: UnsafeBufferPointer<UInt8>, pendingIndent: inout Int
        ) -> Bool {
            // swiftlint:disable:next optional_data_string_conversion - whole characters of a String's own bytes
            let piece = unsafe String(decoding: UnsafeBufferPointer(rebasing: bytes[start..<end]), as: UTF8.self)
            if pendingIndent > 0 {
                lines.append(String.spaces(pendingIndent) + piece)
                widths.append(pendingIndent + cells)
                pendingIndent = 0
            } else {
                lines.append(piece)
                widths.append(cells)
            }
            return !isAtLimit
        }
    }

    /// Wraps paragraphs from `state`'s cursor on, to the text's end, the limit
    /// or a paragraph that needs its characters, whose lines are taken back.
    private static func wrapParagraphs(
        _ state: inout ByteWrapState, bytes: UnsafeBufferPointer<UInt8>
    ) -> ByteWrapOutcome {
        while true {
            if state.isAtBreak {
                guard state.cursor < bytes.count else { return .finished }
                let isCRLF = unsafe bytes[state.cursor] == 0x0D && state.cursor + 1 < bytes.count
                    && bytes[state.cursor + 1] == 0x0A
                state.cursor += isCRLF ? 2 : 1
                state.isAtBreak = false
                if state.isAtLimit { return .hitLimit }
            }
            let (start, lineCount, brokeAWord) = (state.cursor, state.lines.count, state.brokeAWord)
            switch unsafe wrapParagraph(&state, bytes: bytes) {
            case .finished:
                state.isAtBreak = true
            case .hitLimit where unsafe !mayHoldWideCharacter(from: state.cursor, in: bytes):
                return .hitLimit
            case .hitLimit, .needsCharacters:
                // A wide character past the limit has the whole paragraph
                // broken another way, its first lines too.
                state.lines.removeSubrange(lineCount...)
                state.widths.removeSubrange(lineCount...)
                state.brokeAWord = brokeAWord
                var end = state.cursor
                while end < bytes.count, unsafe bytes[end] != 0x0A && bytes[end] != 0x0D { end += 1 }
                return .needsCharacters(start..<end)
            }
        }
    }

    private struct ByteParagraphState {
        var pendingIndent: Int
        var emitted = false
        var budget: Int
        var lineStart = 0
        var lineEnd = 0
        var currentWidth = 0
        var hasLine = false
    }

    private enum ByteParagraphOutcome {
        case finished
        case hitLimit
        case needsCharacters
    }

    /// The bytes of the character at `offset`, where it is one of those that
    /// are always one scalar, whatever follows it, and one cell, on every
    /// host: the accented letters of Latin, Greek and Cyrillic, and the
    /// punctuation of prose (dashes, curly quotes, an ellipsis, a bullet).
    /// `nil` for any other. ASCII is the caller's.
    ///
    /// Each range lies in `Character.isStandaloneClusterScalar(_:)`'s, and
    /// below the arrows, the first of the glyphs some hosts draw wider.
    @inline(__always)
    private static func cellLength(at offset: Int, in bytes: UnsafeBufferPointer<UInt8>) -> Int? {
        // A String's bytes: a lead byte is followed by all of its scalar.
        let lead = unsafe UInt32(bytes[offset])
        if lead >= 0xC2, lead <= 0xDF {
            let value = unsafe (lead & 0x1F) << 6 | UInt32(bytes[offset + 1]) & 0x3F
            return isOneCell(value) ? 2 : nil
        }
        guard lead == 0xE2 else { return nil }
        let value = unsafe (lead & 0x0F) << 12 | (UInt32(bytes[offset + 1]) & 0x3F) << 6 | UInt32(bytes[offset + 2]) & 0x3F
        return isOneCell(value) ? 3 : nil
    }

    /// Whether the scalar `value`, not ASCII, is one of ``cellLength(at:in:)``'s.
    static func isOneCell(_ value: UInt32) -> Bool {
        switch value {
        case 0x00A0...0x02AF, 0x0370...0x0482, 0x2010...0x2027, 0x2030...0x205E: true
        default: false
        }
    }

    private static func wrapParagraph(
        _ state: inout ByteWrapState, bytes: UnsafeBufferPointer<UInt8>
    ) -> ByteParagraphOutcome {
        let count = bytes.count
        var indent = 0
        while state.cursor < count, unsafe bytes[state.cursor] == 0x20 {
            indent += 1
            state.cursor += 1
        }

        var para = ByteParagraphState(
            pendingIndent: indent,
            budget: indent > 0 ? max(1, state.width - indent) : state.width)
        var atParagraphEnd = false

        while !atParagraphEnd {
            let wordStart = state.cursor
            guard let extraBytes = unsafe passWord(&state.cursor, in: bytes) else { return .needsCharacters }
            let wordEnd = state.cursor
            let cells = wordEnd - wordStart - extraBytes
            if state.cursor < count, unsafe bytes[state.cursor] == 0x20 {
                state.cursor += 1
            } else {
                atParagraphEnd = true
            }

            if para.hasLine {
                if para.currentWidth + 1 + cells <= para.budget {
                    para.lineEnd = wordEnd
                    para.currentWidth += 1 + cells
                    continue
                }
                para.emitted = true
                guard unsafe state.emit(
                    para.lineStart, para.lineEnd, cells: para.currentWidth, from: bytes,
                    pendingIndent: &para.pendingIndent
                ) else {
                    return .hitLimit
                }
                para.hasLine = false
                para.budget = state.width
            }

            if cells > para.budget, cells > 1 {
                guard unsafe emitOverlongWord(
                    &state, bytes: bytes, para: &para, word: wordStart..<wordEnd, cells: cells
                ) else { return .hitLimit }
            } else if cells > 0 {
                para.lineStart = wordStart
                para.lineEnd = wordEnd
                para.currentWidth = cells
                para.hasLine = true
            }
        }

        if para.hasLine {
            _ = unsafe state.emit(
                para.lineStart, para.lineEnd, cells: para.currentWidth, from: bytes, pendingIndent: &para.pendingIndent)
        } else if !para.emitted {
            _ = unsafe state.emit(state.cursor, state.cursor, cells: 0, from: bytes, pendingIndent: &para.pendingIndent)
        }
        return .finished
    }

    /// Moves `cursor` past the word it is at, to the space or the break after
    /// it: the word's bytes past one a character, or `nil` at a character that
    /// is not one cell.
    @inline(__always)
    private static func passWord(_ cursor: inout Int, in bytes: UnsafeBufferPointer<UInt8>) -> Int? {
        var extraBytes = 0
        while cursor < bytes.count {
            let byte = unsafe bytes[cursor]
            if byte == 0x20 || byte == 0x0A || byte == 0x0D { break }
            if byte > 0x20, byte <= 0x7E {
                cursor += 1
            } else {
                guard let length = unsafe cellLength(at: cursor, in: bytes) else { return nil }
                cursor += length
                extraBytes += length - 1
            }
        }
        // The character after the space is asked now, before the word is
        // placed, which may end the wrap: a combining mark there makes the
        // space no space, but a part of the word.
        let next = cursor + 1
        if next < bytes.count, unsafe bytes[cursor] == 0x20 && bytes[next] >= 0x80, unsafe cellLength(at: next, in: bytes) == nil {
            return nil
        }
        return extraBytes
    }

    /// Breaks `word`, wider than the line, between its characters, its last
    /// piece left as the line the next word may join: whether to go on.
    @inline(__always)
    private static func emitOverlongWord(
        _ state: inout ByteWrapState,
        bytes: UnsafeBufferPointer<UInt8>,
        para: inout ByteParagraphState,
        word: Range<Int>,
        cells: Int
    ) -> Bool {
        var start = word.lowerBound
        var remaining = cells
        while remaining > para.budget {
            var end = start + para.budget
            if remaining != word.upperBound - start {
                // Not all ASCII: on by the character, a lead byte and the
                // continuation bytes after it.
                end = start
                for _ in 0..<para.budget {
                    end += 1
                    while unsafe bytes[end] & 0xC0 == 0x80 { end += 1 }
                }
            }
            state.brokeAWord = true
            para.emitted = true
            guard unsafe state.emit(
                start, end, cells: para.budget, from: bytes, pendingIndent: &para.pendingIndent
            ) else {
                return false
            }
            remaining -= para.budget
            start = end
            para.budget = state.width
        }
        para.lineStart = start
        para.lineEnd = word.upperBound
        para.currentWidth = remaining
        para.hasLine = true
        return true
    }
}
