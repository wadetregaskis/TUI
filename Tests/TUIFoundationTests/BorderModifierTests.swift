//  🖥️ TUI — A Terminal UI framework for Swift
//  BorderModifierTests.swift
//
//  Created by LAYERED.work
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUITestSupport

// MARK: - BorderModifier Tests

@MainActor
@Suite("BorderModifier Tests")
struct BorderModifierTests {

    @Test(".border() renders with top and bottom borders")
    func borderModifierRenders() {
        let buffer = renderToBuffer(Text("Test").border(style: .line), context: makeBareRenderContext())

        // Top border + content + bottom border
        #expect(buffer.height == 3)
        #expect(buffer.lines[0].contains("┌"))
        #expect(buffer.lines[1].contains("Test"))
        #expect(buffer.lines[2].contains("└"))
    }

    @Test(".border() with empty content returns empty")
    func borderModifierEmptyContent() {
        let buffer = renderToBuffer(EmptyView().border(style: .line), context: makeBareRenderContext())

        #expect(buffer.isEmpty)
    }

    @Test(
        ".border() uses each style's corner characters",
        arguments: [
            (BorderStyle.line, "┌", "┐", "└", "┘"),
            (.doubleLine, "╔", "╗", "╚", "╝"),
            (.rounded, "╭", "╮", "╰", "╯"),
            (.heavy, "┏", "┓", "┗", "┛"),
        ]
    )
    func borderModifierStyleCorners(
        style: BorderStyle, topLeft: String, topRight: String, bottomLeft: String, bottomRight: String
    ) {
        let lines = renderedLines(Text("X").border(style: style))
        #expect(lines[0].hasPrefix(topLeft))
        #expect(lines[0].hasSuffix(topRight))
        #expect(lines[lines.count - 1].hasPrefix(bottomLeft))
        #expect(lines[lines.count - 1].hasSuffix(bottomRight))
    }

    @Test(".border() adds 2 to content width: the two lines, and no padding (2026-11-17)")
    func borderModifierWidthOverhead() {
        let lines = renderedLines(Text("ABCDE").border(style: .line))

        // Content "ABCDE" = 5, + 2 for borders = 7
        #expect(lines[0].count == 7)
    }

    @Test(".border() puts no blank cell inside its line; padding before it does")
    func borderModifierContentPadding() {
        let bare = renderedLines(Text("Hi").border(style: .line))
        #expect(bare[1] == "│Hi│")

        // `.padding(.horizontal, 1)` is the look `.border()` had until 2026-11-17.
        let padded = renderedLines(Text("Hi").padding(.horizontal, 1).border(style: .line))
        #expect(padded[1] == "│ Hi │")
    }
}
