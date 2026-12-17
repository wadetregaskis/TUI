//  🖥️ TUI — A Terminal UI framework for Swift
//  TextDropStaleCursorTests.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUITextInput

@MainActor
@Suite("TextEditor and TextField normalize stale cursor state before text drops")
struct TextDropStaleCursorTests {

    @Test("TextField drop at caret clamps stale cursor after external shorten")
    func textFieldDropAtCaretClampsStaleCursorAfterExternalShorten() {
        var text = "hello"
        let binding = Binding(get: { text }, set: { text = $0 })
        let handler = TextFieldHandler(focusID: "tf-stale-drop", text: binding, cursorPosition: 4)

        text = "hi"
        #expect(handler.dropText("XYZ", atOffset: nil))
        #expect(text == "hiXYZ")
        #expect(handler.selectionRange == 2..<5)
    }

    @Test("TextEditor drop at caret clamps stale cursor after external shorten")
    func textEditorDropAtCaretClampsStaleCursorAfterExternalShorten() {
        var text = "line0\nline1"
        let binding = Binding(get: { text }, set: { text = $0 })
        let handler = TextEditorHandler(focusID: "te-stale-drop", text: binding)
        handler.moveCursor(toLine: 1, column: 5)

        text = "a"
        #expect(handler.dropText("X", at: nil))
        #expect(text == "aX")
        #expect(handler.selectionOffsets == 1..<2)
    }
}
