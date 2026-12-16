//  🖥️ TUI — A Terminal UI framework for Swift
//  FocusKeyF7Tests.swift
//
//  F7 and Shift-F7 move the focus as Tab and Shift-Tab do, everywhere, unless
//  the app binds them itself, and the status bar names F7 only while the
//  focused view keeps Tab for itself (an editor that indents, an `onKeyPress`
//  for Tab on the way to it, an app's shortcut on Tab) and F7 moves the focus.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
import TUICommands
@testable import TUICore
@testable import TUIFoundation
import TUIPickers
import TUITesting
@testable import TUITestSupport
import TUITextInput

/// What the views under test were asked to do.
private final class Heard: @unchecked Sendable {
    var log: [String] = []
    var text = ""
    var choice = 0
    var textBinding: Binding<String> { Binding(get: { self.text }, set: { self.text = $0 }) }
    var choiceBinding: Binding<Int> { Binding(get: { self.choice }, set: { self.choice = $0 }) }
}

private let f7 = KeyEvent(key: .f7)
private let shiftF7 = KeyEvent(key: .f7, shift: true)

@MainActor
@Suite("F7 moves the focus")
struct FocusKeyF7Tests {
    @Test("F7 and Shift-F7 move the focus as Tab and Shift-Tab do")
    func movesLikeTab() {
        let heard = Heard()
        let app = TestApp(width: 40, height: 6) {
            HStack {
                Button("One") { heard.log.append("one") }
                Button("Two") { heard.log.append("two") }
            }
        }
        app.press(f7)
        app.press(.enter)
        #expect(heard.log == ["two"])
        app.press(shiftF7)
        app.press(.enter)
        #expect(heard.log == ["two", "one"])
    }

    @Test("F7 and Shift-F7 leave an editor that keeps Tab to indent, and type nothing")
    func leavesAnIndentingEditor() {
        let heard = Heard()
        let app = TestApp(width: 40, height: 10) {
            VStack {
                TextEditor(text: heard.textBinding).frame(height: 3).textEditorIndentation("  ")
                Button("Next") { heard.log.append("next") }
            }
        }
        app.press(.tab)
        #expect(heard.text == "  ", "Tab indents")
        app.press(f7)
        app.press(.enter)
        #expect(heard.log == ["next"], "the focus left the editor for the button")
        app.press(shiftF7)
        app.type("a")
        #expect(heard.text == "  a", "and came back to it")
    }

    @Test("F7 moves the focus past a view whose onKeyPress takes Tab")
    func passesAKeyPressOnTab() {
        let heard = Heard()
        let app = TestApp(width: 40, height: 6) {
            HStack {
                Button("One") { heard.log.append("one") }
                    .onKeyPress(.tab) {
                        heard.log.append("tab")
                        return .handled
                    }
                Button("Two") { heard.log.append("two") }
            }
        }
        app.press(.tab)
        app.press(f7)
        app.press(.enter)
        #expect(heard.log == ["tab", "two"])
    }

    @Test("F7 closes an open drop-down and moves on, as Tab does")
    func closesAnOpenPicker() {
        let heard = Heard()
        let app = TestApp(width: 40, height: 12) {
            VStack {
                Picker("Size", selection: heard.choiceBinding) {
                    Text("Small").tag(0)
                    Text("Large").tag(1)
                }
                .pickerStyle(.menu)
                Button("Next") { heard.log.append("next") }
            }
        }
        app.press(.enter)
        app.press(f7)
        app.press(.enter)
        #expect(heard.log == ["next"])
        #expect(heard.choice == 0)
    }

    /// F7 as a `KeyEquivalent`: AppKit's function-key scalar, as SwiftUI
    /// source names it.
    private static let f7Equivalent = KeyEquivalent("\u{F70A}")

    @Test("An app's shortcut on F7 or Shift-F7 keeps the key, and the focus stays", arguments: [false, true])
    func appShortcutKeepsF7(shift: Bool) {
        let heard = Heard()
        let app = TestApp(width: 40, height: 6) {
            HStack {
                Button("One") { heard.log.append("one") }
                Button("Two") { heard.log.append("two") }
                Button("Outline") { heard.log.append("outline") }
                    .keyboardShortcut(Self.f7Equivalent, modifiers: shift ? .shift : [])
            }
        }
        app.press(shift ? shiftF7 : f7)
        app.press(.enter)
        #expect(heard.log == ["outline", "one"])
    }

    @Test("An app's shortcut on F7 keeps the key from an editor that indents")
    func appShortcutKeepsF7FromAnEditor() {
        let heard = Heard()
        let app = TestApp(width: 40, height: 10) {
            VStack {
                TextEditor(text: heard.textBinding).frame(height: 3).textEditorIndentation("  ")
                Button("Outline") { heard.log.append("outline") }.keyboardShortcut(Self.f7Equivalent, modifiers: [])
            }
        }
        app.press(f7)
        app.type("a")
        #expect(heard.log == ["outline"])
        #expect(heard.text == "a", "the editor kept the focus")
    }

    @Test("A menu command on F7 keeps the key")
    func menuCommandKeepsF7() {
        let app = TestApp(OutlineApp(), width: 40, height: 8)
        app.press(f7)
        app.press(.enter)
        #expect(OutlineLog.shared.entries == ["outline", "one"])
    }

    // MARK: - The status bar

    /// Whether the bar names F7 with `view` drawn and its first control focused.
    private func namesF7<V: View>(_ view: V) -> Bool {
        let harness = InputChainHarness(width: 50, height: 10)
        harness.frame(view)
        harness.frame(view)
        return harness.statusBar.currentItems.contains { $0.shortcut == Shortcut.f7 }
    }

    @Test("The bar names F7 while an editor that indents has the focus")
    func barNamesF7ForAnIndentingEditor() {
        let heard = Heard()
        #expect(namesF7(TextEditor(text: heard.textBinding).frame(height: 3).textEditorIndentation("  ")))
        #expect(!namesF7(TextEditor(text: heard.textBinding).frame(height: 3)), "a plain editor lets Tab go")
    }

    @Test("The bar names F7 while an onKeyPress on the way to the focus takes Tab or Shift-Tab")
    func barNamesF7ForAKeyPressOnTab() {
        #expect(namesF7(Button("One") {}.onKeyPress(.tab) { .handled }))
        #expect(namesF7(VStack { Button("One") {} }.onKeyPress(keys: [.tab]) { _ in .handled }))
        #expect(!namesF7(Button("One") {}.onKeyPress(.space) { .handled }))
        #expect(!namesF7(Button("One") {}))
    }

    @Test("An app's shortcut on Tab runs instead of moving the focus, and the bar names F7, which still does")
    func shortcutOnTabWins() {
        let heard = Heard()
        // A view for each: a shortcut's carrier is claimed by the first render
        // of it, so one value shown twice registers its key only once.
        func view() -> some View {
            HStack {
                Button("One") { heard.log.append("one") }
                Button("Two") { heard.log.append("two") }
                Button("Shortcut") { heard.log.append("shortcut") }.keyboardShortcut(.tab, modifiers: [])
            }
        }
        #expect(namesF7(view()))
        let app = TestApp(width: 40, height: 6) { view() }
        app.press(.tab)
        #expect(heard.log == ["shortcut"], "the shortcut ran")
        app.press(.enter)
        #expect(heard.log == ["shortcut", "one"], "and the focus stayed on the first button")
        app.press(.f7)
        app.press(.enter)
        #expect(heard.log == ["shortcut", "one", "two"], "F7 moved it on")
    }

    @Test("An app's shortcut on Shift-Tab runs instead of moving the focus back")
    func shortcutOnBackTabWins() {
        let heard = Heard()
        let app = TestApp(width: 40, height: 6) {
            HStack {
                Button("One") { heard.log.append("one") }
                Button("Two") { heard.log.append("two") }
                Button("Back") { heard.log.append("back") }.keyboardShortcut(.tab, modifiers: .shift)
            }
        }
        app.press(.tab)
        app.press(.tab, modifiers: .shift)
        app.press(.enter)
        #expect(heard.log == ["back", "two"])
    }

    @Test("The bar doesn't name F7 where F7 itself is taken first")
    func barIgnoresF7TakenFirst() {
        let heard = Heard()
        let indenting = TextEditor(text: heard.textBinding).frame(height: 3).textEditorIndentation("  ")
        #expect(!namesF7(indenting.onKeyPress(Self.f7Equivalent) { .handled }), "an onKeyPress for F7 on the way to the focus")
        #expect(!namesF7(VStack { indenting }.onKeyPress(keys: [Self.f7Equivalent]) { _ in .handled }), "or around it")
        #expect(!namesF7(VStack {
            indenting
            Button("Outline") {}.keyboardShortcut(Self.f7Equivalent, modifiers: [])
        }), "an app's shortcut on F7")
        #expect(namesF7(indenting.onKeyPress(KeyEquivalent("\u{F70B}")) { .handled }), "another key leaves F7 named")
    }

    @Test("The bar's F7 is named in the app's language")
    func barLabel() {
        let heard = Heard()
        let harness = InputChainHarness(width: 50, height: 10)
        let view = TextEditor(text: heard.textBinding).frame(height: 3).textEditorIndentation("  ")
        harness.frame(view)
        harness.frame(view)
        #expect(harness.statusBar.currentItems.first { $0.shortcut == Shortcut.f7 }?.label == "next")
    }
}

/// What the outline app's command and buttons ran.
@MainActor
private final class OutlineLog {
    static let shared = OutlineLog()
    var entries: [String] = []
}

/// An app with a menu command on F7.
private struct OutlineApp: App {
    var body: some Scene {
        WindowGroup {
            HStack {
                Button("One") { OutlineLog.shared.entries.append("one") }
                Button("Two") { OutlineLog.shared.entries.append("two") }
            }
        }
        .commands {
            CommandMenu("Outline") {
                Button("Toggle Outline") { OutlineLog.shared.entries.append("outline") }
                    .keyboardShortcut(KeyEquivalent("\u{F70A}"), modifiers: [])
            }
        }
    }
}
