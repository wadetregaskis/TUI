//  🖥️ TUI — A Terminal UI framework for Swift
//  TextWrappingFoldWhitespaceTests.swift
//
//  `TextWrapping.foldRemainder` must preserve non-breaking spaces, tabs, and
//  CJK ideographic spaces just as `wrapParagraph` preserves them as content.
//
//  Created by LAYERED.work
//  License: MIT

import Testing

@testable import TUIFoundation

@MainActor
@Suite("TextWrapping Fold Non-Space Whitespace")
struct TextWrappingFoldWhitespaceTests {
    @Test("Folding keeps leading non-breaking space after a newline")
    func preservesLeadingNBSP() {
        #expect(
            TextWrapping.fit("hello\n\u{00A0}world\nmore", width: 20, maxLines: 2)
                == ["hello", "\u{00A0}world more…"])
    }

    @Test("Folding keeps leading tab after a newline")
    func preservesLeadingTab() {
        #expect(
            TextWrapping.fit("hello\n\tworld\nmore", width: 20, maxLines: 2)
                == ["hello", "\tworld more…"])
    }

    @Test("Folding preserves ideographic space following a soft wrap break")
    func preservesIdeographicSpaceAfterBreak() {
        let lines = TextWrapping.fit("hello \u{3000}world more", width: 7, maxLines: 2)
        #expect(lines.count == 2)
        #expect(lines[1].hasPrefix("\u{3000}"), "expected preserved ideographic space, got \(lines)")
    }
}
