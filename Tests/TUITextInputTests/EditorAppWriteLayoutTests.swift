//  🖥️ TUI — A Terminal UI framework for Swift
//  EditorAppWriteLayoutTests.swift
//
//  A text the app writes over a TextEditor's — a binding that hands back a new
//  string for each key — laid out from the layout before it: the lines its
//  change reached made again and wrapped, the rest kept (EDITOR-REWRAP). Each
//  checked against the text laid out afresh, which it stands in for.
//
//  Created by Wade Tregaskis
//  License: MIT

import Synchronization
import Testing

@testable import TUIApp
@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUITextInput

@MainActor
@Suite("Editor layout: a text the app writes, spliced in")
struct EditorAppWriteLayoutTests {
    /// The widths each layout is wrapped at: a line's many rows, and a few.
    static let widths = [7, 3]
    static let tabWidth = TabWidth.periodic(4)

    /// Checks `layout` against `text` laid out afresh: its text byte for byte,
    /// its lines, breaks and starts, and its rows at ``widths``.
    static func expectSame(_ layout: EditorLayout, as text: String, _ comment: Comment) {
        let fresh = EditorLayout(text: text)
        #expect(Array(layout.text.utf8) == Array(fresh.text.utf8), comment)
        #expect(layout.lines == fresh.lines, comment)
        #expect(layout.lines.map { Array($0.string.utf8) } == fresh.lines.map { Array($0.string.utf8) }, comment)
        #expect(layout.lineEnding == fresh.lineEnding, comment)
        #expect(layout.hasOneLineEnding == fresh.hasOneLineEnding, comment)
        #expect(layout.lines.starts == fresh.lines.starts, comment)
        #expect(layout.characterStarts == fresh.characterStarts, comment)
        for width in widths {
            let kept = layout.wrapped(width: width, tabWidth: tabWidth)
            let anew = fresh.wrapped(width: width, tabWidth: tabWidth)
            #expect(kept.lines == anew.lines, "\(comment) at \(width)")
            #expect(kept.rowStarts == anew.rowStarts, "\(comment) at \(width)")
        }
    }

    /// `before` laid out and wrapped, then `after` written over it: the layout
    /// the splice leaves, or `nil` where it is laid out afresh.
    static func written(_ before: String, _ after: String, reusingStorage: Bool) -> EditorLayout? {
        let layout = EditorLayout(text: before)
        for width in widths { _ = layout.wrapped(width: width, tabWidth: tabWidth) }
        guard let edit = layout.edit(writing: .string(after)) else { return nil }
        return layout.laidOut(edit, reusingStorage: reusingStorage)
    }

    /// A long line, wrapping many times at any width the editor is given.
    nonisolated static let longLine = String(repeating: "word é 語 👍🏽 ", count: 400)

    /// The texts written over: prose by LF, CRLF and CR; characters of more
    /// than one byte, combining marks, flags, emoji with modifiers, wide
    /// ones, tabs; a very long line; a one-line text; an empty one.
    nonisolated static let texts = [
        (1...30).map { "line \($0) of a note, long enough to wrap at seven" }.joined(separator: "\n"),
        "alpha\r\nbeta é\r\n\r\ngamma 語 delta\r\nend",
        "one\rtwo three\r\rfour",
        "é\ne\u{301}x 🇦🇺\tz\n語語語語\n👩‍👩‍👧 family\n\u{301}starts with a mark",
        "short\n" + longLine + "\nafter",
        "one line only, a little long",
        "",
    ]

    /// A change to `text` at a fraction of it through: a String's edit, so
    /// every text made is the one an app would write.
    nonisolated static func changed(_ text: String, at fraction: Double, removing count: Int, inserting inserted: String) -> String {
        var scalars = Array(text.unicodeScalars)
        let start = min(scalars.count, Int(Double(scalars.count) * fraction))
        let end = min(scalars.count, start + count)
        scalars.replaceSubrange(start..<end, with: inserted.unicodeScalars)
        var made = String.UnicodeScalarView()
        made.append(contentsOf: scalars)
        return String(made)
    }

    /// The changes made to every text: typing, deleting, a line break put in
    /// or taken out, a paste across lines, a combining mark that joins the
    /// character before it, half a flag, a joiner, the ends.
    nonisolated static let changes: [(String, @Sendable (String) -> String)] = [
        ("a character typed in the middle", { changed($0, at: 0.5, removing: 0, inserting: "x") }),
        ("a word typed at a line's start", { text in
            guard let newline = text.utf8.firstIndex(of: 0x0A) else { return "typing " + text }
            let at = text.utf8.index(after: newline)
            return String(text[..<at]) + "typing 12 " + String(text[at...])
        }),
        ("a character deleted", { changed($0, at: 0.4, removing: 1, inserting: "") }),
        ("a line broken", { changed($0, at: 0.3, removing: 0, inserting: "\n") }),
        ("a CRLF put in", { changed($0, at: 0.3, removing: 0, inserting: "\r\n") }),
        ("a paste across lines", { changed($0, at: 0.2, removing: 0, inserting: "pasted\nlines of\n\ntext") }),
        ("a span across lines deleted", { changed($0, at: 0.2, removing: 60, inserting: "") }),
        ("a span across lines replaced", { changed($0, at: 0.6, removing: 25, inserting: "new\nwords") }),
        ("a combining mark", { changed($0, at: 0.5, removing: 0, inserting: "\u{301}") }),
        ("half a flag", { changed($0, at: 0.5, removing: 0, inserting: "🇺") }),
        ("a joiner", { changed($0, at: 0.5, removing: 0, inserting: "\u{200D}") }),
        ("emoji and wide characters", { changed($0, at: 0.7, removing: 2, inserting: "👍🏽語\t語") }),
        ("text added at the end", { $0 + " and more\nlines" }),
        ("text added at the start", { "first\n" + $0 }),
        ("the last character deleted", { String($0.unicodeScalars.dropLast()) }),
        ("the first character deleted", { String($0.unicodeScalars.dropFirst()) }),
        ("every line replaced", { _ in "something else\nentirely" }),
        ("everything deleted", { _ in "" }),
        ("nothing changed", { $0 }),
    ]

    @Test("A text written over another is laid out as the text laid out afresh, line for line and row for row")
    func writesMatchAFreshLayout() {
        var spliced = 0
        for (textIndex, text) in Self.texts.enumerated() {
            for (name, change) in Self.changes {
                let after = change(text)
                for reusingStorage in [false, true] {
                    let comment: Comment = "text \(textIndex), \(name), reusing \(reusingStorage)"
                    guard let layout = Self.written(text, after, reusingStorage: reusingStorage) else { continue }
                    spliced += 1
                    Self.expectSame(layout, as: after, comment)
                    // Only the lines the change reached were wrapped again;
                    // no change is the layout before, wrapped at both widths.
                    #expect(layout.wrapsMade == (after == text ? Self.widths.count : 0), comment)
                }
            }
        }
        // Not a pass by laying everything out afresh: most changes splice.
        #expect(spliced >= 2 * 80, "spliced \(spliced)")
    }

    @Test("A change to a long text's middle line splices; a text replaced whole is laid out afresh")
    func whatSplices() throws {
        let text = Self.texts[0]
        let typed = try #require(Self.changes.first { $0.0 == "a word typed at a line's start" }?.1)
        #expect(Self.written(text, typed(text), reusingStorage: true) != nil)
        #expect(Self.written(text, "something else\nentirely", reusingStorage: true) == nil)
        // A break of another kind put in: the text's breaks are mixed now.
        #expect(Self.written(text, Self.changed(text, at: 0.5, removing: 0, inserting: "\r"), reusingStorage: true) == nil)
        // Half a CRLF taken: an LF left beside CRLFs.
        let crlf = Self.texts[1]
        let cr = try #require(crlf.utf8.firstIndex(of: 0x0D))
        let halved = String(crlf[..<cr]) + String(crlf[crlf.utf8.index(after: cr)...])
        #expect(Self.written(crlf, halved, reusingStorage: true) == nil)
    }

    /// The pieces random writes put in: line breaks, characters of more than
    /// one byte, marks that join what is before them. `"\n"` stands for the
    /// text's own line break, so a run keeps one kind and goes on splicing;
    /// a break of another kind comes now and then (``foreignBreaks``).
    nonisolated static let pieces = [
        "a", "word ", "\n", "é", "\u{301}", "🇦", "🇺", "👍", "\u{1F3FD}", "\u{200D}", "語", "\t",
        "two\nlines", String(repeating: "long ", count: 40),
    ]

    /// Every kind of line break: one of these, put in at random, can mix a
    /// text's breaks, which it then lays out afresh.
    nonisolated static let foreignBreaks = ["\n", "\r\n", "\r"]

    /// Many writes in a row, each laid out from the layout the last left, so
    /// a drift in what is kept would show: every one checked afresh.
    @Test("Random writes, each made from the last one's layout, match a fresh layout every time", arguments: 0..<4)
    func randomWrites(seed: UInt64) {
        var random = SplitMix64(seed: seed &+ 0x5EED)
        var total = 0
        for (textIndex, start) in Self.texts.enumerated() {
            var text = start
            var layout = EditorLayout(text: text)
            var spliced = 0
            for step in 0..<120 {
                for width in Self.widths { _ = layout.wrapped(width: width, tabWidth: Self.tabWidth) }
                let count = text.unicodeScalars.count
                let at = count == 0 ? 0 : Double(Int.random(in: 0...count, using: &random)) / Double(max(1, count))
                let removing = Int.random(in: 0...3, using: &random) == 0 ? Int.random(in: 0...40, using: &random) : 0
                let piece =
                    Int.random(in: 0..<40, using: &random) == 0
                    ? Self.foreignBreaks[Int.random(in: 0..<3, using: &random)]
                    : Self.pieces[Int.random(in: 0..<Self.pieces.count, using: &random)]
                        .replacing("\n", with: layout.lineEnding)
                let after = Self.changed(text, at: at, removing: removing, inserting: piece)
                if let edit = layout.edit(writing: .string(after)) {
                    layout = layout.laidOut(edit, reusingStorage: step.isMultiple(of: 2))
                    spliced += 1
                } else {
                    layout = EditorLayout(text: after)
                }
                text = after
                Self.expectSame(layout, as: text, "text \(textIndex), seed \(seed), step \(step)")
                // A text whose breaks are mixed is laid out afresh from then
                // on: the run starts over, to go on splicing.
                if !layout.hasOneLineEnding { (text, layout) = (start, EditorLayout(text: start)) }
            }
            total += spliced
        }
        // Not a pass by laying everything out afresh: most writes splice.
        #expect(total >= Self.texts.count * 120 * 2 / 3, "seed \(seed): spliced \(total)")
    }

    // MARK: - The editor

    /// An app that writes a new string over the editor's text at each frame,
    /// as Stress's `text-editor-typing` does, with the editor focused: its
    /// layout is made from the one before, and wraps no line but the one
    /// changed. Until EDITOR-REWRAP each frame laid all ten thousand lines out
    /// afresh and wrapped every one.
    @Test("An app's write to a long text lays nothing out whole and keeps every other line's rows")
    func appWritesLayNothingOut() throws {
        let frames = EditorLayoutTests.Frames(width: 30, height: 8)
        let box = EditorLayoutTests.Box(EditorUndoLayoutTests.tenThousandLines)
        let page = EditorLayoutTests.Beside(text: box)
        for _ in 0..<2 { _ = frames.pass { renderToBuffer(page, context: frames.context) } }
        let handler = try #require(frames.handler)
        handler.moveCursor(toLine: 9_000, column: 4)
        let count = Mutex(0)
        EditorLayout.$buildReporter.withValue(TaskLocalReporter { count.withLock { $0 += 1 } }) {
            for tick in 0..<5 {
                var lines = box.value.split(separator: "\n", omittingEmptySubsequences: false)
                lines[5_000] = "typing \(tick) " + lines[5_000]
                box.value = lines.joined(separator: "\n")
                _ = frames.pass { renderToBuffer(page, context: frames.context) }
            }
        }
        let built = count.withLock { $0 }
        #expect(built == 0, "the document was laid out whole again")
        let layout = handler.layout()
        #expect(layout.wrapsMade == 0, "a write's layout kept the rows of every line it did not change")
        Self.expectSame(layout, as: box.value, "after the writes")
        // The caret, after the change, stayed on its line.
        #expect(handler.cursorLine == 9_000)
        #expect(handler.cursorColumn == 4)
    }

    /// The same in a redacted editor, which draws its text hidden: the hidden
    /// layout is carried through the write too, as through a key
    /// (TEXTIN-18). Until HUNT-EDITOR-WRITES each write laid the hidden text
    /// out whole, a `Character` at a time.
    @Test("An app's write to a long redacted text lays neither its text nor the hidden one out whole")
    func appWritesIntoAHiddenTextLayNothingOut() throws {
        let frames = EditorLayoutTests.Frames(width: 30, height: 8)
        let box = EditorLayoutTests.Box(EditorUndoLayoutTests.tenThousandLines)
        let page = EditorLayoutTests.Beside(text: box).redacted(reason: .placeholder)
        for _ in 0..<2 { _ = frames.pass { renderToBuffer(page, context: frames.context) } }
        let handler = try #require(frames.handler)
        let glyph = try #require(handler.hidingGlyph)
        let count = Mutex(0)
        EditorLayout.$buildReporter.withValue(TaskLocalReporter { count.withLock { $0 += 1 } }) {
            for tick in 0..<5 {
                var lines = box.value.split(separator: "\n", omittingEmptySubsequences: false)
                lines[5_000] = "typing \(tick) " + lines[5_000]
                box.value = lines.joined(separator: "\n")
                _ = frames.pass { renderToBuffer(page, context: frames.context) }
            }
        }
        #expect(count.withLock { $0 } == 0, "a text was laid out whole again")
        Self.expectSame(handler.layout(), as: box.value, "the text")
        Self.expectSame(handler.displayLayout(), as: TextEditorHandler.hiding(box.value, with: glyph), "the hidden text")
    }
}
