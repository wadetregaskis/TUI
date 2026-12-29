//  🖥️ TUI — A Terminal UI framework for Swift
//  TextLineLimitedMeasureTests.swift
//
//  A text under a line limit, or offered few rows, is measured from its first
//  lines alone, and is the size it was measured from all of them.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport

@MainActor
@Suite("Measuring a text under a line limit")
struct TextLineLimitedMeasureTests {
    private static let texts = [
        "", " ", "one line", "two\nlines", "\n\n\n", "a word broken supercalifragilisticexpialidocious between lines",
        "one\r\ntwo\r\nthree\r\nfour\r\nfive", "日本語のテキストは幅が二つです\n日本語\n日本語", "e\u{301}lan vital e\u{301}lan vital\n👍🏽👍🏽👍🏽\n\nend",
        "naïve — “quoted” words…\nand • more\nafter\nthat", "\u{1B}[31mred\u{1B}[0m text that wraps\nand more\nand more",
        "tab\tbed\twords that wrap over several lines, so a limit cuts them somewhere in the middle of it all",
    ]

    @Test("Wrapped to a limit gives the first lines of the whole wrap, and says if there are more")
    func boundedWrap() {
        for (index, text) in Self.texts.enumerated() {
            for width in [-1, 0, 1, 2, 5, 12, 40] {
                for limit in 0...6 {
                    // A text of its own for each, so none is answered from the last.
                    let text = "\(text)\u{A0}\(index).\(width).\(limit)"
                    let bounded = TextWrapping.wrapMeasured(text, width: width, lineLimit: limit)
                    let again = TextWrapping.wrapMeasured(text, width: width, lineLimit: limit)
                    let whole = TextWrapping.wrapMeasured(text, width: width)
                    #expect(!whole.isStoppedEarly)
                    #expect(bounded.lines == Array(whole.lines.prefix(bounded.lines.count)), "\(text.debugDescription) at \(width)")
                    #expect(bounded.widths == Array(whole.widths.prefix(bounded.lines.count)))
                    #expect(bounded.isStoppedEarly ? bounded.lines.count >= limit : bounded.lines == whole.lines)
                    #expect(again.lines == bounded.lines)
                    // The whole is kept over the first lines, and answers for them.
                    #expect(TextWrapping.wrapMeasured(text, width: width, lineLimit: limit).lines == whole.lines)
                }
            }
        }
    }

    @Test("A text's size under a limit and an offered height is the one all its lines give")
    func sizes() {
        var number = 0
        for text in Self.texts {
            for width in [1, 7, 20] {
                for limit in [nil, 1, 2, 4] as [Int?] {
                    for height in [nil, 0, 1, 2, 3, 50] as [Int?] {
                        for mode in [TruncationMode.tail, .head, .middle] {
                            number += 1
                            let shown = "\(text)\u{A0}\(number)"
                            let view = Text(shown).truncationMode(mode).lineLimit(limit)
                            let proposal = ProposedViewSize(width: width, height: height)
                            let first = measureChild(view, proposal: proposal, context: makeRenderContext(width: 60, height: 60))
                            // Wrapped whole, and kept, so the next measure reads that.
                            _ = TextWrapping.wrapMeasured(shown, width: width)
                            let second = measureChild(view, proposal: proposal, context: makeRenderContext(width: 60, height: 60))
                            #expect(
                                (first.width, first.height) == (second.width, second.height),
                                "\(shown.debugDescription) at \(width) × \(String(describing: height)), limit \(String(describing: limit))")
                        }
                    }
                }
            }
        }
    }
}
