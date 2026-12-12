//  🖥️ TUI — A Terminal UI framework for Swift
//  ModifiedKeyTests.swift
//
//  A key reported with a command modifier — Control, ⌘, or Option on a key
//  that types nothing — does only what something claims by its chord, never
//  the plain key's action (owner ruling MODKEY-1, 2026-12-09). Shift and
//  Option on a typing key still type what the layout gave them; Caps Lock is
//  no modifier; a legacy terminal's Ctrl-M is still Return. SwiftUI's own,
//  measured: Tools/SwiftUIProbes/Modified Return and the default button
//  (MODKEY-1)/.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
import TUIPresentation
import TUITesting
@testable import TUITestSupport
import TUITextInput

/// What the page heard.
@MainActor
private final class Heard {
    var log: [String] = []
    var text = ""
    var isOn = false
    var presented = true

    var textBinding: Binding<String> { Binding(get: { self.text }, set: { self.text = $0 }) }
}

/// The key events a terminal's report decodes to: under the kitty keyboard
/// protocol, as TUI asks a terminal that speaks it for, or in the legacy
/// encoding.
@MainActor
private func keys(_ report: String, enhanced: Bool = true) -> [KeyEvent] {
    let terminal = Terminal()
    var staged = Array(report.utf8)
    unsafe terminal.readSource = { buffer in
        let count = min(staged.count, buffer.count)
        for index in 0..<count { unsafe buffer[index] = staged[index] }
        staged.removeFirst(count)
        return count
    }
    if enhanced { terminal.keyboardEnhancement = .requested }
    var events: [KeyEvent] = []
    while let input = terminal.readEvent() {
        if case .key(let event) = input { events.append(event) }
    }
    return events
}

/// Sends `report` to `app` as the terminal would.
@MainActor
private func send(_ report: String, to app: TestApp, enhanced: Bool = true) {
    let events = keys(report, enhanced: enhanced)
    #expect(!events.isEmpty, "the report decoded to no key")
    for event in events { app.press(event) }
}

/// A dialog's page: a field, and an OK button that is the default button.
@MainActor
private func dialog(_ heard: Heard) -> TestApp {
    TestApp(width: 40, height: 8) {
        VStack {
            TextField("Name", text: heard.textBinding)
            Button("OK") { heard.log.append("default") }.keyboardShortcut(.defaultAction)
        }
    }
}

@MainActor
@Suite("Keys held with a command modifier")
struct ModifiedKeyTests {

    // MARK: - Return

    @Test("Ctrl-, Cmd- and Option-Return don't press the default button")
    func modifiedReturnPressesNoDefaultButton() {
        for chord in [
            KeyEvent(key: .enter, ctrl: true), KeyEvent(key: .enter, command: true),
            KeyEvent(key: .enter, alt: true), KeyEvent(key: .enter, ctrl: true, alt: true),
        ] {
            let heard = Heard()
            let app = TestApp(width: 40, height: 8) {
                VStack {
                    Text("Save the file?")
                    Button("OK") { heard.log.append("default") }.keyboardShortcut(.defaultAction)
                }
            }
            app.press(chord)
            #expect(heard.log.isEmpty, "\(chord)")
            app.press(.enter)
            #expect(heard.log == ["default"], "plain Return, the control")
        }
    }

    @Test("A focused button isn't pressed by Option-Return or Ctrl-Space")
    func focusedButtonTakesNoChord() {
        let heard = Heard()
        let app = TestApp(width: 40, height: 8) {
            Button("Press") { heard.log.append("pressed") }
        }
        app.press(KeyEvent(key: .enter, alt: true))
        app.press(KeyEvent(key: .space, ctrl: true))
        #expect(heard.log.isEmpty)
        app.press(.space)
        #expect(heard.log == ["pressed"])
    }

    @Test("Ctrl- and Option-Return submit no field on one line, nor press the default button from it")
    func modifiedReturnSubmitsNoField() {
        for chord in [KeyEvent(key: .enter, ctrl: true), KeyEvent(key: .enter, alt: true)] {
            let heard = Heard()
            let app = TestApp(width: 40, height: 8) {
                VStack {
                    TextField("Name", text: heard.textBinding).onSubmit { heard.log.append("submit") }
                    Button("OK") { heard.log.append("default") }.keyboardShortcut(.defaultAction)
                }
            }
            app.type("a")
            app.press(chord)
            #expect(heard.log.isEmpty, "\(chord)")
            #expect(heard.text == "a")
            app.press(.enter)
            #expect(heard.log == ["submit"])
        }
        let heard = Heard()
        let app = dialog(heard)
        app.press(KeyEvent(key: .enter, ctrl: true))
        #expect(heard.log.isEmpty, "a field without onSubmit let the chord through to the default button")
    }

    /// As SwiftUI's vertical field does: ⌥↩ a newline, ⌃↩ a line separator
    /// (U+2028), and ⇧↩ submits, as Return does.
    @Test("A vertical field takes a line break from Option- and Ctrl-Return")
    func verticalFieldBreaksTheLine() {
        let heard = Heard()
        let app = TestApp(width: 40, height: 8) {
            VStack {
                TextField("Notes", text: heard.textBinding, axis: .vertical)
                    .onSubmit { heard.log.append("submit") }
                Button("OK") { heard.log.append("default") }.keyboardShortcut(.defaultAction)
            }
        }
        app.type("a")
        app.press(KeyEvent(key: .enter, alt: true))
        app.type("b")
        app.press(KeyEvent(key: .enter, ctrl: true))
        app.type("c")
        #expect(heard.text == "a\nb\u{2028}c")
        #expect(heard.log.isEmpty, "neither submitted nor pressed the default button")
        app.press(KeyEvent(key: .enter, shift: true))
        #expect(heard.log == ["submit"])
    }

    @Test("A handler that asks for Ctrl-Return still gets it")
    func claimedChordStillArrives() {
        let heard = Heard()
        let app = TestApp(width: 40, height: 8) {
            VStack {
                Button("Send") { heard.log.append("send") }.keyboardShortcut(.return, modifiers: .control)
                Button("OK") { heard.log.append("default") }.keyboardShortcut(.defaultAction)
            }
        }
        app.press(KeyEvent(key: .enter, ctrl: true))
        #expect(heard.log == ["send"])

        let pressed = Heard()
        let other = TestApp(width: 40, height: 8) {
            Button("Target") { pressed.log.append("pressed") }
                .onKeyPress(.return, phases: .down) { press in
                    pressed.log.append(press.modifiers.contains(.control) ? "⌃↩" : "↩")
                    return .handled
                }
        }
        other.press(KeyEvent(key: .enter, ctrl: true))
        #expect(pressed.log == ["⌃↩"])
    }

    // MARK: - Space, Tab, arrows, Escape, Backspace

    @Test("Ctrl-Space doesn't toggle a switch")
    func controlSpaceTogglesNothing() {
        let heard = Heard()
        let app = TestApp(width: 40, height: 8) {
            Toggle("Wi-Fi", isOn: Binding(get: { heard.isOn }, set: { heard.isOn = $0 }))
        }
        app.press(KeyEvent(key: .space, ctrl: true))
        #expect(!heard.isOn)
        app.press(.space)
        #expect(heard.isOn)
    }

    @Test("Option-Down moves no focus")
    func chordsMoveNoFocus() {
        let heard = Heard()
        let app = TestApp(width: 40, height: 8) {
            VStack {
                Button("First") { heard.log.append("first") }
                Button("Second") { heard.log.append("second") }
            }
        }
        app.press(KeyEvent(key: .down, alt: true))
        app.press(.enter)
        #expect(heard.log == ["first"])
        app.press(.down)
        app.press(.enter)
        #expect(heard.log == ["first", "second"], "plain Down, the control")
    }

    /// The one chord the focus system claims: on macOS ⌃⇥ moves the focus as
    /// Tab does, and out of a text view, which keeps Tab.
    @Test("Ctrl-Tab and Ctrl-Shift-Tab move the focus, out of a text editor too")
    func controlTabMovesFocus() {
        let heard = Heard()
        let app = TestApp(width: 40, height: 10) {
            VStack {
                TextEditor(text: heard.textBinding).frame(height: 3)
                Button("Next") { heard.log.append("next") }
            }
        }
        app.press(KeyEvent(key: .tab, ctrl: true))
        app.press(.enter)
        #expect(heard.log == ["next"], "the focus left the editor for the button")
        app.press(KeyEvent(key: .tab, ctrl: true, shift: true))
        app.type("a")
        #expect(heard.text == "a", "and came back to it")
        #expect(heard.log == ["next"])
    }

    @Test("Option-Escape doesn't dismiss a sheet")
    func optionEscapeDismissesNothing() {
        let heard = Heard()
        let app = TestApp(width: 40, height: 10) {
            Text("page")
                .sheet(isPresented: Binding(get: { heard.presented }, set: { heard.presented = $0 })) {
                    Text("the sheet")
                }
        }
        app.press(KeyEvent(key: .escape, alt: true))
        #expect(heard.presented)
        #expect(app.screen.contains("the sheet"))
        app.press(.escape)
        #expect(!heard.presented)
    }

    @Test("Ctrl-Space and Ctrl-Backspace edit nothing in a field")
    func fieldTakesNoUnboundChord() {
        let heard = Heard()
        let app = dialog(heard)
        app.type("ab")
        app.press(KeyEvent(key: .space, ctrl: true))
        app.press(KeyEvent(key: .backspace, ctrl: true))
        #expect(heard.text == "ab")
        app.press(KeyEvent(key: .backspace, alt: true))
        #expect(heard.text.isEmpty, "Option-Backspace, a chord the field binds, deletes the word")
    }

    @Test("Ctrl-Space types nothing in an editor; Ctrl-Return still breaks the line")
    func editorTakesOnlyItsChords() {
        let heard = Heard()
        let app = TestApp(width: 40, height: 8) {
            TextEditor(text: heard.textBinding)
        }
        app.type("a")
        app.press(KeyEvent(key: .space, ctrl: true))
        app.press(KeyEvent(key: .down, ctrl: true))
        app.press(KeyEvent(key: .enter, ctrl: true))
        app.type("b")
        #expect(heard.text == "a\nb")
    }

    // MARK: - Typing with Shift and Option

    @Test("Shift-Space types the text the terminal reports, and a space where it reports none")
    func shiftSpaceTypesItsText() {
        let heard = Heard()
        let app = dialog(heard)
        // Shift-Space on a Persian layout: a zero-width non-joiner.
        send("\u{1B}[32;2;8204u", to: app)
        // No text: the key it is, a space.
        send("\u{1B}[32;2u", to: app)
        #expect(heard.text == "\u{200C} ")
    }

    @Test("Option-Space types the no-break space the terminal reports")
    func optionSpaceTypesItsText() {
        let heard = Heard()
        let app = dialog(heard)
        send("\u{1B}[32;3;160u", to: app)
        #expect(heard.text == "\u{00A0}")
    }

    // MARK: - What is no chord

    @Test("Caps Lock is no modifier: Return with it still presses the default button")
    func capsLockReturnIsReturn() {
        let heard = Heard()
        let app = TestApp(width: 40, height: 8) {
            VStack {
                Text("Save the file?")
                Button("OK") { heard.log.append("default") }.keyboardShortcut(.defaultAction)
            }
        }
        let events = keys("\u{1B}[13;65u")
        #expect(events == [KeyEvent(key: .enter, capsLock: true)])
        send("\u{1B}[13;65u", to: app)
        #expect(heard.log == ["default"])
    }

    @Test("A legacy Ctrl-M is Return, as a byte and as the kitty protocol's chord")
    func legacyControlMIsReturn() {
        let heard = Heard()
        let app = TestApp(width: 40, height: 8) {
            VStack {
                Text("Save the file?")
                Button("OK") { heard.log.append("default") }.keyboardShortcut(.defaultAction)
            }
        }
        send("\r", to: app, enhanced: false)
        #expect(heard.log == ["default"])
        send("\u{1B}[109;5u", to: app)
        #expect(heard.log == ["default", "default"])
    }

    @Test("Which keys hold a command modifier")
    func whichKeysAreChords() {
        #expect(KeyEvent(key: .enter, ctrl: true).holdsCommandModifier)
        #expect(KeyEvent(key: .enter, command: true).holdsCommandModifier)
        #expect(KeyEvent(key: .enter, alt: true).holdsCommandModifier)
        #expect(KeyEvent(key: .character("k"), ctrl: true).holdsCommandModifier)
        #expect(!KeyEvent(key: .enter, shift: true).holdsCommandModifier)
        #expect(!KeyEvent(key: .space, alt: true).holdsCommandModifier, "Option on a typing key types")
        #expect(!KeyEvent(key: .character("f"), alt: true).holdsCommandModifier)
        #expect(!KeyEvent(key: .enter, capsLock: true).holdsCommandModifier)
        #expect(!KeyEvent(key: .enter, numericPad: true).holdsCommandModifier)
    }
}
