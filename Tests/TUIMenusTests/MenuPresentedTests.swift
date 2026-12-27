//  🖥️ TUI — A Terminal UI framework for Swift
//  MenuPresentedTests.swift
//
//  A `Menu`'s `isPresented:` binding: the app opens and closes the pop-up
//  menu with it, the menu writes it back, and it is that menu's alone.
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

    var isOpenBinding: Binding<Bool> {
        Binding(get: { self.isOpen }, set: { self.isOpen = $0 })
    }
}

@MainActor
@Suite("isPresented on Menu")
struct MenuPresentedTests {
    @Test("Opening and dismissing a Menu via isPresented:")
    func opensAndDismissesMenuProgrammatically() {
        let model = MenuPresentedModel()
        let app = TestApp(width: 40, height: 12) {
            VStack {
                Button("Other") {}
                Menu("Actions", isPresented: model.isOpenBinding) {
                    Button("Alpha") { model.picked = "Alpha" }
                    Button("Beta") { model.picked = "Beta" }
                }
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

    // The binding was once a modifier that reached every menu below it: the
    // submenus among a menu's items, and any other menu in the same subtree.
    @Test("The binding opens its own menu: not a submenu among its items, nor a menu beside it")
    func opensOnlyItsOwnMenu() {
        let model = MenuPresentedModel()
        let app = TestApp(width: 60, height: 16) {
            VStack {
                Menu("Actions", isPresented: model.isOpenBinding) {
                    Button("Alpha") {}
                    Menu("More") {
                        Button("Deep") {}
                    }
                }
                Menu("Sibling") {
                    Button("Other") {}
                }
            }
        }

        model.isOpen = true
        let open = app.screen.text
        #expect(open.contains("Alpha") && open.contains("More"), "the menu is open, its submenu a row of it\n\(open)")
        #expect(!open.contains("Deep"), "the submenu is closed\n\(open)")
        #expect(!open.contains("Other"), "the menu beside it is closed\n\(open)")

        // Closing it writes the binding once, to false, and opens nothing.
        app.press(.escape)
        let closed = app.screen.text
        #expect(!model.isOpen)
        #expect(!closed.contains("Alpha") && !closed.contains("Deep") && !closed.contains("Other"), "\(closed)")
    }

    @Test("An inline menu ignores the binding and leaves it as the app set it")
    func inlineMenuIgnoresTheBinding() {
        let model = MenuPresentedModel()
        let app = TestApp(width: 40, height: 12) {
            Menu("Actions", isPresented: model.isOpenBinding) {
                Button("Alpha") {}
            }
            .menuStyle(.inline)
        }

        #expect(app.screen.text.contains("Alpha"), "an inline menu's items are always drawn")
        model.isOpen = true
        #expect(app.screen.text.contains("Alpha"), "\(app.screen.text)")
        #expect(model.isOpen, "nothing opened, and nothing wrote the binding")
    }
}
