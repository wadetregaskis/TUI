//  🖥️ TUI — A Terminal UI framework for Swift
//  ShorterTextSelectionTests.swift
//
//  The app writes a shorter text into a field's or an editor's binding while
//  its selection binding holds a caret or a range near the end: the binding
//  is written the selection the control carried into the new text, so it
//  never holds an index past the text's end. SwiftUI traps there
//  (`Documentation/SwiftUI parity/SELECTION-REPLACE/`, Part 4); `NSTextView`
//  clamps its own selection, and a binding left with the old indices made
//  `text[selection]` trap in the app instead.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport
@_spi(TextBuffer) @testable import TUITextInput

private final class StringModel {
    var text: String
    var selection: TextSelection?
    init(_ text: String) { self.text = text }

    var textBinding: Binding<String> { Binding(get: { self.text }, set: { self.text = $0 }) }
    var selectionBinding: Binding<TextSelection?> { Binding(get: { self.selection }, set: { self.selection = $0 }) }

    /// Selects `offsets`, characters of `text`, or of the text given.
    func select(_ offsets: Range<Int>, of base: String? = nil) {
        let base = base ?? text
        let lower = base.index(base.startIndex, offsetBy: offsets.lowerBound)
        selection = TextSelection(range: lower..<base.index(lower, offsetBy: offsets.count))
    }

    /// The binding's selection as character offsets, or `nil` where it holds
    /// none or an index past the end of the text (which `#require` reports
    /// rather than the test trapping on it).
    var selected: Range<Int>? {
        guard case .selection(let range)? = selection?.indices, range.upperBound <= text.endIndex else { return nil }
        return text.distance(from: text.startIndex, to: range.lowerBound)
            ..< text.distance(from: text.startIndex, to: range.upperBound)
    }
}

private final class BufferModel {
    var text: TextBuffer
    var selection = TextBufferSelection()
    init(_ text: String) { self.text = TextBuffer(text) }

    var view: some View {
        TextEditor(
            text: Binding(get: { self.text }, set: { self.text = $0 }),
            selection: Binding(get: { self.selection }, set: { self.selection = $0 }))
    }

    /// Selects `offsets`, UTF-8 offsets of a text of `count` bytes.
    func select(_ offsets: Range<Int>) {
        selection = TextBufferSelection(range: TextBuffer.Index(offsets.lowerBound)..<TextBuffer.Index(offsets.upperBound))
    }

    /// The binding's selection as UTF-8 offsets, as the app made it, or `nil`
    /// where any index of it lies past the end of the text.
    var selected: Range<Int>? {
        let range: Range<TextBuffer.Index>
        switch selection.storedIndices {
        case .insertionPoint(let index): range = index..<index
        case .ranges(let ranges): range = ranges.ranges.first ?? text.endIndex..<text.endIndex
        case nil: range = text.endIndex..<text.endIndex
        }
        guard range.upperBound <= text.endIndex else { return nil }
        return range.lowerBound.offset..<range.upperBound.offset
    }
}

/// The two controls bound to a `String` and a `TextSelection`.
enum ShortenedControl: String, CaseIterable, Sendable {
    case field, editor

    @MainActor
    fileprivate func view(_ model: StringModel) -> AnyView {
        switch self {
        case .field: AnyView(TextField("Text", text: model.textBinding, selection: model.selectionBinding))
        case .editor: AnyView(TextEditor(text: model.textBinding, selection: model.selectionBinding))
        }
    }
}

@MainActor
@Suite("The selection binding when the app writes a shorter text")
struct ShorterTextSelectionTests {

    /// "abcdefghij", `offsets` selected through the binding, drawn in `control`.
    private func model(selecting offsets: Range<Int>, in control: ShortenedControl, harness: InputChainHarness) -> StringModel {
        let model = StringModel("abcdefghij")
        harness.frame(control.view(model))
        model.select(offsets)
        harness.frame(control.view(model))
        return model
    }

    // MARK: - A String

    @Test("A caret at the end is written back at the end of a shorter text", arguments: ShortenedControl.allCases)
    func caretAtTheEnd(_ control: ShortenedControl) throws {
        let harness = InputChainHarness()
        let model = model(selecting: 10..<10, in: control, harness: harness)
        model.text = "abc"
        harness.frame(control.view(model))
        #expect(try #require(model.selected, "the binding's caret is past the end") == 3..<3)
        harness.press(KeyEvent(character: "Z"))
        #expect(model.text == "abcZ")
        #expect(model.selected == 4..<4)
    }

    @Test(
        "A range the shorter text cuts into collapses to a caret where the cut ends, and the binding says so",
        arguments: ShortenedControl.allCases)
    func rangeCutInto(_ control: ShortenedControl) throws {
        let harness = InputChainHarness()
        let model = model(selecting: 7..<10, in: control, harness: harness)
        model.text = "abcdefgh"
        harness.frame(control.view(model))
        #expect(try #require(model.selected, "the binding's range runs past the end") == 8..<8)
        harness.press(KeyEvent(character: "Z"))
        #expect(model.text == "abcdefghZ", "nothing selected is typed over")
    }

    @Test("A range wholly past the shorter text's end becomes a caret at its end", arguments: ShortenedControl.allCases)
    func rangeWhollyPast(_ control: ShortenedControl) throws {
        let harness = InputChainHarness()
        let model = model(selecting: 7..<10, in: control, harness: harness)
        model.text = "abcde"
        harness.frame(control.view(model))
        #expect(try #require(model.selected, "the binding's range lies past the end") == 5..<5)
    }

    @Test(
        "A selection the app writes with the shorter text, past its end, is trimmed to it and written back",
        arguments: ShortenedControl.allCases)
    func writtenTogether(_ control: ShortenedControl) throws {
        let harness = InputChainHarness()
        let model = model(selecting: 0..<0, in: control, harness: harness)
        let old = model.text
        model.text = "abcde"
        model.select(3..<9, of: old)
        harness.frame(control.view(model))
        #expect(try #require(model.selected, "the app's range was left past the end") == 3..<5)
        harness.press(KeyEvent(character: "Z"))
        #expect(model.text == "abcZ", "the trimmed range, \"de\", typed over")
        model.text = "ab"
        model.select(7..<9, of: old)
        harness.frame(control.view(model))
        #expect(try #require(model.selected, "the app's range was left past the end") == 2..<2)
    }

    @Test("The app's write above the selection writes the shifted selection back", arguments: ShortenedControl.allCases)
    func shiftedWrittenBack(_ control: ShortenedControl) {
        let harness = InputChainHarness()
        let model = model(selecting: 2..<7, in: control, harness: harness)
        model.text = "XY" + model.text
        harness.frame(control.view(model))
        #expect(model.selected == 4..<9, "the binding still named \"abcde\", which the control no longer selects")
    }

    @Test("Without a selection binding, a selection past a shorter text's end leaves the caret at its end", arguments: ShortenedControl.allCases)
    func noBinding(_ control: ShortenedControl) {
        var text = "abcdefghij"
        let binding = Binding(get: { text }, set: { text = $0 })
        let view = {
            control == .field ? AnyView(TextField("Text", text: binding)) : AnyView(TextEditor(text: binding))
        }
        let harness = InputChainHarness()
        harness.frame(view())
        harness.frame(view())
        harness.press(KeyEvent(key: .end))
        for _ in 0..<3 { harness.press(KeyEvent(key: .left, shift: true)) }
        text = "abcde"
        harness.frame(view())
        harness.press(KeyEvent(character: "x"))
        #expect(text == "abcdex")
    }

    // MARK: - A TextBuffer

    @Test("A buffer's caret and range near the end are written back into a shorter buffer")
    func buffer() throws {
        let harness = InputChainHarness()
        let model = BufferModel("abcdefghij")
        harness.frame(model.view)
        model.select(10..<10)
        harness.frame(model.view)
        model.text = TextBuffer("abc")
        harness.frame(model.view)
        #expect(try #require(model.selected, "the binding's caret is past the end") == 3..<3)

        model.text = TextBuffer("abcdefghij")
        harness.frame(model.view)
        model.select(7..<10)
        harness.frame(model.view)
        model.text = TextBuffer("abcdefgh")
        harness.frame(model.view)
        #expect(try #require(model.selected, "the binding's range runs past the end") == 8..<8)
        harness.press(KeyEvent(character: "Z"))
        #expect(model.text.string == "abcdefghZ")
    }

    @Test("A buffer selection the app writes with a shorter buffer, past its end, is written back at its end")
    func bufferWrittenTogether() throws {
        let harness = InputChainHarness()
        let model = BufferModel("abcdefghij")
        harness.frame(model.view)
        harness.frame(model.view)
        model.text = TextBuffer("abcde")
        model.select(3..<9)
        harness.frame(model.view)
        // A buffer's selection reads as a caret at the end where it runs past
        // it (`TextBufferSelection.indices(in:)`).
        #expect(try #require(model.selected, "the app's range was left past the end") == 5..<5)
        harness.press(KeyEvent(character: "Z"))
        #expect(model.text.string == "abcdeZ")
    }

    // MARK: - Related paths

    @Test("An undo that shortens the text writes a selection inside it")
    func undoShortens() throws {
        let harness = InputChainHarness()
        let model = model(selecting: 10..<10, in: .editor, harness: harness)
        for character in "xyz" {
            harness.press(KeyEvent(character: character))
            harness.frame(ShortenedControl.editor.view(model))
        }
        #expect(model.text == "abcdefghijxyz")
        harness.press(KeyEvent(key: .character("z"), ctrl: true))
        harness.frame(ShortenedControl.editor.view(model))
        #expect(model.text == "abcdefghij")
        #expect(try #require(model.selected, "the undo left the binding past the end") == 10..<10)
    }

    @Test("A find match the shorter text cut off leaves the selection inside it, and the bar steps on from there")
    func findMatchCutOff() throws {
        let model = StringModel("one one one")
        let harness = InputChainHarness(width: 50, height: 8)
        let view = { ShortenedControl.editor.view(model).findNavigator(isPresented: .constant(true)) }
        harness.frame(view())
        harness.frame(view())
        for character in "one" {
            harness.press(KeyEvent(character: character))
            harness.frame(view())
        }
        for _ in 0..<2 {
            harness.press(KeyEvent(key: .enter))
            harness.frame(view())
        }
        #expect(model.selected == 8..<11, "the third match")
        model.text = "one one on"
        harness.frame(view())
        #expect(try #require(model.selected, "the binding still held the cut match") == 10..<10)
        harness.press(KeyEvent(key: .enter))
        harness.frame(view())
        #expect(model.selected == 0..<3, "the next match, round from the end")
    }

    @Test("Marks stated past the end of a shorter text draw it without trapping")
    func marksPastTheEnd() {
        let model = StringModel("abcdefghij")
        let harness = InputChainHarness(width: 20, height: 3)
        let old = model.text
        let mark = TextEditorMark(old.index(old.startIndex, offsetBy: 6)..<old.endIndex, attributes: AttributeContainer())
        let view = { ShortenedControl.editor.view(model).textEditorMarks([mark], in: old) }
        harness.frame(view())
        model.select(10..<10)
        harness.frame(view())
        model.text = "abc"
        #expect(harness.frame(view()).lines.first?.stripped.hasPrefix("abc") == true)
        let stated = { ShortenedControl.editor.view(model).textEditorMarks([mark], in: model.text) }
        #expect(harness.frame(stated()).lines.first?.stripped.hasPrefix("abc") == true)
        #expect(model.selected == 3..<3)
    }
}
