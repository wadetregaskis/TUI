//  🖥️ TUI — A Terminal UI framework for Swift
//  TextEditorRefusedWriteSelectionTests.swift
//
//  When a `TextEditor`'s binding refuses a write, `TextEditorHandler` must
//  restore its cursor and selection before publishing `$selection` and
//  updating `caretLean`, rather than writing un-restored offsets into the
//  app's binding.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
import TUITesting
@testable import TUITextInput

@MainActor
@Suite("TextEditor refused write preserves published selection")
struct TextEditorRefusedWriteSelectionTests {
    private final class EditorProbe {
        var text = "123"
        var selection: TextSelection?
    }

    @Test("Backspace against a constant binding leaves published $selection at offset 3")
    func backspaceOnConstantBindingPreservesPublishedSelection() {
        let probe = EditorProbe()
        probe.selection = TextSelection(insertionPoint: probe.text.endIndex)
        let app = TestApp(width: 20, height: 5) {
            TextEditor(
                text: .constant(probe.text),
                selection: Binding(get: { probe.selection }, set: { probe.selection = $0 })
            )
        }
        #expect(probe.selection == TextSelection(insertionPoint: probe.text.endIndex))
        app.press(.backspace)
        #expect(
            probe.selection == TextSelection(insertionPoint: probe.text.endIndex),
            "published selection moved to \(String(describing: probe.selection)) despite refused Backspace")
    }

    @Test("Typing a rejected character against a digits-only binding leaves published $selection unchanged")
    func rejectedInsertOnFilteredBindingPreservesPublishedSelection() {
        let probe = EditorProbe()
        let second = probe.text.index(after: probe.text.startIndex)
        probe.selection = TextSelection(insertionPoint: second)
        let app = TestApp(width: 20, height: 5) {
            TextEditor(
                text: Binding(
                    get: { probe.text },
                    set: { newValue in
                        if newValue.allSatisfy(\.isNumber) { probe.text = newValue }
                    }),
                selection: Binding(get: { probe.selection }, set: { probe.selection = $0 })
            )
        }
        app.type("a")
        #expect(probe.text == "123")
        #expect(
            probe.selection == TextSelection(insertionPoint: second),
            "published selection moved to \(String(describing: probe.selection)) after rejected character")
    }
}
