//  🖥️ TUI — A Terminal UI framework for Swift
//  AttributedUndoReadsTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Synchronization
import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUITextInput

/// An attributed editor's undo steps keep its values whole, and tell one from
/// another by their characters: which are read only where the values are as
/// long as each other.
@MainActor
@Suite("What an attributed editor's undo reads")
struct AttributedUndoReadsTests {
    private final class Box: @unchecked Sendable {
        var value: AttributedString
        init(_ value: AttributedString) { self.value = value }
        var binding: Binding<AttributedString> { Binding(get: { self.value }, set: { self.value = $0 }) }
    }

    private func editor(_ text: Box) -> TextEditorHandler {
        let context = makeRenderContext(width: 30, height: 4)
        _ = renderToBuffer(TextEditor(text: text.binding).frame(width: 30, height: 4), context: context)
        return context.environment.focusManager!.activeSection!.focusables.compactMap { $0 as? TextEditorHandler }.first!
    }

    private func styled(_ text: String, _ color: Color) -> AttributedString {
        var styled = AttributedString(text)
        styled.foregroundColor = color
        return styled
    }

    private func reads(_ body: () -> Void) -> Int {
        let reads = Mutex(0)
        AttributedTextSource.$readReporter.withValue(TaskLocalReporter { reads.withLock { $0 += 1 } }) { body() }
        return reads.withLock { $0 }
    }

    @Test("A key that starts a new undo step reads neither value whole, and each step is still undone")
    func newStepReadsNothing() {
        let original = styled("one\n", .red) + styled("two\n", .blue) + AttributedString("three")
        let text = Box(original)
        let handler = editor(text)
        var values = [text.value]
        let count = reads {
            for line in [0, 1, 2, 1, 0] {
                handler.moveCursor(toLine: line, column: 1)
                _ = handler.handleKeyEvent(KeyEvent(key: .character("x")))
                values.append(text.value)
            }
        }
        #expect(count == 0, "\(count) values read whole for five keys")
        for value in values.dropLast().reversed() {
            _ = handler.handleKeyEvent(KeyEvent(key: .character("z"), ctrl: true))
            #expect(text.value == value)
        }
        #expect(text.value == original)
    }

    @Test("An edit that keeps the length, and one that changes nothing but the length, are each a step")
    func editsOfEveryLengthAreSteps() {
        let text = Box(styled("abc é", .red))
        let handler = editor(text)
        // "b" typed over, by "B": as long as it was.
        handler.moveCursor(toLine: 0, column: 1)
        _ = handler.handleKeyEvent(KeyEvent(key: .right, shift: true))
        _ = handler.handleKeyEvent(KeyEvent(key: .character("B")))
        #expect(String(text.value.characters) == "aBc é")
        handler.moveCursor(toLine: 0, column: 0)
        _ = handler.handleKeyEvent(KeyEvent(key: .right, shift: true))
        _ = handler.handleKeyEvent(KeyEvent(key: .character("A")))
        #expect(String(text.value.characters) == "ABc é")
        _ = handler.handleKeyEvent(KeyEvent(key: .character("z"), ctrl: true))
        #expect(String(text.value.characters) == "aBc é")
        _ = handler.handleKeyEvent(KeyEvent(key: .character("z"), ctrl: true))
        #expect(text.value == styled("abc é", .red))
    }

    @Test("Two values are the same text where their characters are, byte for byte, whatever their attributes")
    func sameContent() {
        let texts = ["", "a", "b", "é", "e\u{301}", "ab", "日本", "a\r\nb", "a\nb"]
        func kept(_ text: String, _ color: Color?) -> EditorUndoText {
            var value = AttributedString(text)
            value.foregroundColor = color
            return .attributed(.init(value: value, utf8Count: text.utf8.count))
        }
        for one in texts {
            for other in texts {
                let same = Array(one.utf8) == Array(other.utf8)
                #expect(EditorUndoText.sameContent(kept(one, nil), kept(other, .red)) == same, "\(one) and \(other)")
            }
        }
    }
}
