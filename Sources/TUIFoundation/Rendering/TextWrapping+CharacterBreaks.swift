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

    /// Whether `paragraph` holds a character two or more cells wide, and so
    /// takes the wide walk.
    ///
    /// Asked of the whole paragraph, however few of its lines are wanted: the
    /// two walks treat a run of spaces at a break differently, so a walk chosen
    /// by what the lines wanted hold gives other lines than the full wrap's,
    /// and which of the two a `Text` got would hang on what the memo held.
    static func holdsWideCharacter(_ paragraph: Substring) -> Bool {
        paragraph.unicodeScalars.contains { mayBeWide($0.value) } && paragraph.contains { $0.terminalWidth >= 2 }
    }

    /// Whether the scalar `value` may be part of a wide character, by itself or
    /// joined to others. The rest are passed over without finding where the
    /// characters are: everything before Arabic, and punctuation, currency,
    /// arrows and maths, which is all most prose has besides ASCII.
    private static func mayBeWide(_ value: UInt32) -> Bool {
        value >= 0x600 && !(0x2000...0x22FF).contains(value)
    }

    /// ``holdsWideCharacter(_:)``'s first question, of a paragraph's bytes from
    /// `offset` to its break: `false` where nothing left of it can be wide.
    static func mayHoldWideCharacter(from offset: Int, in bytes: UnsafeBufferPointer<UInt8>) -> Bool {
        var index = offset
        while index < bytes.count {
            let byte = unsafe bytes[index]
            if byte == 0x0A || byte == 0x0D { return false }
            // U+0600 is `D8 80`, and U+2000 to U+22FF are `E2 80` to `E2 8B`.
            // No byte after a scalar's first is as high.
            if byte >= 0xD8 {
                guard byte == 0xE2, unsafe bytes[index + 1] < 0x8C else { return true }
            }
            index += 1
        }
        return false
    }

    /// Wraps a single paragraph by characters, optionally stopping as soon as
    /// `lineLimit` lines are emitted.
    static func wrapParagraph(
        _ text: Substring, width: Int, firstLineWidth: Int? = nil, lineLimit: Int? = nil
    ) -> (wrapped: Wrapped, stoppedEarly: Bool) {
        // A leading space is content — an indent — not a wrap opportunity, and
        // the word walk below cannot say so on its own: splitting `" Cut"` on
        // spaces yields `["", "Cut"]`, and an empty FIRST token is
        // indistinguishable from "nothing on this line yet", so the indent was
        // silently swallowed (`Text("  Item")` drew `"Item"`). Interior and
        // trailing spaces never had the problem — only the leading run, which
        // is exactly the one an author writes on purpose.
        //
        // Peel the run off, wrap the rest in the room that leaves, and put it
        // back on the FIRST line only: a soft-wrapped continuation starts at
        // the margin, as it does everywhere else. An indent wider than `width`
        // is emitted anyway and left for the caller to truncate.
        let indent = text.prefix { $0 == " " }
        if !indent.isEmpty {
            // Reduce the budget for the FIRST line only. Recursing at the
            // reduced width made every CONTINUATION up to `indent.count` cells
            // narrower than the space it actually renders into — they start at
            // the margin, so they have the full width — which wrapped them
            // earlier than needed and, under a line limit, folded away content
            // that fits. The recursion is depth-1 (`dropFirst` strips every
            // leading space, so the branch cannot re-enter) and the `max(1, …)`
            // clamp stays exactly where it was, which is what keeps the
            // indent-wider-than-width contract.
            let result = wrapParagraph(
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

        // Spaces are the only break opportunity the word walk below knows, so
        // a space-less CJK paragraph was classified as one giant "word",
        // placed on a single line, and then truncated by the fit pass — all
        // content past the first visual line silently dropped, in every
        // localisation that doesn't put spaces between words. Wide characters
        // carry their own break opportunities (a break is permitted between
        // ideographs, as UAX #14 allows), so any paragraph containing one
        // takes the wide-aware walk.
        let firstBudget = firstLineWidth ?? width
        if holdsWideCharacter(text) {
            return wrapWithWideBreaks(text, width: width, firstLineWidth: firstBudget, lineLimit: lineLimit)
        }
        var lines: [String] = []
        var widths: [Int] = []
        var currentLine = ""
        var currentLineWidth = 0
        var brokeAWord = false
        // Widens to `width` at the first break: only line 1 pays for an indent.
        var budget = firstBudget
        var cursor = text.startIndex
        var finished = false

        while !finished {
            let wordEnd = text[cursor...].firstIndex(of: " ") ?? text.endIndex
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
                if let lineLimit, lines.count >= lineLimit {
                    return (Wrapped(lines: lines, widths: widths, brokeAWord: brokeAWord), true)
                }
            }

            // The word starts a line. One no line can hold breaks between its
            // characters (see `brokenAtCharacters`); its last piece becomes
            // the line the next word may join.
            let pieceLimit = lineLimit.map { $0 - lines.count + 1 }
            if wordWidth > budget,
                let pieces = brokenAtCharacters(
                    wordStr, firstBudget: budget, width: width, lineLimit: pieceLimit)
            {
                if let lineLimit {
                    let emitLimit = lineLimit - lines.count
                    if pieces.lines.count > emitLimit {
                        lines.append(contentsOf: pieces.lines.prefix(emitLimit))
                        widths.append(contentsOf: pieces.widths.prefix(emitLimit))
                        return (Wrapped(lines: lines, widths: widths, brokeAWord: true), true)
                    }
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
}
