//  🖥️ TUI — A Terminal UI framework for Swift
//  AlignedTextStyleTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing
import TUITesting

/// What a line of text is styled with ends where its words do: the blanks that centre it, or set it to the right, are
/// not the text's.
@MainActor @Suite struct AlignedTextStyleTests {
    /// The cells of the second line of `text`, nine wide, that are struck, underlined, or on a ground of their own.
    private func marked(_ text: Text, _ alignment: TextAlignment) -> [String] {
        let app = TestApp(width: 9, height: 3) { text.multilineTextAlignment(alignment) }
        let screen = app.screen
        let ground = screen.style(at: CellPoint(x: 8, y: 2))?.background
        return [0, 1].map { row in
            String((0..<9).map { column in
                guard let style = screen.style(at: CellPoint(x: column, y: row)) else { return "?" }
                return style.isStruckThrough || style.underline != nil || style.background != ground ? "#" : "."
            })
        }
    }

    nonisolated private static let alignments: [(TextAlignment, [String])] = [
        (.leading, ["#######..", "#####...."]), (.center, ["#######..", ".#####..."]), (.trailing, ["#######..", "..#####.."]),
    ]

    @Test(arguments: alignments) func `a whole text's line is as long as its words`(
        _ alignment: TextAlignment, _ expected: [String]
    ) {
        let text = Text("one two three")
        #expect(marked(text.strikethrough(), alignment) == expected, "struck")
        #expect(marked(text.underline(), alignment) == expected, "underlined")
        let ramp = LinearGradient(colors: [.red, .blue], startPoint: .leading, endPoint: .trailing)
        #expect(marked(text.underline().foregroundStyle(ramp), alignment) == expected, "underlined, in a gradient")
    }

    @Test(arguments: alignments) func `a run's line is as long as its words`(
        _ alignment: TextAlignment, _ expected: [String]
    ) {
        #expect(marked(Text("\(Text("one two three").strikethrough())\(Text(""))"), alignment) == expected, "all of it")
        var words = AttributedString("one two ")
        var last = AttributedString("three")
        last.backgroundColor = .red
        words.append(last)
        #expect(marked(Text(words), alignment) == [".........", expected[1]], "the last word")
    }
}
