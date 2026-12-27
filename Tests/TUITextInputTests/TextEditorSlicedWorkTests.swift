//  🖥️ TUI — A Terminal UI framework for Swift
//  TextEditorSlicedWorkTests.swift
//
//  What an editor does a slice of a frame rather than all in its first: a
//  large document's rows are counted as far as a frame draws, and the rest
//  over the frames after; and its find bar's matches come in the same way.
//  While they do, the editor draws, moves and edits as it does with every row
//  counted: each step is checked against an editor that counts them all at
//  once.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
import TUITesting
@testable import TUITestSupport
@testable import TUITextInput

@MainActor
@Suite("Text editor: a large text's rows and matches, a slice a frame")
struct TextEditorSlicedWorkTests {
    typealias Frames = EditorLayoutTests.Frames
    typealias Box = EditorLayoutTests.Box

    /// 3,000 lines, every seventh long enough to wrap at 40 cells, with a
    /// tab now and then and a line of accents.
    nonisolated static let document: String = (0..<3_000).map { line in
        if line.isMultiple(of: 7) { return "Line \(line) " + String(repeating: "word ", count: 12) }
        if line.isMultiple(of: 11) { return "\tLine \(line) é" }
        return "Line \(line)"
    }.joined(separator: "\n")

    /// The wrapping the handler drew its frame at.
    static func drawnRows(_ handler: TextEditorHandler) throws -> WrappedRows {
        let layout = handler.layout()
        let width = try #require(handler.wrapWidth)
        return layout.wrapped(width: width, tabWidth: handler.tabWidth)
    }

    @Test("A first frame counts the rows it draws, and the frames after it the rest")
    func firstFrameCountsWhatItDraws() throws {
        let frames = Frames(width: 40, height: 10)
        let box = Box(Self.document)
        let editor = TextEditor(text: Binding(get: { box.value }, set: { box.value = $0 }))
        try RowCounts.$linesPerSlice.withValue(100) {
            // Two frames: the first draws the editor before it has the focus,
            // its scroll bar over the text, and the second beside it, a cell
            // narrower.
            for _ in 0..<2 { _ = frames.pass { renderToBuffer(editor, context: frames.context) } }
            let handler = try #require(frames.handler)
            let first = try Self.drawnRows(handler).countedLines
            #expect(first <= 200, "counted \(first) of 3,000 lines in the first frame")
            var passes = 2
            while try !Self.drawnRows(handler).isCounted, passes < 100 {
                _ = frames.pass { renderToBuffer(editor, context: frames.context) }
                passes += 1
            }
            #expect(passes > 20 && passes <= 40, "counted in \(passes) frames")
            let rows = try Self.drawnRows(handler)
            #expect(rows.rowStarts == handler.layout().rowStarts(width: rows.width, tabWidth: handler.tabWidth))
        }
    }

    @Test("A page through a document keeps the layouts of the lines on screen, not every line it passed")
    func pagingKeepsTheLinesOnScreen() throws {
        let frames = Frames(width: 40, height: 10)
        let box = Box(Self.document)
        let editor = TextEditor(text: Binding(get: { box.value }, set: { box.value = $0 }))
        for _ in 0..<2 { _ = frames.pass { renderToBuffer(editor, context: frames.context) } }
        let handler = try #require(frames.handler)
        for _ in 0..<60 {
            _ = handler.handleKeyEvent(KeyEvent(key: .pageDown))
            _ = frames.pass { renderToBuffer(editor, context: frames.context) }
        }
        #expect(handler.cursorLine > 300)
        let kept = try Self.drawnRows(handler).lines.madeCount
        #expect(kept > 0 && kept <= 30, "kept the layouts of \(kept) lines")
    }

    /// An editor of ``document`` with a caret the test writes, as an app's
    /// Go to Line would.
    static func app(_ document: TimedDocument) -> TestApp {
        let text = Binding(get: { document.text }, set: { document.text = $0 })
        let selection = Binding(get: { document.selection }, set: { document.selection = $0 })
        return TestApp(width: 40, height: 10) { TextEditor(text: text, selection: selection) }
    }

    /// Writes a caret `offset` bytes before the end of `document`'s text,
    /// as an app's Go to Line would, and draws the frame that takes it.
    static func goTo(_ offset: Int, before document: TimedDocument, in app: TestApp) {
        let utf8 = document.text.utf8
        document.selection = TextSelection(insertionPoint: utf8.index(utf8.endIndex, offsetBy: -offset))
        app.advance(by: .milliseconds(1))
    }

    /// The screen's rows less the last column, where the scroll bar is drawn:
    /// its thumb is sized to a guess while rows are left to count.
    static func text(of app: TestApp) -> [String] {
        app.screen.text.split(separator: "\n", omittingEmptySubsequences: false).map { String($0.dropLast()) }
    }

    /// The frame that first draws a width counts its rows before it draws
    /// them: a document of fewer lines than a frame counts is drawn as it
    /// is once counted, scroll bar and all, not sized to a guess the frame
    /// after corrects. The second frame is the first at the width drawn from
    /// then on: the editor takes the focus in the first, and draws its scroll
    /// bar beside its text, a cell narrower, from the second.
    @Test("A document of fewer lines than a frame counts draws its first frame at a width counted, scroll bar and all")
    func smallDocumentsDrawCountedAtOnce() {
        let frames = Frames(width: 40, height: 40)
        // Short lines, then long ones: rows guessed from the lines a frame
        // draws are far fewer than there are, and the thumb drawn larger.
        let text = (0..<70).map { "Line \($0)" } + (0..<30).map { "Line \($0) " + String(repeating: "word ", count: 40) }
        let box = Box(text.joined(separator: "\n"))
        let editor = TextEditor(text: Binding(get: { box.value }, set: { box.value = $0 }))
        // The lines drawn: the hit regions' handlers are new each frame.
        let drawn = (0..<3).map { _ in frames.pass { renderToBuffer(editor, context: frames.context).lines } }
        #expect(drawn[1] == drawn[2])
    }

    /// A frame walked again, as one is for what its effects wrote, may draw
    /// the editor at a width its first walk did not: the first frame of an
    /// editor that takes the focus draws its scroll bar over its text, then
    /// beside it, a cell narrower. That width's rows are counted before they
    /// are drawn too, or the frame's scroll bar is sized to a guess.
    @Test("A frame walked again at another width counts that width's rows before it draws them")
    func rewalkAtAnotherWidthCounts() throws {
        let frames = Frames(width: 40, height: 10)
        let box = Box(Self.document)
        let editor = TextEditor(text: Binding(get: { box.value }, set: { box.value = $0 }))
        var narrower = frames.context
        narrower.availableWidth = 31
        _ = frames.pass {
            _ = renderToBuffer(editor, context: frames.context)
            return renderToBuffer(editor, context: narrower)
        }
        let handler = try #require(frames.handler)
        #expect(try Self.drawnRows(handler).width == 30)
        #expect(try Self.drawnRows(handler).isCounted)
    }

    @Test("Moved, edited, undone and resized before its rows are counted, an editor draws what it draws counted")
    func stepsBeforeTheCountsMatchCounted() {
        let (sliced, counted) = (TimedDocument(text: Self.document), TimedDocument(text: Self.document))
        RowCounts.$linesPerSlice.withValue(20) {
            let apps = (Self.app(sliced), Self.app(counted))
            /// Does `step` to both, the counted one with every row counted at once.
            @MainActor func step(_ label: Comment, _ step: (TestApp, TimedDocument) -> Void) {
                step(apps.0, sliced)
                RowCounts.$linesPerSlice.withValue(.max) { step(apps.1, counted) }
                #expect(Self.text(of: apps.0) == Self.text(of: apps.1), label)
                #expect(sliced.text == counted.text, label)
                #expect(sliced.selection == counted.selection, label)
            }
            step("the first frame") { app, _ in _ = app.screen }
            // Go to a line near the end, as an app's Go to Line writes it:
            // the rows after it are not counted yet.
            step("a caret written near the end") { app, document in Self.goTo(900, before: document, in: app) }
            step("a key there") { app, _ in _ = app.press(.character("x")) }
            step("down rows not counted yet") { app, _ in _ = app.press(.down, times: 3) }
            step("up a page") { app, _ in _ = app.press(.pageUp) }
            step("undone") { app, _ in _ = app.press(.character("z"), modifiers: .control) }
            // And in the last lines, long ones among those after it, and down
            // through them to the last row.
            step("a caret written in the last lines") { app, document in Self.goTo(260, before: document, in: app) }
            step("down to the last row") { app, _ in _ = app.press(.down, times: 20) }
            step("the end") { app, _ in _ = app.press(.end) }
            step("a key at the end") { app, _ in _ = app.press(.enter) }
            step("the start") { app, _ in _ = app.press(.home) }
            step("a key at the start") { app, _ in _ = app.press(.character("y")) }
            step("narrower") { app, _ in app.resize(width: 31, height: 10) }
            step("scrolled by the wheel") { app, _ in app.scroll(.down, by: 4) }
            step("every row counted") { app, _ in app.advance(by: .seconds(10)) }
        }
    }

    @Test("A find bar's matches come in a slice a frame, the count with them, the first selected when it comes")
    func findStreams() throws {
        // The only match is near the end: the first slices find nothing.
        let text = Self.document + "\nneedle"
        let document = TimedDocument(text: text)
        try FindMatchCache.$bytesPerSlice.withValue(2_000) {
            let binding = Binding(get: { document.text }, set: { document.text = $0 })
            let selection = Binding(get: { document.selection }, set: { document.selection = $0 })
            let app = TestApp(width: 60, height: 10) {
                TextEditor(text: binding, selection: selection).findNavigator(isPresented: .constant(true))
            }
            app.type("needle")
            #expect(app.screen.contains("0/0+"), "searching: \(app.screen)")
            app.advance(by: .seconds(5))
            #expect(app.screen.contains("1/1"))
            #expect(!app.screen.contains("1/1+"))
            let selected = try #require(document.selection)
            guard case .selection(let range) = selected.indices else {
                Issue.record("the match is not selected: \(selected)")
                return
            }
            #expect(document.text[range] == "needle")
        }
    }

    /// Every line matches, so the slice that ends the search changes nothing
    /// but the count: no selection, no other state. The bar has drawn the
    /// count as it was before that slice, and the frame after it draws the
    /// whole count, as nothing else would.
    @Test("The slice that ends a search draws the whole count in the frame after it")
    func findDrawsTheWholeCount() {
        let document = TimedDocument(text: Self.document)
        FindMatchCache.$bytesPerSlice.withValue(20_000) {
            let binding = Binding(get: { document.text }, set: { document.text = $0 })
            let selection = Binding(get: { document.selection }, set: { document.selection = $0 })
            let app = TestApp(width: 60, height: 10) {
                TextEditor(text: binding, selection: selection).findNavigator(isPresented: .constant(true))
            }
            app.type("Line")
            #expect(app.screen.contains("+"), "searching: \(app.screen)")
            app.advance(by: .seconds(5))
            #expect(app.screen.contains("/3000"), "\(app.screen)")
            #expect(!app.screen.contains("/3000+"))
        }
    }

    @Test("A query changed while it is searched for is searched for afresh, and only it")
    func findQueryChangedMidSearch() throws {
        let text = Self.document + "\nneedle haystack"
        let document = TimedDocument(text: text)
        try FindMatchCache.$bytesPerSlice.withValue(2_000) {
            let binding = Binding(get: { document.text }, set: { document.text = $0 })
            let selection = Binding(get: { document.selection }, set: { document.selection = $0 })
            let app = TestApp(width: 60, height: 10) {
                TextEditor(text: binding, selection: selection).findNavigator(isPresented: .constant(true))
            }
            app.type("Line 1")
            #expect(app.screen.contains("+"))
            app.advance(by: .milliseconds(50))
            // Changed mid-search: the match selected, and the count, are the
            // new query's.
            app.type("2")
            app.advance(by: .seconds(30))
            let expected = FindMatchSet(query: "Line 12", options: FindOptions(), text: text).count
            #expect(app.screen.contains("/\(expected)"))
            #expect(!app.screen.contains("/\(expected)+"))
            let selected = try #require(document.selection)
            guard case .selection(let range) = selected.indices else {
                Issue.record("no match is selected: \(selected)")
                return
            }
            #expect(document.text[range] == "Line 12")
        }
    }

    // A struct, not a tuple holding a closure: Swift 6.4 can't infer the tuple's
    // type where the edits are mapped and taken apart (CLAUDE.md's pitfalls).
    /// Bytes `lower` to `upper`, from where a search has reached and the
    /// text's length, and the lines that replace them.
    struct SpanEdit: Sendable {
        /// The UTF-8 span replaced, from how far the search has reached and the text's length.
        let span: @Sendable (_ reached: Int, _ total: Int) -> (lower: Int, upper: Int)
        let lines: [String]
    }

    nonisolated static let spanEdits: [SpanEdit] = [
        // Before where the search has reached.
        SpanEdit(span: { _, _ in (10, 10) }, lines: ["Line a", "Line b"]),
        // Across it, taking more away than it puts in, and putting in more.
        SpanEdit(span: { reached, _ in (reached - 1, reached + 40) }, lines: ["Line c"]),
        SpanEdit(span: { reached, _ in (reached - 1, reached + 1) }, lines: ["Line d", "Line e", "Line f"]),
        // Past it.
        SpanEdit(span: { _, total in (total - 50, total - 50) }, lines: ["Line g", "Line h"]),
    ]

    @Test(
        "Matches carried through edits before, across and after where the search has reached are all found",
        arguments: [[0], [1], [2], [3], [0, 1, 2, 3]])
    func partialMatchesCarriedThroughEdits(edits: [Int]) throws {
        // A query every line has: a match found twice, or missed, shows.
        let query = "Line"
        var layout = EditorLayout(text: Self.document)
        var set = FindMatchSet.unsearched(query, options: FindOptions(), in: layout.storage)
            .searchingOn(bytes: 3_000)
        #expect(!set.isComplete && set.searched > 0)
        for spanEdit in edits.map({ Self.spanEdits[$0] }) {
            let lines = spanEdit.lines
            let (lower, upper) = spanEdit.span(set.searched, layout.text.utf8.count)
            var edited = EditedLines(layout.lines)
            let ends = layout.positions(ofUTF8: [lower, upper])
            edited.apply(TextEditorReplacement(from: ends[0], to: ends[1], with: lines.map { TextCharacters($0) }))
            let edit = try #require(layout.replacing(edited))
            let after = layout.laidOut(edit, reusingStorage: false)
            set = set.carried(through: EditorMarkEdit(edit, from: layout), to: after)
            layout = after
        }
        var steps = 0
        while !set.isComplete, steps < 500 {
            set = set.searchingOn(bytes: 3_000)
            steps += 1
        }
        #expect(set.isComplete, "sliced search did not complete within 500 slices")
        #expect(set.utf8 == FindMatchSet(query: query, options: FindOptions(), text: layout.text).utf8)
    }

    @Test("searchUntil and searchToEnd accumulate slices in place and match a full search")
    func searchUntilAndSearchToEndMatchFullSearch() {
        let query = "word"
        let oracle = FindMatchSet(query: query, options: FindOptions(), text: Self.document)
        #expect(oracle.count > 10)

        FindMatchCache.$bytesPerSlice.withValue(500) {
            let cache = FindMatchCache()
            let initial = cache.matches(of: query, options: FindOptions(), in: Self.document)
            #expect(!initial.isComplete)

            cache.searchUntil(moreThan: 5)
            let mid = cache.current
            #expect(mid != nil && (mid?.count ?? 0) > 5)
            #expect(mid?.utf8 == Array(oracle.utf8.prefix(mid?.count ?? 0)))

            cache.searchToEnd()
            let final = cache.current
            #expect(final?.isComplete == true)
            #expect(final?.utf8 == oracle.utf8)
        }
    }
}
