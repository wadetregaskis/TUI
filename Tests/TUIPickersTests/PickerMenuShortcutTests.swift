//  🖥️ TUI — A Terminal UI framework for Swift
//  PickerMenuShortcutTests.swift
//
//  Picker options inside a Menu or CommandMenu show .keyboardShortcutHint(_:)
//  and .keyboardShortcut(_:) in the menu's shortcut column, list them in F1
//  Keyboard Shortcuts, and fire .keyboardShortcut(_:) even while closed.
//
//  Created by LAYERED.work
//  License: MIT

import Observation
import Testing

@testable import TUIApp
@testable import TUICommands
@testable import TUIFoundation
import TUIMenus
import TUIPickers
import TUITesting

@Observable
@MainActor
private final class PickerMenuModel {
    var view = 0
}

private struct PickerMenuPage: View {
    let model: PickerMenuModel

    var body: some View {
        let model = model
        Menu("Views") {
            Picker("Show", selection: Bindable(model).view) {
                Text("Heavy")
                    .keyboardShortcutHint(KeyboardShortcut("v", modifiers: .control))
                    .tag(0)
                Text("Chart")
                    .keyboardShortcutHint(KeyboardShortcut("g", modifiers: .control))
                    .tag(1)
            }
            .pickerStyle(.inline)
            .labelsHidden()
            Divider()
            Button("Other") {}
                .keyboardShortcutHint(KeyboardShortcut("o", modifiers: .control))
        }
    }
}

private struct PickerCommandMenuApp: App {
    let model: PickerMenuModel
    init() { self.model = PickerMenuModel() }
    init(model: PickerMenuModel) { self.model = model }

    var body: some Scene {
        let model = model
        WindowGroup {
            Text("View: \(model.view)")
        }
        .commands {
            CommandMenu("Views") {
                Picker("Show", selection: Bindable(model).view) {
                    Text("Heavy")
                        .keyboardShortcut("v", modifiers: .control)
                        .tag(0)
                    Text("Chart")
                        .keyboardShortcut("g", modifiers: .control)
                        .tag(1)
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
        }
    }
}

@MainActor
@Suite("Picker option shortcuts in menus")
struct PickerMenuShortcutTests {
    @Test("Inline picker options in a Menu display their keyboardShortcutHint in the shortcut column")
    func inlinePickerShowsShortcutHints() {
        let model = PickerMenuModel()
        let app = TestApp(width: 40, height: 12) { PickerMenuPage(model: model) }
        app.press(.enter)
        let screen = app.screen
        #expect(screen.contains("Heavy") && screen.contains("⌃V"), "expected ⌃V hint on Heavy:\n\(screen)")
        #expect(screen.contains("Chart") && screen.contains("⌃G"), "expected ⌃G hint on Chart:\n\(screen)")
        #expect(screen.contains("Other") && screen.contains("⌃O"), "expected ⌃O hint on Other:\n\(screen)")
    }

    @Test("Inline picker options in a CommandMenu fire .keyboardShortcut while closed and appear in F1")
    func commandMenuPickerRegistersShortcuts() {
        let model = PickerMenuModel()
        let app = TestApp(PickerCommandMenuApp(model: model), width: 60, height: 40)
        #expect(app.screen.contains("View: 0"))

        app.press(.character("g"), modifiers: .control)
        #expect(model.view == 1, "⌃G should select Chart while menu is closed")
        #expect(app.screen.contains("View: 1"))

        app.press(.f1)
        let shortcutsScreen = app.screen
        #expect(shortcutsScreen.contains("Heavy") && shortcutsScreen.contains("⌃V"), "F1 should list Heavy ⌃V:\n\(shortcutsScreen)")
        #expect(shortcutsScreen.contains("Chart") && shortcutsScreen.contains("⌃G"), "F1 should list Chart ⌃G:\n\(shortcutsScreen)")
    }
}
