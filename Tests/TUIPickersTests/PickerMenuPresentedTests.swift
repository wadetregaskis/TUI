//  🖥️ TUI — A Terminal UI framework for Swift
//  PickerMenuPresentedTests.swift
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
}

@MainActor
@Suite("menuPresented on pop-up Picker")
struct PickerMenuPresentedTests {
    @Test("Opening an unfocused/non-focusable pop-up Picker via .menuPresented(_:)")
    func opensUnfocusedPickerProgrammatically() {
        let model = PickerPresentedModel()
        let app = TestApp(width: 40, height: 12) {
            VStack {
                Button("Host") {}
                Picker("Type", selection: Binding(get: { model.kind }, set: { model.kind = $0 })) {
                    Text("String").tag("String")
                    Text("Number").tag("Number")
                    Text("Boolean").tag("Boolean")
                }
                .focusable(false)
                .menuPresented(Binding(get: { model.isOpen }, set: { model.isOpen = $0 }))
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
}
