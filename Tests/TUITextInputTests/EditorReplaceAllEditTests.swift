//  🖥️ TUI — A Terminal UI framework for Swift
//  EditorReplaceAllEditTests.swift
//
//  Replace All's edit made from the matches' bytes is the edit made of the
//  lines, and makes no line without a match.
//
//  Created by Wade Tregaskis
//  License: MIT

import Synchronization
import Testing

@testable import TUIFoundation
@testable import TUITestSupport
@_spi(TextBuffer) @testable import TUITextInput

@MainActor
@Suite("Replace All's edit, made from bytes")
struct EditorReplaceAllEditTests {
    /// The edit made in the lines, as every Replace All's once was.
    private func editOfLines(
        _ layout: EditorLayout, replacing matches: [Range<Int>], with replacement: String
    ) -> EditorLayout.Edit? {
        let ends = layout.positions(ofUTF8: matches.flatMap { [$0.lowerBound, $0.upperBound] })
        let inserted = replacement.split(omittingEmptySubsequences: false) { $0 == "\n" || $0 == "\r\n" || $0 == "\r" }
            .map { TextCharacters($0) }
        var lines = EditedLines(layout.lines)
        lines.apply(
            descending: matches.indices.reversed().map {
                TextEditorReplacement(from: ends[$0 * 2], to: ends[$0 * 2 + 1], with: inserted)
            })
        return layout.replacing(lines)
    }

    private func bytes(_ lines: [TextCharacters]) -> [[UInt8]] { lines.map { Array($0.string.utf8) } }

    @Test("Random texts and matches give the same edit, and the same layout after it", arguments: [1, 2, 3] as [UInt64])
    func sameEdit(seed: UInt64) throws {
        var random = SplitMix64(seed: seed)
        let pieces = ["a", "b", "ab", " ", "é", "e\u{301}", "\u{301}", "日", "👍🏽", "🇺", "🇸", "\u{1B}[1m", "BREAK", "BREAK"]
        var spliced = 0
        for _ in 0..<1_500 {
            let ending = ["\n", "\r\n", "\r"].randomElement(using: &random)!
            let text = (0..<Int.random(in: 0...30, using: &random))
                .map { _ in pieces.randomElement(using: &random)! }.joined().replacing("BREAK", with: ending)
            let layout = EditorLayout(text: text)
            // Runs of whole characters, never a break: what a query finds.
            var matches: [Range<Int>] = []
            var offset = 0
            for character in text {
                let next = offset + character.utf8.count
                if !character.isNewline, Int.random(in: 0..<3, using: &random) == 0 {
                    if let last = matches.last, last.upperBound == offset, Bool.random(using: &random) {
                        matches[matches.count - 1] = last.lowerBound..<next
                    } else {
                        matches.append(offset..<next)
                    }
                }
                offset = next
            }
            guard !matches.isEmpty else { continue }
            let replacement = ["", "x", "ab", "a", "é", "\u{301}", "🇸", "日本", "\n", "a\r\nb"].randomElement(using: &random)!
            let edit = layout.edit(replacing: matches, with: replacement)
            guard !replacement.contains(where: \.isNewline) else {
                #expect(edit == nil, "a break is made of the lines")
                continue
            }
            let made = try #require(edit)
            let expected = try #require(editOfLines(layout, replacing: matches, with: replacement))
            let comment: Comment = "\(text.debugDescription), \(matches) with \(replacement.debugDescription)"
            #expect(Array(made.text.utf8) == Array(expected.text.utf8), comment)
            #expect(made.isUnchanged == expected.isUnchanged, comment)
            #expect([made.replaced, made.replacement] == [expected.replaced, expected.replacement], comment)
            #expect(bytes(made.lines) == bytes(expected.lines), comment)
            #expect([made.lineStarts, made.characterStarts] == [expected.lineStarts, expected.characterStarts], comment)
            #expect([made.byteShift, made.characterShift] == [expected.byteShift, expected.characterShift], comment)
            let after = layout.laidOut(made, reusingStorage: false)
            let fresh = EditorLayout(text: made.text)
            #expect(bytes(Array(after.lines)) == bytes(Array(fresh.lines)), comment)
            #expect(after.lines.starts == fresh.lines.starts, comment)
            #expect(after.characterStarts == fresh.characterStarts, comment)
            spliced += 1
        }
        #expect(spliced > 500, "only \(spliced) edits compared")
    }

    @Test("A text of mixed breaks, a buffer's and a match across a break are made of the lines")
    func madeOfLines() {
        #expect(EditorLayout(text: "a\nb\r\na").edit(replacing: [0..<1], with: "x") == nil)
        #expect(EditorLayout(storage: .buffer(TextBuffer("a\nb"))).edit(replacing: [0..<1], with: "x") == nil)
        #expect(EditorLayout(text: "a\nb\nc").edit(replacing: [0..<3], with: "x") == nil)
    }

    @Test("Through an editor, below its first line: taken, refused, taken as something else, and hidden", arguments: [0, 1, 2, 3])
    func throughAnEditor(way: Int) throws {
        let text = "one\ntwo cat\nthree\ncat four\nfive"
        let replaced = "one\ntwo döggy\nthree\ndöggy four\nfive"
        let kept = Mutex(text)
        let binding = Binding(
            get: { kept.withLock { $0 } },
            set: { new in
                if way != 1 { kept.withLock { $0 = way == 2 ? new + "!" : new } }
            })
        let context = makeRenderContext(width: 30, height: 8)
        let view = TextEditor(text: binding).redacted(reason: way == 3 ? .placeholder : [])
        _ = renderToBuffer(view, context: context)
        let handler = try #require(
            context.environment.focusManager?.activeSection?.focusables.compactMap { $0 as? TextEditorHandler }.first)
        #expect((handler.hidingGlyph != nil) == (way == 3))
        let matches = FindMatchSet(query: "cat", options: FindOptions(), text: text).utf8
        let wasTaken = handler.replace(matches, with: "döggy")
        if way != 2 { #expect(wasTaken == (way != 1)) }
        #expect(kept.withLock { $0 } == [replaced, text, replaced + "!", replaced][way])
        let drawn = renderToBuffer(view, context: context)
        let fresh = renderToBuffer(view, context: makeRenderContext(width: 30, height: 8))
        #expect(drawn.lines.map(\.stripped) == fresh.lines.map(\.stripped), "as an editor new to the text draws it")
    }

    @Test("Two matches a long text apart make only their own lines")
    func makesTheirLines() throws {
        let between = String(repeating: "a line — of text\n", count: 5_000)
        let text = "cat\n" + between + "cat\n"
        let layout = EditorLayout(text: text)
        let matches = FindMatchSet(query: "cat", options: FindOptions(), text: text).utf8
        #expect(matches.count == 2)
        let made = Mutex(0)
        let edit = EditorLines.$madeReporter.withValue(TaskLocalReporter { made.withLock { $0 += 1 } }) {
            layout.edit(replacing: matches, with: "döggy")
        }
        #expect(try #require(edit).text == "döggy\n" + between + "döggy\n")
        let count = made.withLock { $0 }
        #expect(count <= 4, "made \(count) lines")
    }
}
