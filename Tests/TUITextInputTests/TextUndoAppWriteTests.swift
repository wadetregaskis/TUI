//  🖥️ TUI — A Terminal UI framework for Swift
//  TextUndoAppWriteTests.swift
//
//  A text control's undo history through the app's write to its text, as the
//  owner ruled it (EDITOR-UNDO, 2026-12-06): undo steps back through time,
//  never to a text that never was. A write in the update of the person's edit
//  is folded into it (1); any other is a barrier (2); one the app registered
//  a step of its own for is that step (3); one made under
//  `Transaction.preservesTextUndo` keeps the steps, moved around it (4).
//  Until this, any write of the app's forgot the whole history; SwiftUI's
//  TextEditor kept it, unmoved, and undid the wrong text or raised
//  (`Tools/SwiftUIProbes/Editor undo through an app write (EDITOR-UNDO)/`).
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Observation
import Testing

import TUICore
import TUIFoundation
import TUITesting
@testable import TUITextInput

@MainActor
@Suite("Undo through the app's write, in the history")
struct TextUndoAppWriteTests {
    /// "ONE TWO THREE" with "abc" typed at its end, then "xyz" at its start:
    /// two steps, as the probe types them. Carets are bytes.
    private func typedTwice() -> TextUndoHistory<String, Int> {
        var history = TextUndoHistory<String, Int>()
        history.record(text: "ONE TWO THREE", caret: 13)
        history.noteWritten("ONE TWO THREEabc")
        history.record(text: "ONE TWO THREEabc", caret: 0)
        history.noteWritten("xyzONE TWO THREEabc")
        return history
    }

    @Test("Any other write is a barrier: nothing before it to undo or redo")
    func barrier() {
        var history = typedTwice()
        let undone = history.undo(from: ("xyzONE TWO THREEabc", 3))
        #expect(undone?.text == "ONE TWO THREEabc", "precondition: one undone, to redo")
        history.noteWritten("ONE TWO THREEabc")
        let forgot = history.followAppWrite(to: "ONE 2 THREEabc")
        #expect(forgot, "the steps stayed")
        let undonePast = history.undo(from: ("ONE 2 THREEabc", 0))
        #expect(undonePast == nil, "undo went past the app's write")
        let redonePast = history.redo(from: ("ONE 2 THREEabc", 0))
        #expect(redonePast == nil, "redo went past the app's write")
        let dropped = history.takeDroppedMarks()
        #expect(dropped.count == 2)
    }

    @Test("A write that answers an undo takes the steps undone with it")
    func answeringAnUndo() {
        var history = TextUndoHistory<String, Int>()
        history.record(text: "", caret: 0)
        history.noteWritten("ab")
        history.record(text: "ab", caret: 2)
        history.noteWritten("abcd")
        #expect(history.undo(from: ("abcd", 4))?.text == "ab")
        history.noteWritten("ab")
        // The app's `onChange` quotes what the undo left.
        history.followAppWrite(to: "> ab", drawnInPass: 1)
        // It was "> cdab", which never was.
        let redone = history.redo(from: ("> ab", 4))
        #expect(redone == nil)
        let undone = history.undo(from: ("> ab", 4))
        #expect(undone?.text.isEmpty == true)
    }

    @Test("Under preservesTextUndo, an edit between the steps leaves both, the older moved by it")
    func preservingEditBetween() {
        var history = typedTwice()
        history.followAppWrite(to: "xyzONE 2 THREEabc", preserving: true)
        let first = history.undo(from: ("xyzONE 2 THREEabc", 17))
        #expect(first?.text == "ONE 2 THREEabc")
        #expect(first?.caret == 0)
        let second = history.undo(from: ("ONE 2 THREEabc", 0))
        // SwiftUI's raised here: its step still took "abc" from 13.
        #expect(second?.text == "ONE 2 THREE")
        #expect(second?.caret == 11)
    }

    @Test("Under preservesTextUndo, an edit before both steps moves both, their carets with them")
    func preservingEditBefore() {
        var history = typedTwice()
        history.followAppWrite(to: ">> xyzONE TWO THREEabc", preserving: true)
        let first = history.undo(from: (">> xyzONE TWO THREEabc", 22))
        // SwiftUI's took the app's ">> " away instead.
        #expect(first?.text == ">> ONE TWO THREEabc")
        #expect(first?.caret == 3)
        let second = history.undo(from: (">> ONE TWO THREEabc", 3))
        #expect(second?.text == ">> ONE TWO THREE")
        #expect(second?.caret == 16)
    }

    @Test("Under preservesTextUndo, an edit into the older step's text takes it, and keeps the newer")
    func preservingEditIntoTheOlderStep() {
        var history = typedTwice()
        history.followAppWrite(to: "xyzONE TWO THREEaBc", preserving: true)
        let first = history.undo(from: ("xyzONE TWO THREEaBc", 0))
        #expect(first?.text == "ONE TWO THREEaBc")
        let second = history.undo(from: ("ONE TWO THREEaBc", 0))
        #expect(second == nil)
    }

    @Test("Under preservesTextUndo, a text replaced whole leaves nothing to undo")
    func preservingReplacedWhole() {
        var history = typedTwice()
        let forgot = history.followAppWrite(to: "replaced", preserving: true)
        #expect(forgot, "the steps stayed")
        // SwiftUI's undo made "laced" of it.
        let undone = history.undo(from: ("replaced", 8))
        #expect(undone == nil)
    }

    @Test("Under preservesTextUndo, a redo is carried through an edit before it")
    func preservingRedo() {
        var history = typedTwice()
        _ = history.undo(from: ("xyzONE TWO THREEabc", 3))
        history.noteWritten("ONE TWO THREEabc")
        history.followAppWrite(to: "ONE 2 THREEabc", preserving: true)
        let redone = history.redo(from: ("ONE 2 THREEabc", 0))
        #expect(redone?.text == "xyzONE 2 THREEabc")
        #expect(redone?.caret == 3)
    }

    /// "ONE TWO THREE" with "a" typed at its end, drawn in pass 7.
    private func typedA() -> TextUndoHistory<String, Int> {
        var history = TextUndoHistory<String, Int>()
        history.record(text: "ONE TWO THREE", caret: 13)
        history.noteWritten("ONE TWO THREEa")
        history.noteTyped(text: "ONE TWO THREEa", caret: 14)
        history.followAppWrite(to: "ONE TWO THREEa", drawnInPass: 7)
        return history
    }

    @Test("A write drawn in the frame of the typing is folded into its step, and the run goes on")
    func foldedWrite() {
        var history = typedA()
        history.followAppWrite(to: "ONE TWO THREEA", drawnInPass: 7, caret: 14)
        let recorded = history.record(text: "ONE TWO THREEA", caret: 14, continuingTyping: true)
        #expect(recorded == nil, "the next key began a step of its own")
        history.noteWritten("ONE TWO THREEAb")
        let undone = history.undo(from: ("ONE TWO THREEAb", 15))
        #expect(undone?.text == "ONE TWO THREE")
        #expect(undone?.caret == 13)
        let redone = history.redo(from: ("ONE TWO THREE", 13))
        #expect(redone?.text == "ONE TWO THREEAb")
    }

    @Test("The same write in a later frame is a barrier")
    func laterWriteIsABarrier() {
        var history = typedA()
        history.followAppWrite(to: "ONE TWO THREEA", drawnInPass: 8, caret: 14)
        let undone = history.undo(from: ("ONE TWO THREEA", 14))
        #expect(undone == nil)
    }

    @Test("A write in the frame of the typing, with a step of the app's since, is that step, undone and redone")
    func appStep() {
        let manager = UndoManager()
        manager.groupsByEvent = false
        let other = Flag()
        manager.beginUndoGrouping()
        manager.registerUndo(withTarget: other) { $0.on = false }
        manager.endUndoGrouping()
        var history = TextUndoHistory<String, Int>()
        history.record(text: "", caret: 0)
        history.noteWritten("teh ")
        history.followAppWrite(to: "teh ", drawnInPass: 7)
        // The app's step, newer than the typing's in the manager.
        history.followAppWrite(to: "the ", drawnInPass: 7, in: manager, caret: 4)
        // The app's undo puts its text back: the person's step is the newest.
        let undoneByApp = history.followAppWrite(to: "teh ")
        #expect(!undoneByApp, "the app's undo was taken for a barrier")
        let undone = history.undo(from: ("teh ", 4))
        #expect(undone?.text.isEmpty == true)
        history.noteWritten("")
        let redone = history.redo(from: ("", 0))
        #expect(redone?.text == "teh ")
        history.noteWritten("teh ")
        // The app's redo brings its text back, and the typing is undone past it.
        let redoneByApp = history.followAppWrite(to: "the ")
        #expect(!redoneByApp, "the app's redo was taken for a barrier")
        let undoneAgain = history.followAppWrite(to: "teh ")
        #expect(!undoneAgain)
        let typingUndone = history.undo(from: ("teh ", 4))
        #expect(typingUndone?.text.isEmpty == true)
    }
}

/// Something for the app's own undo step to change.
@MainActor
private final class Flag {
    var on = true
}

// MARK: - In a running app, field and editor alike

/// The app's text, which a test writes as the app would.
@MainActor
@Observable
private final class Notes {
    var text: String

    init(_ text: String) { self.text = text }

    /// Writes `new` as an undoable step of the app's own, registering its
    /// inverse with `manager`: what an autocorrection does.
    func set(_ new: String, undoManager manager: UndoManager?) {
        let old = text
        text = new
        manager?.registerUndo(withTarget: self) { notes in notes.set(old, undoManager: manager) }
    }
}

/// A control over the app's text, the text drawn below it in brackets. Its
/// `onChange` upper-cases what is typed, or corrects a typed "teh".
private struct Bound: View {
    enum Rewrite { case none, uppercase, autocorrect }

    let field: Bool
    let notes: Notes
    var rewrite = Rewrite.none
    @Environment(\.undoManager) private var undoManager

    var body: some View {
        VStack {
            if field {
                TextField("Text", text: Bindable(notes).text)
            } else {
                TextEditor(text: Bindable(notes).text).frame(height: 3)
            }
            Text("[\(notes.text)]")
        }
        .onChange(of: notes.text) { old, new in
            switch rewrite {
            case .none:
                break
            case .uppercase:
                if new != new.uppercased() { notes.text = new.uppercased() }
            case .autocorrect:
                if new == old + " ", new.hasSuffix("teh ") {
                    notes.set(String(new.dropLast(4)) + "the ", undoManager: undoManager)
                }
            }
        }
    }
}

@MainActor
@Suite("Undo through the app's write, in a field and an editor")
struct TextUndoAppWriteControlTests {
    private func makeApp(_ notes: Notes, field: Bool, rewrite: Bound.Rewrite = .none) -> TestApp {
        TestApp(width: 40, height: 8) { Bound(field: field, notes: notes, rewrite: rewrite) }
    }

    private func undo(_ app: TestApp) { app.press(.character("z"), modifiers: .control) }
    private func redo(_ app: TestApp) { app.press(.character("z"), modifiers: [.control, .shift]) }

    @Test("1: an onChange's rewrite is folded into the typing: undo gives back the text before it", arguments: [false, true])
    func folded(field: Bool) {
        let app = makeApp(Notes("ONE TWO THREE"), field: field, rewrite: .uppercase)
        app.press(.end)
        app.type("abc")
        #expect(app.screen.text.contains("[ONE TWO THREEABC]"), "precondition: the typing, upper-cased")
        undo(app)
        #expect(app.screen.text.contains("[ONE TWO THREE]"), "nothing undone, or not all of the run")
        redo(app)
        #expect(app.screen.text.contains("[ONE TWO THREEABC]"), "the redo")
    }

    @Test("2: any other write is a barrier: undo and redo stop at it", arguments: [false, true])
    func barrier(field: Bool) {
        let notes = Notes("ONE TWO THREE")
        let app = makeApp(notes, field: field)
        app.press(.end)
        app.type("abc")
        notes.text = "loaded"
        #expect(app.screen.text.contains("[loaded]"))
        undo(app)
        #expect(app.screen.text.contains("[loaded]"), "undo went past the app's write")

        let redoing = Notes("ONE TWO THREE")
        let second = makeApp(redoing, field: field)
        second.press(.end)
        second.type("abc")
        undo(second)
        #expect(second.screen.text.contains("[ONE TWO THREE]"), "precondition: the typing undone, to redo")
        redoing.text = "loaded"
        #expect(second.screen.text.contains("[loaded]"))
        redo(second)
        #expect(second.screen.text.contains("[loaded]"), "redo went past the app's write")
    }

    @Test("3: a write with a step of the app's own is that step: undo takes back just it, then the typing", arguments: [false, true])
    func appStep(field: Bool) {
        let app = makeApp(Notes(""), field: field, rewrite: .autocorrect)
        app.type("teh ")
        #expect(app.screen.text.contains("[the ]"), "precondition: corrected")
        undo(app)
        #expect(app.screen.text.contains("[teh ]"), "the correction is not a step of its own")
        undo(app)
        #expect(app.screen.text.contains("[]"), "the typing is not undone after it")
        redo(app)
        #expect(app.screen.text.contains("[teh ]"))
        redo(app)
        #expect(app.screen.text.contains("[the ]"), "the correction's redo")
    }

    @Test("4: a write under preservesTextUndo keeps the steps, moved around it", arguments: [false, true])
    func preserving(field: Bool) {
        let notes = Notes("ONE TWO THREE")
        let app = makeApp(notes, field: field)
        app.press(.end)
        app.type("abc")
        withTransaction(\.preservesTextUndo, true) { notes.text = ">> " + notes.text }
        #expect(app.screen.text.contains("[>> ONE TWO THREEabc]"))
        undo(app)
        #expect(app.screen.text.contains("[>> ONE TWO THREE]"), "the typing, moved by the app's edit, not undone")
        redo(app)
        #expect(app.screen.text.contains("[>> ONE TWO THREEabc]"))
    }
}
