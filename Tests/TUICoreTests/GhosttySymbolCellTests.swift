//  🖥️ TUI — A Terminal UI framework for Swift
//  GhosttySymbolCellTests.swift
//
//  Ghostty draws a symbol over the blank cell after it, so on Ghostty that
//  blank is a no-break space, which stops it.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore

@Suite("A symbol keeps to its cell in Ghostty")
struct GhosttySymbolCellTests {
    private let blank = "\u{A0}"

    @Test(
        "The space after a one-cell symbol becomes a no-break space",
        arguments: ["♥", "♠", "✓", "→", "①", "\u{E0A0}", "♥\u{FE0E}"])
    func spaceAfterSymbol(symbol: String) {
        #expect("A\(symbol)  B".keepingSymbolsInTheirCells() == "A\(symbol)\(blank) B")
    }

    @Test("The style between a symbol and its space is kept where it was")
    func acrossStyles() {
        let red = "\u{1B}[31m", plain = "\u{1B}[0m\u{1B}[48;5;7m"
        #expect("\(red)♥\(plain) │".keepingSymbolsInTheirCells() == "\(red)♥\(plain)\(blank)│")
    }

    @Test(
        "Nothing else is touched",
        arguments: [
            "plain text", "♥", "♥♥│", "│ ─ █ ● ▲ ", "👍 ", "❤️ ", "é ñ 漢 ",
            "\u{1B}[2X\u{100185}\u{1B}[1C ",  // an SF Symbol, given two cells
            "↵\u{1B}[1C ",  // a glyph given two cells, the cursor stepping over the second
            "\u{10EEEE}\u{305}\u{305}\u{305} ",  // a picture's cell
        ])
    func untouched(row: String) {
        #expect(row.keepingSymbolsInTheirCells() == row)
    }

    @Test("The row is as wide as it was, and a second pass changes nothing")
    func widthAndRepeat() {
        let row = "K♥ Q♦ ✓ → "
        let kept = row.keepingSymbolsInTheirCells()
        #expect(kept.strippedLength == row.strippedLength)
        #expect(kept.keepingSymbolsInTheirCells() == kept)
        #expect(kept != row)
    }
}
