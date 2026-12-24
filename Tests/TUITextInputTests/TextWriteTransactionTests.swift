//  🖥️ TUI — A Terminal UI framework for Swift
//  TextWriteTransactionTests.swift
//
//  Typing in a field or an editor whose binding opens a transaction, as one
//  with a `withAnimation` in its setter does. The views are walked for it
//  before the setter returns, in the middle of the key.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

import TUIApp
@testable import TUIAppTestSupport
import TUICore
import TUIFoundation
import TUITesting
import TUITextInput

@MainActor
@Observable
private final class Note {
    var text = "First line"
    var echo = ""

    /// The text, written before the transaction or in it.
    func binding(textInside: Bool) -> Binding<String> {
        Binding(
            get: { self.text },
            set: { new in
                if textInside { self.echo = new } else { self.text = new }
                withTransaction(\.preservesTextUndo, true) {
                    if textInside { self.text = new } else { self.echo = new }
                }
            })
    }
}

@MainActor
@Suite("Typing through a binding that opens a transaction")
struct TextWriteTransactionTests {
    enum Control: String, CaseIterable, Sendable {
        case field, editor
    }

    /// An app of one such control, focused, over `note`.
    private func app(_ control: Control, _ note: Note, textInside: Bool) -> TestApp {
        let app = TestApp(width: 40, height: 8) {
            VStack {
                switch control {
                case .field: TextField("Text", text: note.binding(textInside: textInside))
                case .editor: TextEditor(text: note.binding(textInside: textInside))
                }
                Text(note.echo)
            }
        }
        app.advance(by: .milliseconds(40))
        return app
    }

    private func press(_ keys: [KeyEvent], in app: TestApp) {
        for key in keys {
            app.press(key)
            app.advance(by: .milliseconds(40))
        }
    }

    private func type(_ text: String, in app: TestApp) {
        press(text.map { KeyEvent(key: .character($0)) }, in: app)
    }

    @Test("What is typed goes in at the caret, in order", arguments: Control.allCases, [false, true])
    func typing(control: Control, textInside: Bool) {
        let note = Note()
        let app = app(control, note, textInside: textInside)
        press([KeyEvent(key: .home)], in: app)
        type("abc", in: app)
        #expect(note.text == "abcFirst line")
        press([KeyEvent(key: .end)], in: app)
        type("xyz", in: app)
        #expect(note.text == "abcFirst linexyz")
    }

    @Test("Deleting takes the characters before the caret", arguments: Control.allCases, [false, true])
    func deleting(control: Control, textInside: Bool) {
        let note = Note()
        let app = app(control, note, textInside: textInside)
        press([KeyEvent(key: .end), KeyEvent(key: .backspace), KeyEvent(key: .backspace)], in: app)
        #expect(note.text == "First li")
        type("fe", in: app)
        #expect(note.text == "First life")
    }

    @Test("Undo takes the typing back", arguments: Control.allCases, [false, true])
    func undoing(control: Control, textInside: Bool) {
        let note = Note()
        let app = app(control, note, textInside: textInside)
        press([KeyEvent(key: .end)], in: app)
        type("s", in: app)
        #expect(note.text == "First lines")
        press([KeyEvent(key: .character("z"), ctrl: true)], in: app)
        #expect(note.text == "First line")
        type("d", in: app)
        #expect(note.text == "First lined")
    }
}
