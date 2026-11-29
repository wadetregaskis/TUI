//  🖥️ TUI — A Terminal UI framework for Swift
//  TextLayoutPaddingTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUIStyling
@testable import TUITestSupport
@testable import TUIView

/// The per-pass memos key a view by a hash of its bytes (`viewValueHash`), and
/// a padding byte is whatever the memory held before — so two equal values
/// differed there, and one missed the other's entry, until the hash learned to
/// skip it; a type with none is still smaller, and read as plain words. Swift lays out stored
/// properties in declaration order, so the order is what decides whether a
/// type has any. On Linux a standard button's two cap `Text`s missed the memo
/// on every probe through exactly these bytes: 7 between `Text.style` and
/// `Text.runs`, and 2 before `TextStyle.lineLimit`.
@Suite("Text's layout leaves no undefined bytes for the memos' value hash to skip")
struct TextLayoutPaddingTests {
    @Test("Text, TextStyle and Color have no padding between their fields")
    func noInteriorPadding() {
        #expect(interiorPadding(of: Text.self).isEmpty, "Text: \(interiorPadding(of: Text.self))")
        #expect(interiorPadding(of: TextStyle.self).isEmpty, "TextStyle: \(interiorPadding(of: TextStyle.self))")
        #expect(interiorPadding(of: Color.self).isEmpty, "Color: \(interiorPadding(of: Color.self))")
    }

    /// The other half of reading a `Text` whole: no optional whose `nil` leaves
    /// bytes unwritten. Its line limit, colours and font are stored as enums of
    /// its module's own (`TextStyleStatements.swift`), so its style's value-hash
    /// plan is the word loop over its bytes, with no typed step to take — at the
    /// same size it had as optionals. The text itself takes two steps, its
    /// string, which is hashed by its code units rather than by the address of
    /// its buffer (DEBUG-BODIES), and its runs, an optional array, by their
    /// elements (ARRAY-HASH); every other byte is one run.
    @MainActor
    @Test("The value hash reads a Text whole, at the size it had")
    func readWhole() {
        let plans = ValueHashPlans()
        let text = plans.plan(for: Text.self)
        let runsEnd = MemoryLayout<String>.size + MemoryLayout<[Text.Run]?>.size
        #expect(text.shape == .steps)
        #expect(
            text.stepDescriptions == ["0: String", "\(MemoryLayout<String>.size): Optional<Array<Run>>"],
            "\(text.stepDescriptions)")
        #expect(text.definedRanges == [runsEnd..<MemoryLayout<Text>.size], "\(text.definedRanges)")
        #expect(plans.plan(for: TextStyle.self).shape == .dense)
        #expect(plans.plan(for: FlexibleFrameView<Text>.self).shape == .steps)
        // 40 and 64 since the lines' patterns and colours (W11b, 2026-10-18):
        // the underline and strikethrough flags became lines of five bytes
        // each, pattern and colour value, at the style's byte-aligned tail —
        // eight more bytes and no padding, and a `Text` still a whole number
        // of words, so nothing holding one gains padding after it. (32 and 56
        // before, since `textScale`.) A `Text` is 72 since it keeps the key
        // it was read from (`localization`, lane PARITYMISC, 2026-10-18): one
        // word, between the runs and the style, so still no padding.
        #expect(MemoryLayout<TextStyle>.size == 40, "\(MemoryLayout<TextStyle>.size)")
        // A text's ink can be a content level (`Text.foregroundStyle(.secondary)`,
        // TXTFG, 2026-11-19) at no cost: the levels are spelled in the colour's
        // spare values, so the ink is the five bytes a colour statement is.
        #expect(MemoryLayout<StatedInk>.size == MemoryLayout<StatedColor>.size, "\(MemoryLayout<StatedInk>.size)")
        // Words are 4 bytes on wasm32: a `Text` is 60 there (WasmKit, 2026-11-10).
        #if _pointerBitWidth(_64)
            #expect(MemoryLayout<Text>.size == 72, "\(MemoryLayout<Text>.size)")
        #else
            #expect(MemoryLayout<Text>.size == 60, "\(MemoryLayout<Text>.size)")
        #endif
    }

    @Test("A style's statements read back as the optionals they stand for")
    func statementsRoundTrip() {
        var style = TextStyle()
        #expect(style.lineLimit == nil && style.foregroundColor == nil && style.font == nil)
        style.lineLimit = .lines(2)
        style.foregroundColor = .red
        style.backgroundColor = .blue
        style.font = .some(nil)
        #expect(style.lineLimit == .lines(2))
        #expect(style.foregroundColor == .red && style.backgroundColor == .blue)
        #expect(style.font == .some(nil))
        style.font = .some(.headline)
        #expect(style.font == .some(.headline))
        style.font = nil
        style.foregroundColor = nil
        #expect(style.font == nil && style.foregroundColor == nil)
        var expected = TextStyle()
        expected.lineLimit = .lines(2)
        expected.backgroundColor = .blue
        #expect(style == expected)
    }

    @Test("The padding finder sees padding where there is some")
    func finderSeesPadding() {
        struct Padded {
            var flag: Bool
            var count: Int
        }
        struct Nested {
            var count: Int
            var inner: Padded
        }
        // An `Int` is aligned to its own size: 8 bytes, or 4 on wasm32.
        #if _pointerBitWidth(_64)
            #expect(interiorPadding(of: Padded.self) == [1..<8])
            #expect(interiorPadding(of: Nested.self) == [9..<16])
        #else
            #expect(interiorPadding(of: Padded.self) == [1..<4])
            #expect(interiorPadding(of: Nested.self) == [5..<8])
        #endif
    }
}
