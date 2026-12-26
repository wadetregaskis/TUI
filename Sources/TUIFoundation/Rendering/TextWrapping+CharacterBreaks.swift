//  🖥️ TUI — A Terminal UI framework for Swift
//  TextWrapping+CharacterBreaks.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

extension TextWrapping {
    /// A word no line can hold, broken between its characters: as much as
    /// fits `firstBudget`, then pieces of `width`. SwiftUI's `Text` does the
    /// same, where Core Text's word wrapping falls back to characters for a
    /// word longer than the line; cutting it at the edge lost the rest of the
    /// word with rows to spare.
    ///
    /// Characters, not scalars, so a combining mark stays with its letter.
    /// `nil` when there is nothing to break — a single character — or when
    /// the word holds an escape sequence, which a character walk would split;
    /// the word is then placed whole, as before, and the caller truncates it.
    static func brokenAtCharacters(
        _ word: String, firstBudget: Int, width: Int, lineLimit: Int? = nil
    ) -> Wrapped? {
        guard !word.isEmpty, word.index(after: word.startIndex) < word.endIndex,
            !word.utf8.contains(0x1B)
        else { return nil }
        var lines: [String] = []
        var piece = ""
        var pieceWidth = 0
        var budget = firstBudget
        for character in word {
            let characterWidth = character.terminalWidth
            if !piece.isEmpty, pieceWidth + characterWidth > budget {
                lines.append(piece)
                if let lineLimit, lines.count >= lineLimit {
                    return Wrapped(lines: lines, widths: lines.map(\.strippedLength))
                }
                piece = ""
                pieceWidth = 0
                budget = width
            }
            piece.append(character)
            pieceWidth += characterWidth
        }
        lines.append(piece)
        // Measured as a line is, so each width is its line's `strippedLength`
        // (`Wrapped`'s invariant) whatever a cluster's width claim says.
        return Wrapped(lines: lines, widths: lines.map(\.strippedLength))
    }

    /// Wraps `text` lazily up to `lineLimit` lines for line-limited `.tail`
    /// fitting, stopping as soon as `lineLimit` lines are known so a 100 KB
    /// cell under `.lineLimit(1)` does not wrap the entire text.
    ///
    /// Returns `stoppedEarly == false` when the whole text fit within
    /// `lineLimit` lines (in which case `wrapped` is the complete wrap and may
    /// be stored in the wrap memos).
    static func wrapMeasuredBounded(
        _ text: String, width: Int, lineLimit: Int
    ) -> (wrapped: Wrapped, stoppedEarly: Bool) {
        if let ascii = wrapMeasuredASCII(text, width: width, lineLimit: lineLimit) {
            return ascii
        }
        var lines: [String] = []
        var widths: [Int] = []
        var brokeAWord = false
        var stoppedEarly = false
        var start = text.startIndex
        while true {
            var end = start
            while end < text.endIndex {
                let ch = text[end]
                if ch == "\n" || ch == "\r\n" || ch == "\r" { break }
                end = text.index(after: end)
            }
            let remaining = lineLimit - lines.count
            let result = wrapParagraphBounded(text[start..<end], width: width, lineLimit: remaining)
            lines.append(contentsOf: result.wrapped.lines)
            widths.append(contentsOf: result.wrapped.widths)
            brokeAWord = brokeAWord || result.wrapped.brokeAWord
            if result.stoppedEarly {
                stoppedEarly = true
                break
            }
            if end == text.endIndex { break }
            if lines.count >= lineLimit {
                stoppedEarly = true
                break
            }
            start = text.index(after: end)
        }
        if lines.isEmpty {
            return (Wrapped(lines: [""], widths: [0]), false)
        }
        return (Wrapped(lines: lines, widths: widths, brokeAWord: brokeAWord), stoppedEarly)
    }

    /// Bounded twin of `wrapParagraph`: stops as soon as `lineLimit` lines are
    /// emitted, avoiding splitting or scanning the entire paragraph for wide
    /// characters up front.
    private static func wrapParagraphBounded(
        _ text: Substring, width: Int, firstLineWidth: Int? = nil, lineLimit: Int
    ) -> (wrapped: Wrapped, stoppedEarly: Bool) {
        let indent = text.prefix { $0 == " " }
        if !indent.isEmpty {
            let result = wrapParagraphBounded(
                text.dropFirst(indent.count),
                width: width,
                firstLineWidth: max(1, width - indent.count),
                lineLimit: lineLimit)
            var lines = result.wrapped.lines
            var widths = result.wrapped.widths
            lines[0] = String(indent) + lines[0]
            widths[0] += indent.count
            return (Wrapped(lines: lines, widths: widths, brokeAWord: result.wrapped.brokeAWord), result.stoppedEarly)
        }

        let firstBudget = firstLineWidth ?? width
        var lines: [String] = []
        var widths: [Int] = []
        var currentLine = ""
        var currentLineWidth = 0
        var brokeAWord = false
        var budget = firstBudget
        var cursor = text.startIndex
        var finished = false

        while !finished {
            var wordEnd = cursor
            var hasWide = false
            while wordEnd < text.endIndex {
                let ch = text[wordEnd]
                if ch == " " { break }
                if ch.terminalWidth >= 2 {
                    hasWide = true
                    break
                }
                wordEnd = text.index(after: wordEnd)
            }
            if hasWide {
                return wrapWithWideBreaks(
                    text, width: width, firstLineWidth: firstBudget, lineLimit: lineLimit)
            }

            let wordStr = String(text[cursor..<wordEnd])
            let wordWidth = wordStr.strippedLength
            let hasMoreWords = wordEnd < text.endIndex
            if hasMoreWords {
                cursor = text.index(after: wordEnd)
            } else {
                finished = true
            }

            if !currentLine.isEmpty {
                if currentLineWidth + 1 + wordWidth <= budget {
                    currentLine += " " + wordStr
                    currentLineWidth += 1 + wordWidth
                    continue
                }
                lines.append(currentLine)
                widths.append(currentLineWidth)
                budget = width
                if lines.count >= lineLimit {
                    return (Wrapped(lines: lines, widths: widths, brokeAWord: brokeAWord), true)
                }
            }

            if wordWidth > budget,
                let pieces = brokenAtCharacters(
                    wordStr, firstBudget: budget, width: width, lineLimit: lineLimit - lines.count + 1)
            {
                let emitLimit = lineLimit - lines.count
                if pieces.lines.count > emitLimit {
                    lines.append(contentsOf: pieces.lines.prefix(emitLimit))
                    widths.append(contentsOf: pieces.widths.prefix(emitLimit))
                    return (Wrapped(lines: lines, widths: widths, brokeAWord: true), true)
                }
                lines.append(contentsOf: pieces.lines.dropLast())
                widths.append(contentsOf: pieces.widths.dropLast())
                currentLine = pieces.lines[pieces.lines.count - 1]
                currentLineWidth = pieces.widths[pieces.widths.count - 1]
                if pieces.lines.count > 1 {
                    budget = width
                    brokeAWord = true
                }
            } else {
                currentLine = wordStr
                currentLineWidth = wordWidth
            }
        }

        if !currentLine.isEmpty {
            lines.append(currentLine)
            widths.append(currentLineWidth)
        }
        if lines.isEmpty {
            return (Wrapped(lines: [""], widths: [0]), false)
        }
        return (Wrapped(lines: lines, widths: widths, brokeAWord: brokeAWord), false)
    }

    /// Pure-ASCII (`0x20...0x7E`, `0x0A`, `0x0D`) byte-offset wrapper matching
    /// `uncachedWrapMeasured` and `wrapMeasuredBounded` byte for byte.
    ///
    /// Validates bytes lazily as it scans so a bounded call on a 100 KB single
    /// paragraph inspects only the prefix needed to reach `lineLimit` lines;
    /// returns `nil` at the first byte outside printable ASCII / CR / LF so the
    /// caller falls back to the general `Character` walk.
    static func wrapMeasuredASCII(
        _ text: String, width: Int, lineLimit: Int?
    ) -> (wrapped: Wrapped, stoppedEarly: Bool)? {
        guard width > 0 else { return nil }
        var copy = text
        return copy.withUTF8 { bytes in
            unsafe wrapASCIIBytes(bytes, width: width, lineLimit: lineLimit)
        }
    }

    private enum ASCIIParagraphOutcome {
        case finished
        case hitLimit
        case nonASCII
    }

    private struct ASCIIWrapState {
        let width: Int
        let lineLimit: Int?
        var cursor: Int = 0
        var lines: [String] = []
        var widths: [Int] = []
        var brokeAWord: Bool = false

        @inline(__always)
        mutating func emit(
            _ start: Int, _ end: Int, from bytes: UnsafeBufferPointer<UInt8>, pendingIndent: inout Int
        ) -> Bool {
            let pieceWidth = end - start
            // swiftlint:disable:next optional_data_string_conversion - valid ASCII UTF-8 bytes
            let piece = unsafe String(
                decoding: UnsafeBufferPointer(rebasing: bytes[start..<end]), as: UTF8.self)
            if pendingIndent > 0 {
                lines.append(String.spaces(pendingIndent) + piece)
                widths.append(pendingIndent + pieceWidth)
                pendingIndent = 0
            } else {
                lines.append(piece)
                widths.append(pieceWidth)
            }
            if let lineLimit, lines.count >= lineLimit { return false }
            return true
        }
    }

    private static func wrapASCIIBytes(
        _ bytes: UnsafeBufferPointer<UInt8>, width: Int, lineLimit: Int?
    ) -> (wrapped: Wrapped, stoppedEarly: Bool)? {
        var state = ASCIIWrapState(width: width, lineLimit: lineLimit)
        let count = bytes.count

        while true {
            switch unsafe wrapASCIIParagraph(&state, bytes: bytes) {
            case .nonASCII:
                return nil
            case .hitLimit:
                return (
                    Wrapped(lines: state.lines, widths: state.widths, brokeAWord: state.brokeAWord),
                    true
                )
            case .finished:
                break
            }

            if state.cursor == count { break }
            let breakByte = unsafe bytes[state.cursor]
            if breakByte == 0x0D, state.cursor + 1 < count, unsafe bytes[state.cursor + 1] == 0x0A {
                state.cursor += 2
            } else {
                state.cursor += 1
            }
            if let lineLimit, state.lines.count >= lineLimit {
                return (
                    Wrapped(lines: state.lines, widths: state.widths, brokeAWord: state.brokeAWord),
                    true
                )
            }
        }

        if state.lines.isEmpty { return (Wrapped(lines: [""], widths: [0]), false) }
        return (
            Wrapped(lines: state.lines, widths: state.widths, brokeAWord: state.brokeAWord), false
        )
    }

    private struct ASCIIParagraphState {
        var pendingIndent: Int
        var emitted: Bool = false
        var budget: Int
        var lineStart: Int = 0
        var lineEnd: Int = 0
        var currentWidth: Int = 0
        var hasLine: Bool = false
    }

    private static func wrapASCIIParagraph(
        _ state: inout ASCIIWrapState, bytes: UnsafeBufferPointer<UInt8>
    ) -> ASCIIParagraphOutcome {
        let count = bytes.count
        var indent = 0
        while state.cursor < count, unsafe bytes[state.cursor] == 0x20 {
            indent += 1
            state.cursor += 1
        }

        var para = ASCIIParagraphState(
            pendingIndent: indent,
            budget: indent > 0 ? max(1, state.width - indent) : state.width)
        var atParagraphEnd = false

        while !atParagraphEnd {
            let wordStart = state.cursor
            while state.cursor < count {
                let byte = unsafe bytes[state.cursor]
                if byte == 0x20 || byte == 0x0A || byte == 0x0D { break }
                guard byte > 0x20, byte <= 0x7E else { return .nonASCII }
                state.cursor += 1
            }
            let wordEnd = state.cursor
            let wordLen = wordEnd - wordStart
            if state.cursor < count, unsafe bytes[state.cursor] == 0x20 {
                state.cursor += 1
            } else {
                atParagraphEnd = true
            }

            if para.hasLine {
                if para.currentWidth + 1 + wordLen <= para.budget {
                    para.lineEnd = wordEnd
                    para.currentWidth += 1 + wordLen
                    continue
                }
                para.emitted = true
                guard unsafe state.emit(
                    para.lineStart, para.lineEnd, from: bytes, pendingIndent: &para.pendingIndent
                ) else {
                    return .hitLimit
                }
                para.hasLine = false
                para.budget = state.width
            }

            if wordLen > para.budget, wordLen > 1 {
                guard unsafe emitOverlongASCIIWord(
                    &state, bytes: bytes, para: &para, wordStart: wordStart, wordEnd: wordEnd
                ) else { return .hitLimit }
            } else if wordLen > 0 {
                para.lineStart = wordStart
                para.lineEnd = wordEnd
                para.currentWidth = wordLen
                para.hasLine = true
            }
        }

        if para.hasLine {
            _ = unsafe state.emit(para.lineStart, para.lineEnd, from: bytes, pendingIndent: &para.pendingIndent)
        } else if !para.emitted {
            _ = unsafe state.emit(state.cursor, state.cursor, from: bytes, pendingIndent: &para.pendingIndent)
        }
        return .finished
    }

    @inline(__always)
    private static func emitOverlongASCIIWord(
        _ state: inout ASCIIWrapState,
        bytes: UnsafeBufferPointer<UInt8>,
        para: inout ASCIIParagraphState,
        wordStart: Int,
        wordEnd: Int
    ) -> Bool {
        var pos = wordStart
        while pos < wordEnd {
            let remaining = wordEnd - pos
            if remaining <= para.budget {
                para.lineStart = pos
                para.lineEnd = wordEnd
                para.currentWidth = remaining
                para.hasLine = true
                return true
            }
            state.brokeAWord = true
            para.emitted = true
            guard unsafe state.emit(
                pos, pos + para.budget, from: bytes, pendingIndent: &para.pendingIndent
            ) else {
                return false
            }
            pos += para.budget
            para.budget = state.width
        }
        return true
    }
}
