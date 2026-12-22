//  🖥️ TUI — A Terminal UI framework for Swift
//  ANSIOverlaySplitOracleTests.swift
//
//  `ansiOverlaySplit` walked the WHOLE base line Character by Character — a
//  `String` per visible run, grapheme segmentation of it, an append per cell —
//  however little of it the overlay covered (hunt 11-20, CORE1-5, H-83). It
//  now counts cells only up to the overlay's end and takes the prefix and the
//  suffix as two byte copies of the line. That is only worth having if it is
//  INDISTINGUISHABLE from the walk it replaced, so the walk is kept here, as it
//  was, and the two are compared field by field over seeded random lines built
//  from the awkward pieces: styles and resets, faint, underline colour, stated
//  49s, OSC 8 links opened before, inside and after the cut, wide glyphs and
//  emoji cut at both edges, combining marks, ZWJ sequences, flags, lone
//  modifiers and selectors at a cut, CR LF, malformed and non-SGR escapes.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore

@Suite("ANSI overlay split against the whole-line walk")
struct ANSIOverlaySplitOracleTests {
    /// The pieces random lines are built from. Escapes and text interleave, so
    /// every one of them lands either side of both cuts in some line.
    private static let pieces = [
        "a", "bb", " ", "─│", "日", "😀", "👨\u{200D}👩\u{200D}👧", "🇯🇵", "👍🏽", "🏽", "e\u{301}", "\u{301}",
        "\u{200D}", "\u{FE0F}", "❤\u{FE0F}", "©", "\r\n", "\t", "é",
        "\u{1B}[31m", "\u{1B}[0m", "\u{1B}[m", "\u{1B}[1m", "\u{1B}[2m", "\u{1B}[22m", "\u{1B}[4m", "\u{1B}[4:3m",
        "\u{1B}[58;5;196m", "\u{1B}[44m", "\u{1B}[49m", "\u{1B}[48;5;196m", "\u{1B}[48;2;1;2;3m", "\u{1B}[7m",
        "\u{1B}[27m", "\u{1B}[39m", "\u{1B}[38;2;9;8;7m", "\u{1B}[?25l", "\u{1B}(B", "\u{1B}(é", "\u{1B}",
        "\u{1B}]8;;https://example.com/a\u{1B}\\", "\u{1B}]8;id=x;https://example.com/b\u{07}",
        "\u{1B}]8;;\u{1B}\\", "\u{1B}]8;;\u{07}",
    ]

    /// A picture's cells beside what might join one's cluster: the placeholder
    /// with no mark, one, three and four, and a mark that isn't the protocol's.
    private static let picturePieces = [
        "\u{10EEEE}\u{305}\u{30D}\u{305}", "\u{10EEEE}\u{30E}\u{305}\u{305}", "\u{10EEEE}", "\u{10EEEE}\u{305}",
        "\u{10EEEE}\u{305}\u{305}\u{305}\u{305}", "\u{10EEEE}\u{301}", "\u{10EEEE}\u{305}\u{200D}", "\u{305}", "\u{301}",
        "a", " ", "é", "日", "─", "😀", "🏽", "\r\n", "\u{1B}[38;2;0;0;7m", "\u{1B}[0m", "\u{1B}[48;5;196m",
    ]

    private static func randomLines(count: Int, seed: UInt64, of pieces: [String] = Self.pieces) -> [String] {
        var state = seed
        func next(_ bound: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((state >> 33) % UInt64(bound))
        }
        return (0..<count).map { sample in
            var line = ""
            for _ in 0..<(2 + next(14 + sample % 10)) { line += pieces[next(pieces.count)] }
            // Now and then an unterminated link, which runs to the end of the line.
            if next(16) == 0 { line += "\u{1B}]8;;https://unterminated" }
            return line
        }
    }

    /// Every answer of the split, so two can be compared in one `==`, and a
    /// difference read off the description.
    private struct Answers: Equatable, CustomStringConvertible {
        let split: ANSIOverlaySplit
        let asked: Int

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.split.prefix == rhs.split.prefix && lhs.split.prefixWidth == rhs.split.prefixWidth
                && lhs.split.suffix == rhs.split.suffix && lhs.split.suffixWidth == rhs.split.suffixWidth
                && lhs.split.styleBeforeSuffix == rhs.split.styleBeforeSuffix
                && lhs.split.backgroundUnderOverlay == rhs.split.backgroundUnderOverlay
                && lhs.split.fieldsUnderOverlay == rhs.split.fieldsUnderOverlay
                && lhs.split.totalWidth == rhs.split.totalWidth
                && lhs.split.suffixDropColumns == rhs.split.suffixDropColumns && lhs.asked == rhs.asked
        }

        var description: String {
            """
            prefix \(split.prefix.debugDescription) (\(split.prefixWidth)), \
            suffix \(split.suffix.debugDescription) (\(split.suffixWidth)), \
            style \(split.styleBeforeSuffix.debugDescription), under \(split.backgroundUnderOverlay.debugDescription), \
            fields \(split.fieldsUnderOverlay), total \(split.totalWidth), asked \(asked)
            """
        }
    }

    /// The split, and how often it asked for the terminal's foreground.
    private static func answers(_ split: (() -> SGRState.Colour?) -> ANSIOverlaySplit) -> Answers {
        var asked = 0
        let result = split {
            asked += 1
            return .rgb(171, 178, 191)
        }
        return Answers(split: result, asked: asked)
    }

    private static func expectSame(_ line: String, prefixColumns: Int, dropColumns: Int) {
        let width = line.exactANSIOverlaySplit(prefixColumns: 0, suffixDropColumns: 0).totalWidth
        for noting in [true, false] {
            let expected = answers {
                line.exactANSIOverlaySplit(
                    prefixColumns: prefixColumns, suffixDropColumns: dropColumns, notingFields: noting,
                    terminalForeground: $0)
            }
            // Measured by the split, and told the width by its caller.
            for known in [nil, width] {
                let got = answers {
                    line.ansiOverlaySplit(
                        prefixColumns: prefixColumns, suffixDropColumns: dropColumns, knownTotalWidth: known,
                        notingFields: noting, terminalForeground: $0)
                }
                #expect(
                    got == expected,
                    """
                    \(line.debugDescription) at \(prefixColumns)..<\(dropColumns), noting \(noting), \
                    known \(known.map(String.init) ?? "nil"):
                    got      \(got)
                    expected \(expected)
                    """)
            }
        }
    }

    /// The callers tell the split the width the buffer knows for the row, which
    /// is a ``String/strippedLength``. That has to be the width the walk counts,
    /// or a known width would cut a different suffix than a measured one.
    @Test("A line's measured width is the width the walk counts")
    func strippedLengthIsTheWalksWidth() {
        for line in Self.randomLines(count: 400, seed: 0x00C0_4E15) {
            let walked = line.exactANSIOverlaySplit(prefixColumns: 0, suffixDropColumns: 0).totalWidth
            #expect(line.strippedLength == walked, "\(line.debugDescription)")
        }
    }

    @Test("Random lines split as the whole-line walk splits them, at every cut", arguments: [false, true])
    func randomLinesMatchTheWalk(ofPictures: Bool) {
        let pieces = ofPictures ? Self.picturePieces : Self.pieces
        for line in Self.randomLines(count: 200, seed: 0x0483_2025, of: pieces) {
            let width = line.strippedLength
            for prefixColumns in -1...(width + 2) {
                for dropColumns in [prefixColumns - 1, prefixColumns, prefixColumns + 1, prefixColumns + 3, width + 1] {
                    Self.expectSame(line, prefixColumns: prefixColumns, dropColumns: dropColumns)
                }
            }
        }
    }

    /// The hand-picked edges, so a failure names its shape.
    @Test(
        "Edges split as the whole-line walk splits them",
        arguments: [
            "", "x", "\u{1B}[31m", "日本語", "ab😀cd", "a\u{FE0F}b", "\u{1B}[32m日\u{1B}[0m本x😀",
            // A link open across both cuts, and one opened inside the overlay.
            "ab\u{1B}]8;;https://x\u{1B}\\cdefgh\u{1B}]8;;\u{1B}\\ij",
            "abc\u{1B}]8;;https://x\u{1B}\\de\u{1B}]8;;\u{1B}\\fgh",
            // A wide glyph in a link straddling each cut.
            "a\u{1B}]8;;https://x\u{1B}\\日本\u{1B}]8;;\u{1B}\\b",
            // Marks and joiners at a cut, after an escape, and a ZWJ family split by one.
            "ab\u{1B}[1m\u{301}cd", "ab\u{301}\u{1B}[0m\u{200D}cd", "👨\u{200D}\u{1B}[31m👩\u{200D}👧x",
            // Faint, underline colour, a stated 49 and resets around the cut.
            "\u{1B}[2;4;58;5;196mabc\u{1B}[22mdef\u{1B}[49mghi\u{1B}[0mjkl",
            "\u{1B}[44mab\u{1B}[49mcd\u{1B}[0m\u{1B}[7mef",
            // A malformed CSI and a lone ESC.
            "ab\u{1B}[12\u{1B}[31mcd\u{1B}x",
        ])
    func edgesMatchTheWalk(_ line: String) {
        let width = line.strippedLength
        for prefixColumns in -1...(width + 2) {
            for dropColumns in -1...(width + 2) {
                Self.expectSame(line, prefixColumns: prefixColumns, dropColumns: dropColumns)
            }
        }
    }
}

// MARK: - The walk it replaced

extension String {
    /// `ansiOverlaySplit` as it was before H-83 (2026-11-28): the whole line,
    /// Character by Character. Kept verbatim, its comments aside, as the oracle.
    fileprivate func exactANSIOverlaySplit(
        prefixColumns: Int, suffixDropColumns: Int, notingFields: Bool = true,
        terminalForeground: () -> SGRState.Colour? = { nil }
    ) -> ANSIOverlaySplit {
        var prefix = ""
        var prefixWidth = 0
        var prefixOpen = prefixColumns > 0
        var suffix = ""
        var suffixWidth = 0
        var style = SGRState()
        var field: SGRState.Colour?
        var stateUnder: (style: SGRState, field: SGRState.Colour?) = (SGRState(), nil)
        var readUnder: SGRState.Colour??
        func fieldUnder() -> SGRState.Colour? {
            if let read = readUnder { return read }
            let read = Self.shownField(of: stateUnder.style, slot: stateUnder.field, terminalForeground: terminalForeground)
            readUnder = .some(read)
            return read
        }
        var changes = FieldsUnderOverlay.Recorder()
        var total = 0
        var prefixLink = HyperlinkScan()
        var suffixLink = HyperlinkScan()

        let scalars = unicodeScalars
        var index = scalars.startIndex
        var pending = Self.UnicodeScalarView()

        func flushVisible() {
            guard !pending.isEmpty else { return }
            for character in String(pending) {
                let width = character.terminalWidth
                let keeping = total >= suffixDropColumns
                if prefixOpen {
                    if prefixWidth + width > prefixColumns {
                        prefix += prefixLink.closingIfOpen
                        prefixOpen = false
                    } else {
                        prefix.append(character)
                        prefixWidth += width
                    }
                }
                if keeping {
                    suffix.append(character)
                    suffixWidth += width
                }
                total += width
            }
            pending = Self.UnicodeScalarView()
        }

        while index < scalars.endIndex {
            guard scalars[index].value == 0x1B else {  // not ESC → visible
                pending.append(scalars[index])
                index = scalars.index(after: index)
                continue
            }
            flushVisible()
            let (end, isSGR) = Self.escapeSequenceEnd(startingAt: index, in: scalars)
            let text = String(scalars[index..<end])
            index = end
            if prefixOpen {
                prefix += text
                if !isSGR { prefixLink.note(text) }
            }
            if total >= suffixDropColumns {
                suffix += text
            } else if isSGR {
                switch style.applyReportingBackground(text) {
                case .reset: field = nil
                case .terminalDefault: field = SGRState.Colour.statedTerminalField
                case .colour: field = style.backgroundColour
                case nil: break
                }
                if total <= prefixColumns {
                    stateUnder = (style, field)
                } else if notingFields {
                    changes.note(
                        Self.shownField(of: style, slot: field, terminalForeground: terminalForeground), at: total,
                        first: fieldUnder())
                }
            } else {
                suffixLink.note(text)
            }
        }
        flushVisible()

        if prefixOpen { prefix += prefixLink.closingIfOpen }
        let resumedSuffix = suffixLink.reopening + suffix
        var restored = style
        if field == SGRState.Colour.statedTerminalField { restored.setBackground(field) }
        let under = fieldUnder()

        return ANSIOverlaySplit(
            prefix: prefix, prefixWidth: prefixWidth, suffix: resumedSuffix,
            suffixWidth: suffixWidth,
            styleBeforeSuffix: restored.rendered,
            backgroundUnderOverlay: under.flatMap {
                $0 == SGRState.Colour.terminalForegroundField ? nil : SGRState.backgroundEscape($0)
            } ?? "",
            fieldsUnderOverlay: FieldsUnderOverlay(
                column: prefixColumns, first: under, changes: changes.changes),
            totalWidth: total,
            suffixDropColumns: suffixDropColumns)
    }
}
