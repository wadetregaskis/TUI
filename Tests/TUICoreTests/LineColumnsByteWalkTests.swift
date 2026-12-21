//  🖥️ TUI — A Terminal UI framework for Swift
//  LineColumnsByteWalkTests.swift
//
//  A line's columns read from its bytes answer as the segment walk answers,
//  for the lines the byte walk reads and the ones it hands back.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore

@Suite("A line's columns read from its bytes")
struct LineColumnsByteWalkTests {

    private static let esc = "\u{1B}"

    /// Lines of every kind: a canvas's quadrant and braille rows, box drawing,
    /// fields stated, cleared by a reset and by a 49, reversed, an OSC 8 link,
    /// a charset escape, a lone escape at the end, and lines the byte walk hands
    /// back (a combining mark, a wide glyph, an emoji, a tab).
    private static let lines: [String] = [
        "",
        "plain text",
        "\(esc)[0;48;2;5;10;5m   \(esc)[0;38;2;40;160;40m▐\(esc)[0;48;2;40;160;40m   \(esc)[48;2;170;120;30m ▌\(esc)[0m",
        "\(esc)[38;5;208m⣿⡇⠀⢸\(esc)[0m  \(esc)[49m ab \(esc)[7m rev \(esc)[27;48;5;17m x",
        "┌─┐│ │└─┘\(esc)[1;4:3m▀▄█\(esc)[m░▒▓",
        "\(esc)]8;;https://example.com/ü\u{07}link\(esc)]8;;\u{07} after",
        "\(esc)(Bcharset\(esc)[0m\(esc)",
        "e\u{301} combining after ASCII",
        "▌\u{FE0F} a selector after a block",
        "wide 漢字 here",
        "emoji 👍🏽 here",
        "tab\there",
        "\(esc)[48;2;1;2;3m" + String(repeating: "▐▌", count: 60),
    ]

    @Test("Every question asked of a line answers as the segment walk does", arguments: [0, 3, 12, 40, 130])
    func sameAsSegments(width: Int) {
        for line in Self.lines {
            let look = line.columnsBySegments(width: width, beyondTheEnd: String.CellLook?.none) { _, state, glyph in
                String.CellLook(glyph: glyph, state: state)
            }
            #expect(line.columnsLook(width: width) == look, "\(line.debugDescription)")
            let left = line.columnsBySegments(width: width, beyondTheEnd: true) { stated, state, _ in
                !stated && !state.reversesVideo
            }
            #expect(line.columnsLeavingFieldToPainter(width: width) == left, "\(line.debugDescription)")
            let shown = line.columnsBySegments(width: width, beyondTheEnd: SGRState.Colour?.none) { stated, state, _ in
                if state.reversesVideo { return state.foregroundColour ?? SGRState.Colour.terminalForegroundField }
                return stated ? state.backgroundColour ?? SGRState.Colour.statedTerminalField : nil
            }
            #expect(line.columnsFieldShown(width: width) == shown, "\(line.debugDescription)")
        }
    }
}
