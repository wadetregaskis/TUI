//  🖥️ TUI — A Terminal UI framework for Swift
//  PickerMenuPresentedTests.swift
//
//  A `Picker`'s `isPresented:` binding: the app opens and closes a pop-up
//  picker's drop-down with it, the picker writes it back, it is that picker's
//  alone, and a picker of another style ignores it.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing
import TUICore
import TUIFoundation
import TUIPickers
import TUITesting

@MainActor
@Observable
private final class PickerPresentedModel {
    var isOpen = false
    var kind = "String"
    var unit = "Metre"

    var isOpenBinding: Binding<Bool> {
        Binding(get: { self.isOpen }, set: { self.isOpen = $0 })
    }
    var kindBinding: Binding<String> {
        Binding(get: { self.kind }, set: { self.kind = $0 })
    }
    var unitBinding: Binding<String> {
        Binding(get: { self.unit }, set: { self.unit = $0 })
    }
}

@MainActor
@Suite("isPresented on pop-up Picker")
struct PickerMenuPresentedTests {
    @Test("Opening an unfocused/non-focusable pop-up Picker via isPresented:")
    func opensUnfocusedPickerProgrammatically() {
        let model = PickerPresentedModel()
        let app = TestApp(width: 40, height: 12) {
            VStack {
                Button("Host") {}
                Picker("Type", selection: model.kindBinding, isPresented: model.isOpenBinding) {
                    Text("String").tag("String")
                    Text("Number").tag("Number")
                    Text("Boolean").tag("Boolean")
                }
                .focusable(false)
            }
        }

        #expect(!app.screen.text.contains("Boolean"))

        // Open programmatically while "Host" keeps focus and the Picker is not a Tab stop.
        model.isOpen = true
        #expect(app.screen.text.contains("Number"), "\(app.screen.text)")
        #expect(app.screen.text.contains("Boolean"), "\(app.screen.text)")

        // Arrow down to Number and press Enter.
        app.press(.down)
        app.press(.enter)
        _ = app.screen
        #expect(model.kind == "Number")
        #expect(!model.isOpen)

        // Open again and dismiss with Escape.
        model.isOpen = true
        #expect(app.screen.text.contains("Boolean"))
        app.press(.escape)
        _ = app.screen
        #expect(!model.isOpen)
        #expect(model.kind == "Number")
    }

    // The binding was once a modifier that reached every picker below it.
    @Test("The binding opens its own picker, not the picker beside it")
    func opensOnlyItsOwnPicker() {
        let model = PickerPresentedModel()
        let app = TestApp(width: 40, height: 14) {
            VStack {
                Picker("Type", selection: model.kindBinding, isPresented: model.isOpenBinding) {
                    Text("String").tag("String")
                    Text("Number").tag("Number")
                }
                Picker("Unit", selection: model.unitBinding) {
                    Text("Metre").tag("Metre")
                    Text("Furlong").tag("Furlong")
                }
            }
        }

        model.isOpen = true
        let open = app.screen.text
        #expect(open.contains("Number"), "the picker's drop-down is open\n\(open)")
        #expect(!open.contains("Furlong"), "the drop-down of the picker beside it is closed\n\(open)")
    }

    @Test("A picker of another style ignores the binding and leaves it as the app set it")
    func otherStylesIgnoreTheBinding() {
        let model = PickerPresentedModel()
        let app = TestApp(width: 40, height: 12) {
            Picker("Type", selection: model.kindBinding, isPresented: model.isOpenBinding) {
                Text("String").tag("String")
                Text("Number").tag("Number")
            }
            .pickerStyle(.segmented)
        }

        let before = app.screen.text
        model.isOpen = true
        #expect(app.screen.text == before, "nothing opened\n\(app.screen.text)")
        #expect(model.isOpen, "and nothing wrote the binding")
        #expect(model.kind == "String")
    }

    @Test("Opening programmatically snaps the highlight off a selectionDisabled selected option")
    func programmaticOpenSkipsDisabledSelection() {
        let model = PickerPresentedModel()
        let app = TestApp(width: 40, height: 12) {
            Picker("Type", selection: model.kindBinding, isPresented: model.isOpenBinding) {
                Text("String").tag("String").selectionDisabled(true)
                Text("Number").tag("Number")
                Text("Boolean").tag("Boolean")
            }
        }

        model.isOpen = true
        #expect(app.screen.text.contains("Number"))
        app.press(.enter)
        _ = app.screen
        #expect(!model.isOpen)
        #expect(model.kind == "Number", "expected nearest enabled option, got \(model.kind)")
    }
}
