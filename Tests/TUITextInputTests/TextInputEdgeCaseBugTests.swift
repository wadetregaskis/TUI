//  🖥️ TUI — A Terminal UI framework for Swift
//  TextInputEdgeCaseBugTests.swift
//
//  Created by Testing
//  License: MIT

import Testing

import TUICore
@testable import TUIFoundation
@testable import TUITextInput
@testable import TUIView

@MainActor
@Suite("TUITextInput find overlap, grapheme backoff, selection replacement, wrap lean, and SecureField", .serialized)
struct TextInputEdgeCaseBugTests {

    @Test("FindMatches and ASCII find path find overlapping word-boundary matches")
    func findMatchesFindsOverlappingWordBoundaryMatch() {
        let text = "aaa"
        let options = FindOptions(ignoresCase: false, placement: .endsWith)
        let matches = FindMatches.matches(of: "aa", in: text, options: options)
        #expect(matches.count == 1, "expected 1 .endsWith match for 'aa' in 'aaa', got \(matches.count)")
        if let first = matches.first {
            #expect(text.utf8.distance(from: text.startIndex, to: first.lowerBound) == 1)
            #expect(text.utf8.distance(from: text.startIndex, to: first.upperBound) == 3)
        }

        let ascii = FindMatchSet.asciiSearch("aa", options: options, in: text, bytes: 0..<text.utf8.count)
        #expect(ascii == [1..<3], "ASCII find path must also find 1..<3; got \(String(describing: ascii))")
    }

    @Test("AppTextEdit backs off byte start/end to valid grapheme cluster boundaries")
    func appTextEditBacksOffToGraphemeBoundary() throws {
        let old = "é"
        let new = "è"
        let edit = try #require(AppTextEdit(from: old, to: new))
        #expect(edit.change.start == 0, "edit.change.start must not split a UTF-8 scalar: got \(edit.change.start)")
        #expect(edit.change.oldEnd == old.utf8.count)
        #expect(edit.change.newEnd == new.utf8.count)
    }

    /// The shared tail of a CRLF text and its LF twin starts inside a CRLF,
    /// one character, in the first only: its end rounded by itself, the edit
    /// was a byte longer than the texts differ by.
    @Test("An edit's two ends are rounded together, so what it carries lands where it was")
    func appTextEditRoundsItsEndsTogether() throws {
        let (crlf, lf) = ("one\r\ntwo\r\nthree", "one\ntwo\nthree")
        let toLF = try #require(AppTextEdit(from: crlf, to: lf))
        #expect(toLF.carry(10..<10) == .moved(8..<8), "the caret at the start of the last line")
        #expect(toLF.carry(10..<15) == .moved(8..<13), "the last line selected")
        #expect(toLF.carry(15..<15) == .moved(13..<13), "the caret at the text's end")
        let toCRLF = try #require(AppTextEdit(from: lf, to: crlf))
        #expect(toCRLF.carry(8..<8) == .moved(10..<10))
        #expect(toCRLF.carry(8..<13) == .moved(10..<15))
        // The edit changes the length by what the texts differ by, whatever its ends were rounded to.
        let pairs = [
            (crlf, lf), (lf, crlf), ("é", "è"), ("ae\u{301}z", "aez"), ("a\r\nb", "a\nb"), ("x\r\n", "x\n"),
            ("\r\nx", "\nx"), ("a👍🏽b", "a👍b"),
        ]
        for (old, new) in pairs {
            let edit = try #require(AppTextEdit(from: old, to: new))
            #expect(
                edit.change.newEnd - edit.change.oldEnd == new.utf8.count - old.utf8.count,
                "\(old.debugDescription) to \(new.debugDescription): \(edit.change)")
        }
    }

    @Test("Option-Tab and Option-Return replace active selection in TextEditorHandler")
    func optionTabAndOptionReturnReplaceSelection() {
        var text = "hello"
        let binding = Binding(get: { text }, set: { text = $0 })
        let handler = TextEditorHandler(focusID: "ed", text: binding)
        handler.selectionAnchor = TextEditorPosition(line: 0, column: 0)
        handler.cursorLine = 0
        handler.cursorColumn = 5

        _ = handler.handleKeyEvent(KeyEvent(key: .tab, alt: true))
        #expect(text == "\t", "Option-Tab over selection must replace it with tab, got '\(text)'")

        var text2 = "world"
        let handler2 = TextEditorHandler(focusID: "ed2", text: Binding(get: { text2 }, set: { text2 = $0 }))
        handler2.selectionAnchor = TextEditorPosition(line: 0, column: 0)
        handler2.cursorLine = 0
        handler2.cursorColumn = 5
        _ = handler2.handleKeyEvent(KeyEvent(key: .enter, alt: true))
        #expect(text2 == "\n", "Option-Return over selection must replace it with newline, got '\(text2)'")

        var text3 = "again"
        let handler3 = TextEditorHandler(focusID: "ed3", text: Binding(get: { text3 }, set: { text3 = $0 }))
        handler3.selectionAnchor = TextEditorPosition(line: 0, column: 0)
        handler3.cursorLine = 0
        handler3.cursorColumn = 5
        _ = handler3.handleKeyEvent(KeyEvent(key: .enter, ctrl: true))
        #expect(text3 == "\n", "Control-Return over selection must replace it with newline, got '\(text3)'")
    }

    @Test("Validating binding rejecting empty string still replaces selection in a single write")
    func validatingBindingSingleWriteSelectionReplacement() {
        var stored = "123"
        let binding = Binding<String>(
            get: { stored },
            set: { candidate in
                guard !candidate.isEmpty else { return }
                stored = candidate
            }
        )
        let handler = TextFieldHandler(focusID: "field", text: binding)
        handler.selectionAnchor = 0
        handler.cursorPosition = 3

        _ = handler.handleKeyEvent(KeyEvent(key: .character("5")))
        #expect(stored == "5", "typing over selection with non-empty validator must write '5' in one step, got '\(stored)'")
    }

    @Test("Soft-wrap Down arrow from end of wrapped row moves caretLean downstream")
    func softWrapDownArrowFromEndOfWrappedRowMovesDownstream() {
        var text = "abcd efgh"
        let binding = Binding(get: { text }, set: { text = $0 })
        let handler = TextFieldHandler(focusID: "field", text: binding)
        handler.wrapWidth = 5
        // Offset 5 is the wrap boundary between "abcd " (row 0) and "efgh" (row 1).
        handler.cursorPosition = 5
        handler.caretLean = .upstream

        _ = handler.handleKeyEvent(KeyEvent(key: .down))
        #expect(handler.caretLean == .downstream, "Down arrow from end of wrapped row must move caretLean downstream")
    }

    @Test("Soft-wrap Down arrow from end of wrapped row in TextEditor moves caretLean downstream")
    func textEditorSoftWrapDownArrowFromEndOfWrappedRowMovesDownstream() {
        var text = "abcd efgh"
        let binding = Binding(get: { text }, set: { text = $0 })
        let handler = TextEditorHandler(focusID: "editor", text: binding)
        handler.wrapWidth = 5
        // Column 5 is the wrap boundary between "abcd " (row 0) and "efgh" (row 1).
        handler.cursorLine = 0
        handler.cursorColumn = 5
        handler.caretLean = .upstream
        handler.desiredColumn = 0

        let rows = handler.wrappedRows()!
        #expect(handler.caretRow(in: rows) == 0)

        _ = handler.handleKeyEvent(KeyEvent(key: .down))
        #expect(handler.caretLean == .downstream, "Down arrow from end of wrapped row must move caretLean downstream")
        #expect(handler.caretRow(in: rows) == 1)
    }

    @Test("SecureField propagates declinesAutomaticFocus from environment to its TextFieldHandler")
    func secureFieldSyncsDeclinesAutomaticFocus() {
        var secret = ""
        let view = SecureField("Password", text: Binding(get: { secret }, set: { secret = $0 }))
            .environment(\.declinesAutomaticFocus, true)
        let storage = StateStorage()
        let focus = FocusManager()
        var context = RenderContext(availableWidth: 30, availableHeight: 3)
        var env = context.environment
        env.stateStorage = storage
        env.focusManager = focus
        context = context.withEnvironment(env)

        storage.beginRenderPass()
        focus.beginRenderPass()
        _ = TUIView.renderToBuffer(view, context: context)
        focus.endRenderPass()

        let handler = focus.currentFocused as? TextFieldHandler
        #expect(handler?.declinesAutomaticFocus == true, "SecureField must sync declinesAutomaticFocus")
    }
}
