//  🖥️ TUI — A Terminal UI framework for Swift
//  RowEndSelectionTests.swift
//
//  A drag to the right end of a soft-wrapped row stopped before the row's last
//  character: the head took the caret's last place on the row, before that
//  character, since a caret at the row's end is drawn on the next row. Where
//  the row breaks at a space that is only the hanging space, but a row broken
//  inside a word or between wide characters ends in a real character, which a
//  drag could take only by going on to the next row. A selection's end is the
//  edge of a range, not a caret, so it reaches the row's end, and is read on
//  the row the pointer put it on.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUITextInput

private final class Box: @unchecked Sendable {
    var value: String
    init(_ value: String) { self.value = value }
    var binding: Binding<String> { Binding(get: { self.value }, set: { self.value = $0 }) }
}

/// A word broken mid-way at eight cells of text ("abcdefgh" then "ijkl"), and
/// wide characters broken between two of them ("中文字符", eight cells, then
/// "五六").
private let texts: [(text: String, firstRow: String)] = [("abcdefghijkl", "abcdefgh"), ("中文字符五六", "中文字符")]

@MainActor
@Suite("A drag to a wrapped row's right end takes its last character")
struct RowEndSelectionTests {
    @Test("The layout's selection end past a wrapped row's text is the row's end; the caret's is not")
    func layoutRowEnd() {
        let word = SoftWrapLayout(TextCharacters("abcdefgh"), width: 4) { max(1, $0.terminalWidth) }
        #expect(word.rows.map(\.end) == [3, 6, 8], "precondition: abc / def / gh")
        #expect(word.selectionOffset(inRow: 0, atColumn: 3) == 3)
        #expect(word.selectionOffset(inRow: 1, atColumn: 3) == 6)
        // On the last character's own cell it is before it, as a click there is.
        #expect(word.selectionOffset(inRow: 0, atColumn: 2) == 2)
        // The caret's rule is unchanged: the row's end is drawn on the next row.
        #expect(word.offset(inRow: 0, atColumn: 3, affinity: .automatic) == 2)

        // Cells, not characters: two a character.
        let wide = SoftWrapLayout(TextCharacters("中文字符"), width: 5) { max(1, $0.terminalWidth) }
        #expect(wide.rows.map(\.end) == [2, 4], "precondition: 中文 / 字符")
        #expect(wide.selectionOffset(inRow: 0, atColumn: 4) == 2)
        #expect(wide.selectionOffset(inRow: 0, atColumn: 3) == 1, "文's second cell is before 文")
        #expect(wide.selectionOffset(inRow: 1, atColumn: 4) == 4, "a paragraph's last row reached its end already")
        #expect(wide.offset(inRow: 0, atColumn: 4, affinity: .automatic) == 1)
    }

    @Test("A drag in an editor to a wrapped row's last cell selects the whole row, and reads its head there", arguments: [
        TextSelectionAffinity.automatic, .downstream, .upstream,
    ])
    func editorDrag(affinity: TextSelectionAffinity) throws {
        for (text, firstRow) in texts {
            let harness = InputChainHarness(width: 20, height: 4)
            let box = Box(text)
            // One row high: a head read on the next row scrolls it into view.
            // Ten columns: eight of text, the margin, and the scroll bar's.
            let page = TextEditor(text: box.binding).frame(width: 10, height: 1).textSelectionAffinity(affinity)
            harness.frame(page)
            harness.frame(page)
            let handler = try #require(harness.focusManager.currentFocused as? TextEditorHandler)
            let laid = try #require(handler.wrappedRows())
            try #require(laid.lines[0].rows.first?.end == firstRow.count, "precondition: \(text) wraps after \(firstRow)")
            harness.mouse(MouseEvent(button: .left, phase: .pressed, x: 0, y: 0))
            harness.frame(page)
            // Past the right end: held to the last cell.
            harness.mouse(MouseEvent(button: .left, phase: .dragged, x: 15, y: 0))
            let drawn = harness.frame(page)
            harness.mouse(MouseEvent(button: .left, phase: .released, x: 15, y: 0))
            harness.frame(page)
            let span = try #require(handler.selectionRange, "\(text) \(affinity)")
            #expect(handler.selectedText(span) == firstRow, "\(text) \(affinity)")
            #expect(drawn.lines.first?.stripped.hasPrefix(firstRow) == true, "\(text) \(affinity): \(drawn.lines)")
            let rows = try #require(handler.wrappedRows())
            #expect(handler.caretRow(in: rows) == 0, "\(text) \(affinity)")
            // Shift+Down from the head goes a row down from the row it is on.
            harness.press(KeyEvent(key: .down, shift: true))
            harness.frame(page)
            #expect(handler.selectionRange.map { handler.selectedText($0) } == text, "\(text) \(affinity)")
        }
    }

    @Test("A drag in a vertical field to a wrapped row's last cell selects the whole row, and reads its head there")
    func verticalFieldDrag() throws {
        for (text, firstRow) in texts {
            let harness = InputChainHarness(width: 9)
            let box = Box(text)
            let view = { TextField("T", text: box.binding, axis: .vertical).textFieldStyle(.plain).lineLimit(1) }
            harness.frame(view())
            // The caret starts at the end, on the last row: Home shows the first.
            harness.play([KeyEvent(key: .home)], view)
            let handler = try #require(harness.focusManager.currentFocused as? TextFieldHandler)
            try #require(handler.softWrapLayout()?.rows.first?.end == firstRow.count, "precondition: \(text)")
            harness.mouse(MouseEvent(button: .left, phase: .pressed, x: 0, y: 0))
            harness.frame(view())
            harness.mouse(MouseEvent(button: .left, phase: .dragged, x: 15, y: 0))
            let drawn = harness.frame(view())
            harness.mouse(MouseEvent(button: .left, phase: .released, x: 15, y: 0))
            harness.frame(view())
            #expect(handler.selectionRange == 0..<firstRow.count, "\(text)")
            #expect(drawn.lines.first?.stripped.hasPrefix(firstRow) == true, "\(text): \(drawn.lines)")
            harness.press(KeyEvent(key: .character("X")))
            #expect(box.value == "X" + text.dropFirst(firstRow.count), "\(text)")
        }
    }
}
