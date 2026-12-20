//  🖥️ TUI — A Terminal UI framework for Swift
//  WrappedRowsLazyTests.swift
//
//  A document's rows counted for every line and laid out only for the lines
//  a frame reaches: the counts are the walk's, and a frame of a long
//  document lays out the lines it draws, not the document.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUITextInput

@MainActor
@Suite("Wrapped rows: counted for every line, laid out as reached")
struct WrappedRowsLazyTests {
    typealias Frames = EditorLayoutTests.Frames
    typealias Box = EditorLayoutTests.Box

    /// Lines of words and runs of spaces of every length, from a seed: what
    /// a row may break in, at, before and after.
    static func lines(seed: UInt64, count: Int) -> [String] {
        var state = seed
        func next(_ bound: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((state >> 33) % UInt64(bound))
        }
        return (0..<count).map { _ in
            var line = ""
            for _ in 0..<next(12) {
                line += String(repeating: " ", count: next(4)) + String(repeating: "w", count: next(14))
            }
            return line
        }
    }

    @Test("A line's rows, counted without laying it out, are as many as its layout has", arguments: 1...14)
    func countsAreTheWalks(width: Int) {
        let special = ["", " ", "a", "    ", "a\tb c", "é é é é é", "日本語のテキスト", "a\u{0B}b", "a\u{0C}b", "ab  ", "  ab", "tab at the end\t"]
        for line in Self.lines(seed: UInt64(width), count: 400) + special {
            let characters = TextCharacters(line)
            let walked = SoftWrapLayout(characters, width: width, tabWidth: .periodic(4)).rowCount
            let counted = SoftWrapLayout.rowCount(of: characters, width: width, tabWidth: .periodic(4))
            #expect(counted == walked, "\(line.debugDescription) at \(width)")
        }
    }

    @Test("A document's rows start where its lines, each laid out, put them", arguments: [1, 2, 5, 9, 40])
    func rowStartsAreTheLayouts(width: Int) {
        let lines = Self.lines(seed: 7, count: 300).map(TextCharacters.init)
        let rows = WrappedRows(lines: lines, width: width, tabWidth: .periodic(4))
        var start = 0
        for (index, line) in lines.enumerated() {
            #expect(rows.rowStarts[index] == start)
            let layout = SoftWrapLayout(line, width: width, tabWidth: .periodic(4))
            #expect(rows.lines[index] == layout)
            start += layout.rowCount
        }
        #expect(rows.rowCount == start)
    }

    /// A long document in an editor of a few rows.
    static let document = lines(seed: 3, count: 2_000).joined(separator: "\n")

    /// The lines the handler's wrapping has laid out.
    static func laidOut(by handler: TextEditorHandler?) -> Int? {
        handler?.cachedLayout?.wrappings.map(\.rows.lines.madeCount).max()
    }

    @Test("A frame lays out the lines it draws, not the document; a resize, the lines at the new width")
    func framesLayOutTheirLines() throws {
        let frames = Frames(width: 30, height: 8)
        let box = Box(Self.document)
        let editor = TextEditor(text: Binding(get: { box.value }, set: { box.value = $0 }))
        _ = frames.pass { renderToBuffer(editor, context: frames.context) }
        _ = frames.pass { renderToBuffer(editor, context: frames.context) }
        let handler = try #require(frames.handler)
        let first = try #require(Self.laidOut(by: handler))
        #expect(first > 0 && first <= 16, "laid out \(first) of 2,000 lines")

        var narrower = frames.context
        narrower.availableWidth = 21
        _ = frames.pass { renderToBuffer(editor, context: narrower) }
        let resized = try #require(Self.laidOut(by: handler))
        #expect(resized > 0 && resized <= 16, "laid out \(resized) of 2,000 lines at the new width")
    }
}
