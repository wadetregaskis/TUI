//  🖥️ TUI — A Terminal UI framework for Swift
//  TextDropAndTransformTests.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUITextInput

@MainActor
@Suite("TextField and TextEditor drop undo caret and TextSelection republication")
struct TextDropAndTransformTests {

    @Test("Undoing a TextField drop restores the pre-drop caret rather than the drop offset")
    func textFieldDropUndoRestoresPreDropCaret() {
        var text = "hello world"
        let binding = Binding(get: { text }, set: { text = $0 })
        let handler = TextFieldHandler(focusID: "tf-drop", text: binding, cursorPosition: 0)
        handler.undoManager = UndoManager()

        #expect(handler.dropText("XYZ ", atOffset: 6))
        #expect(text == "hello XYZ world")
        #expect(handler.selectionRange == 6..<10)

        #expect(handler.handleKeyEvent(KeyEvent(key: .character("z"), ctrl: true)))
        #expect(text == "hello world")
        #expect(handler.cursorPosition == 0, "undoing drop left caret at drop target \(handler.cursorPosition) instead of 0")
    }

    @Test("TextField and TextEditor republish TextSelection when string bytes change at the same character range")
    func textSelectionRepublishedWhenUTF8OffsetsShift() {
        // "éab" has UTF-8 offsets: é=0..2, a=2..3, b=3..4.
        // Selecting character range 1..<3 ("ab") gives UTF-8 range 2..<4.
        // Replacing text with "eab" (e=0..1, a=1..2, b=2..3) keeps character range 1..<3
        // while shifting UTF-8 range to 1..<3.
        var fieldText = "éab"
        var fieldSelection: TextSelection? = TextSelection(
            range: fieldText.index(fieldText.startIndex, offsetBy: 1)..<fieldText.endIndex)
        let fieldHandler = TextFieldHandler(
            focusID: "tf-sel",
            text: Binding(get: { fieldText }, set: { fieldText = $0 }))
        fieldHandler.selectionChannel = _TextSelectionChannel(
            Binding(get: { fieldSelection }, set: { fieldSelection = $0 }),
            text: Binding(get: { fieldText }, set: { fieldText = $0 }))
        fieldHandler.adoptSelectionFromApp()
        #expect(fieldHandler.selectionOffsets == 1..<3)

        _ = fieldHandler.write("eab")
        fieldHandler.publishSelection()
        if case .selection(let range)? = fieldSelection?.indices {
            let slice = String(fieldText[range])
            #expect(slice == "ab", "stale String.Index sliced wrong substring: \(slice)")
        } else {
            Issue.record("expected range selection after write")
        }

        var editorText = "éab"
        var editorSelection: TextSelection? = TextSelection(
            range: editorText.index(editorText.startIndex, offsetBy: 1)..<editorText.endIndex)
        let editorHandler = TextEditorHandler(
            focusID: "te-sel",
            text: Binding(get: { editorText }, set: { editorText = $0 }))
        editorHandler.selectionChannel = _TextSelectionChannel(
            Binding(get: { editorSelection }, set: { editorSelection = $0 }),
            text: Binding(get: { editorText }, set: { editorText = $0 }))
        editorHandler.adoptSelectionFromApp()
        #expect(editorHandler.selectionOffsets == 1..<3)

        editorHandler.write(.string("eab"))
        editorHandler.publishSelection()
        if case .selection(let range)? = editorSelection?.indices {
            let slice = String(editorText[range])
            #expect(slice == "ab", "stale editor String.Index sliced wrong substring: \(slice)")
        } else {
            Issue.record("expected editor range selection after write")
        }
    }
}
