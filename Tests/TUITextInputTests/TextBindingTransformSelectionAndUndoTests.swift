//  🖥️ TUI — A Terminal UI framework for Swift
//  TextBindingTransformSelectionAndUndoTests.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUITextInput

@MainActor
@Suite("Length-changing text bindings coalesce typing undo and publish transformed selection")
struct TextBindingTransformSelectionAndUndoTests {

    @Test("TextField length-changing binding coalesces typing undo and publishes transformed caret")
    func textFieldLengthChangingBindingCoalescesUndoAndPublishesTransformedCaret() {
        var text = ""
        var selection: TextSelection?
        let binding = Binding<String>(
            get: { text },
            set: { text = $0 == "1000" ? "1,000" : $0 })
        let handler = TextFieldHandler(focusID: "tf-transform", text: binding)
        handler.undoManager = UndoManager()
        handler.selectionChannel = _TextSelectionChannel(
            Binding(get: { selection }, set: { selection = $0 }),
            text: binding)

        for character in ["1", "0", "0", "0"] as [Character] {
            #expect(handler.handleKeyEvent(KeyEvent(key: .character(character))))
        }
        #expect(text == "1,000")
        if case .selection(let range)? = selection?.indices {
            #expect(range == text.endIndex..<text.endIndex)
        } else {
            Issue.record("expected insertion-point selection after formatted write")
        }

        #expect(handler.handleKeyEvent(KeyEvent(key: .character("5"))))
        #expect(text == "1,0005")
        #expect(handler.handleKeyEvent(KeyEvent(key: .character("z"), ctrl: true)))
        #expect(text.isEmpty)
    }

    @Test("TextEditor expanding uppercase binding coalesces typing undo and publishes transformed caret")
    func textEditorExpandingUppercaseBindingCoalescesUndoAndPublishesTransformedCaret() {
        var text = ""
        var selection: TextSelection?
        let binding = Binding<String>(
            get: { text },
            set: { text = $0.uppercased() })
        let handler = TextEditorHandler(focusID: "te-transform", text: binding)
        handler.undoManager = UndoManager()
        handler.selectionChannel = _TextSelectionChannel(
            Binding(get: { selection }, set: { selection = $0 }),
            text: binding)

        #expect(handler.handleKeyEvent(KeyEvent(key: .character("ß"))))
        #expect(text == "SS")
        if case .selection(let range)? = selection?.indices {
            #expect(range == text.endIndex..<text.endIndex)
        } else {
            Issue.record("expected insertion-point selection after uppercased write")
        }

        #expect(handler.handleKeyEvent(KeyEvent(key: .character("a"))))
        #expect(text == "SSA")
        #expect(handler.handleKeyEvent(KeyEvent(key: .character("z"), ctrl: true)))
        #expect(text.isEmpty)
    }
}
