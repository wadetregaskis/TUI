//  🖥️ TUI — A Terminal UI framework for Swift
//  AppShortcutOverControlChordTests.swift
//
//  An app's keyboard shortcut takes a chord from the focused control that
//  binds it (the owner's ruling Q1215-TABKEY, 2026-12-15: "app shortcuts win
//  over built-in ones, in general"). Under the default `.commandKey(.control)`
//  a list's ⌃A, ⌃S and ⌃R are also the app's ⌘A, ⌘S and ⌘R, and the
//  app's Save fired never while a list held the focus. So did `.refreshable`'s
//  ⌃R and a `.draggable`'s ⌃R pick-up. A bare key stays the control's.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIDragAndDrop
@testable import TUIFoundation
import TUILists
import TUITesting
@testable import TUITestSupport

@MainActor
@Suite("An app's shortcut takes a chord from the focused control")
struct AppShortcutOverControlChordTests {

    private final class Model {
        var selection = Set<String>()
        var items = ["alpha", "beta", "gamma"]
        var shortcuts = 0
        var refreshes = 0
    }

    /// A multi-selection list, focused, and a button with `shortcut` on it.
    private func selectableList(_ model: Model, shortcut: KeyboardShortcut?) -> TestApp {
        TestApp(width: 30, height: 10) {
            VStack {
                List(
                    selection: Binding(get: { model.selection }, set: { model.selection = $0 })
                ) {
                    ForEach(model.items, id: \.self) { Text(verbatim: $0) }
                }
                .frame(height: 5)
                Button("Act") { model.shortcuts += 1 }
                    .keyboardShortcut(shortcut)
            }
        }
    }

    /// A reorderable list, focused, and a button with `shortcut` on it.
    private func reorderableList(_ model: Model, shortcut: KeyboardShortcut) -> TestApp {
        TestApp(width: 30, height: 10) {
            VStack {
                List {
                    ForEach(model.items, id: \.self) { Text(verbatim: $0) }
                        .onMove { model.items.move(fromOffsets: $0, toOffset: $1) }
                }
                .refreshable { model.refreshes += 1 }
                .frame(height: 5)
                Button("Act") { model.shortcuts += 1 }
                    .keyboardShortcut(shortcut)
            }
        }
    }

    @Test("The app's ⌘A takes ⌃A from a list, which selects nothing")
    func selectAllGivesWay() {
        let model = Model()
        let app = selectableList(model, shortcut: KeyboardShortcut("a"))
        #expect(app.focusedID != nil)
        #expect(app.press(.character("a"), modifiers: .control))
        #expect(model.shortcuts == 1)
        #expect(model.selection.isEmpty)
    }

    @Test("Without the app's shortcut, ⌃A still selects every row")
    func selectAllWithoutShortcut() {
        let model = Model()
        let app = selectableList(model, shortcut: nil)
        #expect(app.press(.character("a"), modifiers: .control))
        #expect(model.shortcuts == 0)
        #expect(model.selection == ["alpha", "beta", "gamma"])
    }

    @Test("The app's ⌥↑ takes it from a list, which moves no row")
    func moveRowGivesWay() {
        let model = Model()
        let app = reorderableList(model, shortcut: KeyboardShortcut(.upArrow, modifiers: .option))
        app.press(.down)
        app.press(.down)
        #expect(app.press(.up, modifiers: .option))
        #expect(model.shortcuts == 1)
        #expect(model.items == ["alpha", "beta", "gamma"])
    }

    @Test("A bare key stays the list's")
    func bareKeyStaysTheLists() {
        let model = Model()
        let app = selectableList(model, shortcut: KeyboardShortcut(.downArrow, modifiers: []))
        #expect(app.press(.down), "the list moved its cursor")
        #expect(model.shortcuts == 0)
    }

    @Test("The app's ⌘R takes ⌃R from a refreshable list, which neither refreshes nor picks a row up")
    func refreshAndPickUpGiveWay() async {
        let model = Model()
        let app = reorderableList(model, shortcut: KeyboardShortcut("r"))
        #expect(app.press(.character("r"), modifiers: .control))
        await yieldToSpawnedWork()
        #expect(model.shortcuts == 1)
        #expect(model.refreshes == 0)
        // Nothing in hand: Down moves the cursor, and Return drops nothing.
        app.press(.down)
        app.press(.enter)
        #expect(model.items == ["alpha", "beta", "gamma"])
    }

    @Test("The app's ⌘R takes ⌃R from a focused draggable, which starts no carry")
    func draggablePickUpGivesWay() {
        let model = Model()
        let app = TestApp(width: 30, height: 6) {
            VStack {
                Text("chip").draggable("chip")
                Button("Act") { model.shortcuts += 1 }
                    .keyboardShortcut("r")
            }
        }
        let chip = app.focusedID
        #expect(chip != nil)
        #expect(app.press(.character("r"), modifiers: .control))
        #expect(model.shortcuts == 1)
        // No carry: Tab moves the focus, rather than the carried chip.
        app.press(.tab)
        #expect(app.focusedID != chip)
    }
}
