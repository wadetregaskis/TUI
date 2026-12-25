//  🖥️ TUI — A Terminal UI framework for Swift
//  MenuPresentedTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing
import TUICore
import TUIFoundation
import TUIMenus
import TUITesting

@MainActor
@Observable
private final class MenuPresentedModel {
    var isOpen = false
    var picked: String?
}

@MainActor
@Suite("menuPresented on Menu")
struct MenuPresentedTests {
    @Test("Opening and dismissing a Menu via .menuPresented(_:)")
    func opensAndDismissesMenuProgrammatically() {
        let model = MenuPresentedModel()
        let app = TestApp(width: 40, height: 12) {
            VStack {
                Button("Other") {}
                Menu("Actions") {
                    Button("Alpha") { model.picked = "Alpha" }
                    Button("Beta") { model.picked = "Beta" }
                }
                .menuPresented(Binding(get: { model.isOpen }, set: { model.isOpen = $0 }))
            }
        }

        #expect(!app.screen.text.contains("Alpha"))

        // Programmatically open even while "Other" holds focus.
        model.isOpen = true
        #expect(app.screen.text.contains("Alpha"), "\(app.screen.text)")
        #expect(app.screen.text.contains("Beta"), "\(app.screen.text)")

        // Escape closes and resets the binding.
        app.press(.escape)
        _ = app.screen
        #expect(!model.isOpen)
        #expect(!app.screen.text.contains("Alpha"))

        // Re-open, navigate to Beta, and choose it.
        model.isOpen = true
        #expect(app.screen.text.contains("Beta"))
        app.press(.down)
        app.press(.enter)
        _ = app.screen
        #expect(model.picked == "Beta")
        #expect(!model.isOpen)
    }
}
