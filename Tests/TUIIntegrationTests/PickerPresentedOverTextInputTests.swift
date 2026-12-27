//  🖥️ TUI — A Terminal UI framework for Swift
//  PickerPresentedOverTextInputTests.swift
//
//  A pop-up `Picker` opened by its `isPresented:` binding while a text input
//  has the focus. The drop-down takes no focus, so its keys are a handler on
//  the section it grabs, and a focused text input is offered every key before
//  such a handler is: the arrows moved the caret, a letter was typed into the
//  field, Return submitted it, and Tab left the drop-down open. The drop-down
//  holds the keyboard however it was opened, so its keys come first.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing
import TUICore
import TUIFoundation
import TUIPickers
import TUITesting
import TUITextInput

@MainActor
@Observable
private final class PresentedOverTextModel {
    var name = ""
    var kind = "String"
    var isOpen = false
    var submitted = 0

    var nameBinding: Binding<String> {
        Binding(get: { self.name }, set: { self.name = $0 })
    }
    var kindBinding: Binding<String> {
        Binding(get: { self.kind }, set: { self.kind = $0 })
    }
    var isOpenBinding: Binding<Bool> {
        Binding(get: { self.isOpen }, set: { self.isOpen = $0 })
    }
}

/// The picker under test, below whatever has the focus.
@MainActor
private func kindPicker(_ model: PresentedOverTextModel) -> some View {
    Picker("Type", selection: model.kindBinding, isPresented: model.isOpenBinding) {
        Text("String").tag("String")
        Text("Number").tag("Number")
        Text("Boolean").tag("Boolean")
    }
}

@MainActor
@Suite("A pop-up Picker opened by its binding while a text input has the focus")
struct PickerPresentedOverTextInputTests {
    @Test("The arrows, a typed letter and Return are the drop-down's, not the focused text field's")
    func keysGoToTheDropDownNotTheField() {
        let model = PresentedOverTextModel()
        let app = TestApp(width: 40, height: 14) {
            VStack {
                TextField("Name", text: model.nameBinding).onSubmit { model.submitted += 1 }
                kindPicker(model)
            }
        }
        app.type("Ada")
        #expect(model.name == "Ada", "precondition: the field has the focus")

        model.isOpen = true
        #expect(app.screen.text.contains("Boolean"), "precondition: the drop-down is open\n\(app.screen.text)")

        app.press(.down)
        app.type("b")
        #expect(model.name == "Ada", "the letter is the drop-down's type select, not the field's text")
        app.press(.enter)
        _ = app.screen
        #expect(model.kind == "Boolean", "Down then b highlight Boolean, and Return chooses it")
        #expect(model.submitted == 0, "Return did not submit the field")
        #expect(!model.isOpen, "choosing closes the drop-down and writes the binding")

        // Closed, the keyboard is the field's again, its caret where it was.
        app.type("x")
        #expect(model.name == "Adax", "\(app.screen.text)")
    }

    @Test("Escape closes the drop-down and leaves the field's text and the selection alone")
    func escapeClosesTheDropDown() {
        let model = PresentedOverTextModel()
        let app = TestApp(width: 40, height: 14) {
            VStack {
                TextField("Name", text: model.nameBinding)
                kindPicker(model)
            }
        }
        app.type("Ada")
        model.isOpen = true
        app.press(.down)
        app.press(.escape)
        _ = app.screen
        #expect(!model.isOpen)
        #expect(model.kind == "String" && model.name == "Ada")
    }

    @Test("With a text editor focused, Down and Return are the drop-down's: no caret move, no line break")
    func keysGoToTheDropDownNotTheEditor() {
        let model = PresentedOverTextModel()
        let app = TestApp(width: 40, height: 16) {
            VStack {
                TextEditor(text: model.nameBinding).frame(height: 3)
                kindPicker(model)
            }
        }
        app.type("one")
        #expect(model.name == "one", "precondition: the editor has the focus")

        model.isOpen = true
        #expect(app.screen.text.contains("Boolean"), "precondition: the drop-down is open\n\(app.screen.text)")

        app.press(.down)
        app.press(.enter)
        _ = app.screen
        #expect(model.kind == "Number", "Down highlights Number, and Return chooses it")
        #expect(model.name == "one", "Return broke no line in the editor")
        #expect(!model.isOpen)
    }

    @Test("Tab closes the drop-down, and then moves the focus on from the field")
    func tabClosesTheDropDown() {
        let model = PresentedOverTextModel()
        let app = TestApp(width: 40, height: 14) {
            VStack {
                TextField("Name", text: model.nameBinding)
                kindPicker(model)
            }
        }
        app.type("Ada")
        let fieldID = app.focusedID
        model.isOpen = true
        #expect(app.screen.text.contains("Boolean"), "precondition: the drop-down is open\n\(app.screen.text)")

        app.press(.tab)
        #expect(!model.isOpen, "Tab closes the drop-down and writes the binding")
        #expect(!app.screen.text.contains("Boolean"), "\(app.screen.text)")
        #expect(app.focusedID != fieldID, "and the focus moves on, as Tab does from a focused picker")
        #expect(model.kind == "String" && model.name == "Ada")
    }
}
