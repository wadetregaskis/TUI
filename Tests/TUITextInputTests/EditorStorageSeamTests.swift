//  🖥️ TUI — A Terminal UI framework for Swift
//  EditorStorageSeamTests.swift
//
//  The editor's layout over each of its two kinds of text (B-CHUNK-7): a
//  `String` and a `TextBuffer`, edited, searched and wrapped side by side by
//  a test's editor that makes its edits as the editor's handler does, each
//  step checked against the other backing and against the text laid out
//  afresh.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@_spi(TextBuffer) @testable import TUITextInput

/// A test's editor over one ``EditorLayout``: a caret, the find bar's
/// matches, and the edits the editor's handler makes, without its binding.
/// What stage 4's buffer editor builds on.
@MainActor
final class SeamEditor {
    /// The layout of the text as it stands.
    private(set) var layout: EditorLayout
    /// The caret, as a UTF-8 offset.
    private(set) var caret = 0
    /// The find bar's matches, carried through each edit.
    private(set) var found: FindMatchSet?

    init(_ layout: EditorLayout) {
        self.layout = layout
    }

    /// The text as one string.
    var text: String { layout.storage.string }

    /// Puts the caret on the character edge at or before `offset`.
    func moveCaret(to offset: Int) {
        caret = layout.utf8Offset(of: layout.positions(ofUTF8: [min(max(0, offset), layout.storage.utf8Count)])[0])
    }

    /// Types `text` at the caret.
    func type(_ text: String) {
        replace(caret..<caret, with: text)
    }

    /// Takes out the character before the caret, or the line break.
    func backspace() {
        let position = layout.positions(ofUTF8: [caret])[0]
        guard position.line > 0 || position.column > 0 else { return }
        let start =
            position.column > 0
            ? TextEditorPosition(line: position.line, column: position.column - 1)
            : TextEditorPosition(line: position.line - 1, column: layout.lines[position.line - 1].count)
        replace(layout.utf8Offset(of: start)..<caret, with: "")
    }

    /// Takes out the character after the caret, or the line break.
    func delete() {
        let position = layout.positions(ofUTF8: [caret])[0]
        let line = layout.lines[position.line]
        guard position.column < line.count || position.line + 1 < layout.lines.count else { return }
        let end =
            position.column < line.count
            ? TextEditorPosition(line: position.line, column: position.column + 1)
            : TextEditorPosition(line: position.line + 1, column: 0)
        replace(caret..<layout.utf8Offset(of: end), with: "")
    }

    /// Searches for `query`, a slice of `bytes` at a time, as the find bar
    /// does over frames: `slices` of them, or to the end.
    func find(_ query: String, options: FindOptions = FindOptions(), bytes: Int, slices: Int = .max) {
        found = .unsearched(query, options: options, in: layout.storage)
        searchOn(bytes: bytes, slices: slices)
    }

    /// Searches on for the query, `slices` slices of `bytes`, or to the end.
    func searchOn(bytes: Int, slices: Int = .max) {
        guard var set = found else { return }
        var left = slices
        while !set.isComplete, left > 0 {
            set = set.searchingOn(bytes: bytes)
            left -= 1
        }
        found = set
    }

    /// The first row of each line at `width`, and the end.
    func rowStarts(width: Int) -> [Int] {
        layout.wrapped(width: width, tabWidth: .periodic(4)).rowStarts
    }

    /// Replaces the bytes `range`, which lie on characters' edges, with
    /// `text`, as a key does: the lines' edit spliced into the text, the
    /// layout made from the one before, the matches carried.
    func replace(_ range: Range<Int>, with text: String) {
        let ends = layout.positions(ofUTF8: [range.lowerBound, range.upperBound])
        var lines = EditedLines(layout.lines)
        lines.apply(
            TextEditorReplacement(
                from: ends[0], to: ends[1],
                with: text.split(separator: "\n", omittingEmptySubsequences: false).map { TextCharacters($0) }))
        guard let edit = layout.replacing(lines) else {
            Issue.record("a text of one kind of line break did not splice")
            return
        }
        apply(edit)
        caret = layout.utf8Offset(of: Self.position(after: ends[0], inserting: text))
    }

    /// Where the caret goes after `text` is put in at `start`: after its
    /// last line.
    private static func position(after start: TextEditorPosition, inserting text: String) -> TextEditorPosition {
        let pieces = text.split(separator: "\n", omittingEmptySubsequences: false)
        let column = (pieces.count == 1 ? start.column : 0) + TextCharacters(pieces[pieces.count - 1]).count
        return TextEditorPosition(line: start.line + pieces.count - 1, column: column)
    }

    /// Writes `step`, a byte edit of the text that leaves `result`, as an
    /// undo does: its lines spliced in and compared with `result`.
    ///
    /// - Returns: Whether the splice was `result`.
    func undo(_ step: TextEdit, leaving result: EditorStorage) -> Bool {
        guard let lines = layout.lines(after: step), let edit = layout.replacing(lines, known: result) else {
            return false
        }
        apply(edit)
        caret = step.offset + step.inserted.count
        return true
    }

    private func apply(_ edit: EditorLayout.Edit) {
        let carried = found.map { ($0, EditorMarkEdit(edit, from: layout)) }
        layout = layout.laidOut(edit, reusingStorage: false)
        found = carried.map { $0.0.carried(through: $0.1, to: layout) }
    }
}

@MainActor
@Suite("Editor storage: a layout over a String and over a TextBuffer")
struct EditorStorageSeamTests {
    typealias Random = FindMatchSetTests.Random

    /// The characters typed: letters of the query, a space, a line break,
    /// two bytes and four.
    static let alphabet: [Character] = ["a", "b", "c", " ", "\n", "é", "🙂", "a", "b"]

    /// A text of `lines` lines, each up to 80 bytes, some not ASCII, some
    /// holding a tab: long enough that a buffer of it has many chunks.
    static func document(lines: Int, ending: String, random: inout Random) -> String {
        (0..<lines).map { index in
            let words = (0..<random.below(12)).map { _ in random.text(1 + random.below(6), from: ["a", "b", "c", "é"]) }
            return (index.isMultiple(of: 9) ? "\t" : "") + words.joined(separator: " ")
        }.joined(separator: ending)
    }

    /// Checks `buffer`'s editor against `string`'s, and both against the
    /// text laid out afresh: the text, the lines and where they start, the
    /// line each of a few offsets is in, the matches, and the rows.
    static func check(_ string: SeamEditor, _ buffer: SeamEditor, _ label: String) {
        let comment = Comment(rawValue: label)
        #expect(buffer.text == string.text, comment)
        #expect(buffer.layout.storage.isBuffer && !string.layout.storage.isBuffer, comment)
        let fresh = EditorLayout(text: string.text)
        #expect(Array(string.layout.lines) == Array(fresh.lines), comment)
        #expect(Array(buffer.layout.lines) == Array(fresh.lines), comment)
        #expect((0..<buffer.layout.lines.count).map(buffer.layout.lineStart) == fresh.lines.starts, comment)
        #expect(buffer.layout.lineEnding == string.layout.lineEnding, comment)
        #expect(buffer.caret == string.caret, comment)
        let total = string.text.utf8.count
        for offset in [0, total / 3, total / 2, total - 1, total, total + 5] {
            #expect(
                buffer.layout.line(containingUTF8Offset: offset) == fresh.line(containingUTF8Offset: offset),
                "\(label), offset \(offset)")
        }
        if let found = string.found {
            #expect(buffer.found?.utf8 == found.utf8, comment)
            #expect(found.utf8 == FindMatchSet(query: found.query, options: FindOptions(), text: string.text).utf8, comment)
        }
        for width in [7, 30] {
            #expect(buffer.rowStarts(width: width) == fresh.rowStarts(width: width, tabWidth: .periodic(4)), comment)
            #expect(string.rowStarts(width: width) == buffer.rowStarts(width: width), comment)
        }
    }

    @Test(
        "Typing, deleting, finding and wrapping read the same over a buffer as over a String",
        arguments: [(UInt64(1), "\n"), (2, "\n"), (3, "\r\n"), (4, "\r")])
    func differential(seed: UInt64, ending: String) {
        var random = Random(state: seed)
        let text = Self.document(lines: 400, ending: ending, random: &random)
        let string = SeamEditor(EditorLayout(text: text))
        let buffer = SeamEditor(EditorLayout(buffer: TextBuffer(text)))
        #expect(buffer.layout.hasOneLineEnding && buffer.layout.lineEnding == ending)
        for editor in [string, buffer] { editor.find("ab", bytes: 2_000) }
        for step in 0..<160 {
            let offset = random.below(text.utf8.count + 100)
            let typed = random.text(1 + random.below(4), from: Self.alphabet)
            let kind = random.below(5)
            for editor in [string, buffer] {
                if kind == 0 { editor.moveCaret(to: offset) }
                switch kind {
                case 0, 1: editor.type(typed)
                case 2: editor.backspace()
                case 3: editor.delete()
                default: editor.moveCaret(to: offset)
                }
            }
            if step.isMultiple(of: 20) { Self.check(string, buffer, "seed \(seed), step \(step)") }
        }
        Self.check(string, buffer, "seed \(seed), at the end")
    }

    @Test("An undo's byte edit splices into a buffer's lines and is compared with the text it leaves")
    func undoSplice() throws {
        var random = Random(state: 7)
        let text = Self.document(lines: 300, ending: "\n", random: &random)
        let string = SeamEditor(EditorLayout(text: text))
        let buffer = SeamEditor(EditorLayout(buffer: TextBuffer(text)))
        for editor in [string, buffer] {
            editor.moveCaret(to: text.utf8.count / 2)
            editor.find("ab", bytes: 1_000)
        }
        let before = (string: string.layout.storage, buffer: buffer.layout.storage)
        for editor in [string, buffer] { editor.type("x\nyé") }
        // The step back, as the undo history keeps it: bytes, not lines.
        let step = TextEdit(from: string.text, to: before.string.string)
        #expect(string.undo(step, leaving: before.string))
        #expect(buffer.undo(step, leaving: before.buffer))
        Self.check(string, buffer, "undone")
        #expect(buffer.text == text)
        // A text the step does not leave is refused, as a String's is.
        #expect(!buffer.undo(TextEdit(offset: 0, removed: [], inserted: Array("z".utf8)), leaving: before.buffer))
    }

    @Test("A buffer's kinds of line break are a String's", arguments: ["a\nb\nc", "a\r\nb\r\n", "a\rb", "a\nb\r\nc", "a\rb\nc", "", "\r"])
    func lineBreakKinds(text: String) {
        let kinds = EditorLayout.lineBreakKinds(of: TextBuffer(text))
        let breaks = EditorLayout.lineBreaks(in: text)
        #expect(kinds.ending == breaks.ending)
        #expect(kinds.isUniform == breaks.isUniform)
    }

    @Test("A text of mixed line breaks is not spliced, over either backing")
    func mixedBreaks() {
        let text = "one\ntwo\r\nthree"
        for layout in [EditorLayout(text: text), EditorLayout(buffer: TextBuffer(text))] {
            #expect(!layout.hasOneLineEnding)
            var lines = EditedLines(layout.lines)
            lines.apply(TextEditorReplacement(line: 0, columns: 0..<0, with: TextCharacters("x")))
            #expect(layout.replacing(lines) == nil)
        }
    }
}
