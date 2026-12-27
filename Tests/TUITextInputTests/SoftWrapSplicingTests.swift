//  🖥️ TUI — A Terminal UI framework for Swift
//  SoftWrapSplicingTests.swift
//
//  Differential oracle tests for incremental `SoftWrapLayout.splicing` against
//  full `SoftWrapLayout.init` across ASCII, tabs, combining marks, regional
//  indicators, wide glyphs, internal paragraph breaks, and widths.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUITextInput

@MainActor
@Suite("SoftWrapLayout incremental splicing matches full wrap")
struct SoftWrapSplicingTests {
    /// Deterministic xorshift64* PRNG so randomized differential tests are
    /// reproducible across runs and platforms.
    private struct SeededRNG {
        var state: UInt64

        init(seed: UInt64) {
            state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed
        }

        mutating func next() -> UInt64 {
            state ^= state >> 12
            state ^= state << 25
            state ^= state >> 27
            return state &* 0x2545_F491_4F6C_1DD1
        }

        mutating func int(in range: ClosedRange<Int>) -> Int {
            let span = UInt64(range.upperBound - range.lowerBound + 1)
            return range.lowerBound + Int(next() % span)
        }
    }

    @Test("Randomized differential oracle across ASCII, tabs, combining marks, wide glyphs, and widths")
    func randomizedDifferentialOracle() {
        let palettes: [(name: String, atoms: [String])] = [
            ("ascii-words", ["a", "b", "c", " ", "  ", "word", "xy"]),
            ("ascii-tabs", ["a", "b", " ", "\t", "xyz", "\t\t"]),
            ("combining", ["e", "\u{0301}", "a", "\u{0300}", " ", "x", "\u{0308}"]),
            ("cjk-wide", ["日", "本", "語", "a", " ", "\t", "😀", "👨‍👩‍👧"]),
            ("flags", ["🇺", "🇸", "🇬", "🇯", "🇵", " ", "a"]),
            ("mixed-breaks", ["a", " ", "\t", "é", "中", "\r", "\u{2028}", "bc"]),
        ]
        let widths = [2, 3, 5, 8, 13, 25]
        let tabWidths: [TabWidth] = [.periodic(4), .periodic(8), .fixed(3)]

        var rng = SeededRNG(seed: 0xC0FF_EE42_1234_5678)

        for (paletteName, atoms) in palettes {
            for width in widths {
                let tabWidth = tabWidths[rng.int(in: 0...(tabWidths.count - 1))]
                // Start with a multi-row line built from the palette.
                var text = (0..<60).map { _ in atoms[rng.int(in: 0...(atoms.count - 1))] }.joined()
                var chars = TextCharacters(text)
                var layout = SoftWrapLayout(chars, width: width, tabWidth: tabWidth)

                for step in 0..<40 {
                    let utf8Count = text.utf8.count
                    // Pick an edit at a valid scalar boundary.
                    let scalars = Array(text.unicodeScalars)
                    let startScalar = scalars.isEmpty ? 0 : rng.int(in: 0...scalars.count)
                    let maxDel = min(6, scalars.count - startScalar)
                    let delCount = maxDel > 0 ? rng.int(in: 0...maxDel) : 0
                    let insCount = rng.int(in: 0...4)
                    let inserted = (0..<insCount).map { _ in atoms[rng.int(in: 0...(atoms.count - 1))] }.joined()

                    var nextScalars = scalars
                    nextScalars.replaceSubrange(
                        startScalar..<(startScalar + delCount),
                        with: inserted.unicodeScalars)
                    let nextText = String(String.UnicodeScalarView(nextScalars))
                    let nextChars = TextCharacters(nextText)

                    let spliced = layout.splicing(from: chars, to: nextChars, tabWidth: tabWidth)
                    let oracle = SoftWrapLayout(nextChars, width: width, tabWidth: tabWidth)

                    #expect(
                        spliced == oracle,
                        "mismatch in \(paletteName) width=\(width) step=\(step) utf8=\(utf8Count)->\(nextText.utf8.count)")
                    #expect(spliced.cellWidths == oracle.cellWidths)

                    text = nextText
                    chars = nextChars
                    layout = spliced
                }
            }
        }
    }

    @Test("Transitions between unit-width and non-unit-width normalize identically to full wrap")
    func unitWidthTransitionsNormalize() {
        let base = String(repeating: "abcdef ", count: 20)
        let baseChars = TextCharacters(base)
        let width = 12
        let tabWidth = TabWidth.periodic(4)
        let baseLayout = SoftWrapLayout(baseChars, width: width, tabWidth: tabWidth)

        // Insert a tab into a unit-width ASCII line -> becomes non-unit-width.
        var withTab = base
        let mid = withTab.index(withTab.startIndex, offsetBy: 40)
        withTab.insert("\t", at: mid)
        let withTabChars = TextCharacters(withTab)
        let splicedWithTab = baseLayout.splicing(from: baseChars, to: withTabChars, tabWidth: tabWidth)
        #expect(splicedWithTab == SoftWrapLayout(withTabChars, width: width, tabWidth: tabWidth))

        // Delete that tab -> normalizes back to unit-width representation.
        let splicedBack = splicedWithTab.splicing(from: withTabChars, to: baseChars, tabWidth: tabWidth)
        #expect(splicedBack == SoftWrapLayout(baseChars, width: width, tabWidth: tabWidth))

        // Insert a wide CJK glyph -> becomes non-unit-width, then delete -> normalizes back.
        var withWide = base
        withWide.insert("日", at: mid)
        let withWideChars = TextCharacters(withWide)
        let splicedWide = baseLayout.splicing(from: baseChars, to: withWideChars, tabWidth: tabWidth)
        #expect(splicedWide == SoftWrapLayout(withWideChars, width: width, tabWidth: tabWidth))

        let splicedWideBack = splicedWide.splicing(from: withWideChars, to: baseChars, tabWidth: tabWidth)
        #expect(splicedWideBack == SoftWrapLayout(baseChars, width: width, tabWidth: tabWidth))
    }

    @Test("EditorLayout single-line edit splices cached wrappings and matches a fresh wrap")
    func editorLayoutSingleLineEditSplicesWrapping() throws {
        let initial = String(repeating: "café naïve \t日本語 ", count: 40)
        let layout = EditorLayout(text: initial)
        // Populate two wrappings (as an overflowing TextEditor keeps).
        let w100 = layout.wrapped(width: 24, tabWidth: .periodic(4))
        let w99 = layout.wrapped(width: 23, tabWidth: .periodic(4))
        _ = w100.lines[0]
        _ = w99.lines[0]

        var edited = EditedLines(layout.lines)
        edited.apply(TextEditorReplacement(
            from: TextEditorPosition(line: 0, column: 30),
            to: TextEditorPosition(line: 0, column: 32),
            with: [TextCharacters("XYZ")]))
        let edit = try #require(layout.replacing(edited))
        let updated = layout.laidOut(edit, reusingStorage: false)

        let fresh = EditorLayout(text: updated.text)
        #expect(updated.wrapped(width: 24, tabWidth: .periodic(4)).lines[0]
            == fresh.wrapped(width: 24, tabWidth: .periodic(4)).lines[0])
        #expect(updated.wrapped(width: 23, tabWidth: .periodic(4)).lines[0]
            == fresh.wrapped(width: 23, tabWidth: .periodic(4)).lines[0])
        #expect(updated.wrapped(width: 24, tabWidth: .periodic(4)).rowCount
            == fresh.wrapped(width: 24, tabWidth: .periodic(4)).rowCount)
        #expect(updated.wrapped(width: 23, tabWidth: .periodic(4)).rowCount
            == fresh.wrapped(width: 23, tabWidth: .periodic(4)).rowCount)
    }
}
