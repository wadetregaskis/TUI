//  🖥️ TUI — A Terminal UI framework for Swift
//  PaintedOverBackgroundTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore

/// `String.paintedOver(background:)`, spelled out: where the background goes,
/// and that nothing else in the line changes.
@Suite("A line painted over a background")
struct PaintedOverBackgroundTests {

    /// A line, and the same line with `▮` where the background goes.
    private static let lines: [(line: String, painted: String)] = [
        ("", ""),
        ("plain", "▮plain"),
        ("日本 é 👩‍👩‍👧", "▮日本 é 👩‍👩‍👧"),
        // Nothing after the last visible cell, and nothing where none is visible.
        ("\u{1B}[31mred\u{1B}[0m", "\u{1B}[31m▮red\u{1B}[0m"),
        ("\u{1B}[31m\u{1B}[0m", "\u{1B}[31m\u{1B}[0m"),
        // Again after every sequence that leaves none in force, whatever it says.
        ("a\u{1B}[1mb\u{1B}[0mc", "▮a\u{1B}[1m▮b\u{1B}[0m▮c"),
        // Its own, stated as an index, a palette entry or a colour, stays.
        ("\u{1B}[41mown\u{1B}[0m", "\u{1B}[41mown\u{1B}[0m"),
        ("\u{1B}[38;5;9;48;5;4mown\u{1B}[49mnot", "\u{1B}[38;5;9;48;5;4mown\u{1B}[49m▮not"),
        ("\u{1B}[48;2;1;2;3mown\u{1B}[1mown", "\u{1B}[48;2;1;2;3mown\u{1B}[1mown"),
        ("日\u{1B}[41m本\u{1B}[m語", "▮日\u{1B}[41m本\u{1B}[m▮語"),
        // An escape that is no style is stepped over whole: a link, whose address isn't text.
        ("\u{1B}]8;;https://a.b/é\u{1B}\\link\u{1B}]8;;\u{7}", "\u{1B}]8;;https://a.b/é\u{1B}\\▮link\u{1B}]8;;\u{7}"),
        ("\u{1B}[2Cx", "\u{1B}[2C▮x"),
        // Malformed: ended by a character of several bytes, which it takes whole.
        ("\u{1B} 日b", "\u{1B} 日▮b"),
        // Cut short.
        ("a\u{1B}[4", "▮a\u{1B}[4"),
        ("a\u{1B}", "▮a\u{1B}"),
    ]

    @Test("The background goes before each run that has none", arguments: lines)
    func placed(line: String, painted: String) {
        let background = "\u{1B}[48;5;200m"
        #expect(line.paintedOver(background: background) == painted.replacing("▮", with: background))
        #expect(line.paintedOver(background: "") == line)
    }
}
