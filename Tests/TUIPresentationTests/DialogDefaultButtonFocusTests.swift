//  🖥️ TUI — A Terminal UI framework for Swift
//  DialogDefaultButtonFocusTests.swift
//
//  A dialog opens with the focus on its default button, as a Mac's does: the
//  one marked `.keyboardShortcut(.defaultAction)`, or, where none is, the one
//  macOS makes the default (`Tools/SwiftUIProbes/Menu items and alert
//  buttons/alert.out`, `dialog.out`). So Return chooses it until the focus
//  moves. Where there is no default button that can be chosen, the dialog
//  opens on the button Escape answers with. The owner's ruling of 2026-12-20
//  on B-MENUS-1.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIAppTestSupport
@testable import TUIFoundation
@testable import TUIPresentation
import TUITesting

@MainActor
private final class Choices {
    var made: [String] = []

    /// A button that notes its title when chosen.
    func button(_ title: String, role: ButtonRole? = nil) -> Button {
        Button(title, role: role) { self.made.append(title) }
    }
}

/// A page with a button of its own, asking with an alert, or a confirmation
/// dialog, presented from the start.
@MainActor
private struct Asking<Actions: View>: View {
    var confirmation = false
    @ViewBuilder let actions: () -> Actions
    @State private var shown = true

    var body: some View {
        if confirmation {
            Button("Page") {}.confirmationDialog("Sure?", isPresented: $shown) { actions() }
        } else {
            Button("Page") {}.alert("Sure?", isPresented: $shown) { actions() }
        }
    }
}

@MainActor
@Suite("A dialog opens with the focus on its default button")
struct DialogDefaultButtonFocusTests {
    /// What Return chooses in the dialog `actions` make, as it opens, and after
    /// `keys` first.
    private func returnChooses(
        confirmation: Bool = false, after keys: [Key] = [],
        @ViewBuilder _ actions: @escaping (Choices) -> some View
    ) -> [String] {
        let choices = Choices()
        let app = TestApp(width: 70, height: 20) {
            Asking(confirmation: confirmation) { actions(choices) }
        }
        for key in keys { app.press(key) }
        app.press(.enter)
        #expect(!app.screen.contains("Sure?"), "choosing closed the dialog")
        return choices.made
    }

    @Test("An alert opens on the button marked as its default, so Return chooses it")
    func markedDefault() {
        let made = returnChooses { choices in
            choices.button("Other")
            choices.button("Save").keyboardShortcut(.defaultAction)
            choices.button("Cancel", role: .cancel)
        }
        #expect(made == ["Save"])
    }

    @Test("With none marked, an alert opens on its first button that is not Cancel, rather than on Cancel")
    func implicitDefault() {
        let made = returnChooses { choices in
            choices.button("Cancel", role: .cancel)
            choices.button("Save")
            choices.button("Other")
        }
        #expect(made == ["Save"])
    }

    @Test("An alert with only a Cancel opens on it")
    func onlyCancel() {
        let made = returnChooses { choices in
            choices.button("Cancel", role: .cancel)
        }
        #expect(made == ["Cancel"])
    }

    @Test("A disabled default does not take the focus: the dialog opens on Cancel")
    func disabledDefault() {
        let made = returnChooses(confirmation: true) { choices in
            choices.button("Plain")
            choices.button("Save").keyboardShortcut(.defaultAction).disabled(true)
            choices.button("Cancel", role: .cancel)
        }
        #expect(made == ["Cancel"])
    }

    @Test("A destructive first button is no default: the dialog opens on Cancel")
    func destructiveFirst() {
        let made = returnChooses(confirmation: true) { choices in
            choices.button("Delete", role: .destructive)
            choices.button("Keep")
            choices.button("Cancel", role: .cancel)
        }
        #expect(made == ["Cancel"])
    }

    @Test("A confirmation dialog opens on its marked default, not its first button")
    func confirmationDialogDefault() {
        let made = returnChooses(confirmation: true) { choices in
            choices.button("Discard")
            choices.button("Save").keyboardShortcut(.defaultAction)
        }
        #expect(made == ["Save"])
    }

    @Test("After a Tab, Return chooses the button the focus moved to")
    func tabThenReturn() {
        // Drawn Cancel, Save, Other: the focus opens on Save, and Tab moves it on.
        let made = returnChooses(after: [.tab]) { choices in
            choices.button("Save").keyboardShortcut(.defaultAction)
            choices.button("Other")
            choices.button("Cancel", role: .cancel)
        }
        #expect(made == ["Other"])
    }

    @Test("Escape still answers with Cancel, wherever the focus opened")
    func escapeCancels() {
        let choices = Choices()
        let app = TestApp(width: 70, height: 20) {
            Asking {
                choices.button("Save").keyboardShortcut(.defaultAction)
                choices.button("Cancel", role: .cancel)
            }
        }
        app.press(.escape)
        #expect(choices.made == ["Cancel"])
        #expect(!app.screen.contains("Sure?"), "Escape closed the alert")
    }

    // MARK: The first frame

    /// Whether a dialog is up, for a test that draws its frames one by one.
    @MainActor
    private final class Shown {
        var value = false
        var binding: Binding<Bool> { Binding(get: { self.value }, set: { self.value = $0 }) }
    }

    @Test(
        "The frame a dialog opens in draws its button focused, not the frame after",
        arguments: [false, true])
    func focusedInItsFirstFrame(destructive: Bool) throws {
        let harness = InputChainHarness(width: 60, height: 16)
        let shown = Shown()
        let page = {
            Button("Page") {}.alert("Sure?", isPresented: shown.binding) {
                if destructive {
                    // No default: it opens on Cancel, its first button.
                    Button("Delete", role: .destructive) {}
                    Button("Cancel", role: .cancel) {}
                } else {
                    // Its default, Save, drawn after Cancel.
                    Button("Cancel", role: .cancel) {}
                    Button("Save") {}
                }
            }
        }
        harness.frame(page())
        shown.value = true
        let alert = { (frame: FrameBuffer) in frame.overlays.first { $0.level == .alert }?.content.lines }
        let opened = try #require(alert(harness.frame(page())), "the alert is up")
        let next = try #require(alert(harness.frame(page())), "the alert is still up")
        // Drawn with no button focused, the frame it opened in was redrawn
        // by the next with the focus on one: a frame with no focus at all.
        #expect(opened == next, "the first frame differs from the second: \(opened) / \(next)")
    }

    // MARK: macOS's choice, measured

    /// The probe's button sets (`alert.out`), and the default macOS chose in each.
    private static let probed: [(set: String, actions: [AlertAction], expected: Int?)] = [
        (
            "a",
            [
                AlertAction(Button("Dis") {}.disabled(true)),
                AlertAction(Button("Key") {}, shortcut: KeyboardShortcut("k")),
                AlertAction(Button("Def") {}, shortcut: .defaultAction),
            ], 2
        ),
        (
            "b",
            [AlertAction(Button("Help") {}), AlertAction(Button("Tint") {}), AlertAction(Button("Can", role: .cancel) {})],
            0
        ),
        (
            "c",
            [
                AlertAction(Button("Plain") {}), AlertAction(Button("Def") {}, shortcut: .defaultAction),
                AlertAction(Button("Can", role: .cancel) {}),
            ], 1
        ),
        (
            "d",
            [
                AlertAction(Button("Del", role: .destructive) {}),
                AlertAction(Button("Can2") {}, shortcut: .cancelAction), AlertAction(Button("Fg") {}),
            ], nil
        ),
        ("e", ["One", "Two", "Three", "Four"].map { AlertAction(Button($0) {}) }, 0),
        (
            "f",
            [AlertAction(Button("Plain") {}), AlertAction(Button("DisDef") {}.disabled(true), shortcut: .defaultAction)],
            1
        ),
    ]

    @Test("The default button is the one macOS chose for each of the probe's sets")
    func probedDefaults() {
        for probe in Self.probed {
            #expect(probe.actions.defaultActionIndex == probe.expected, "set \(probe.set)")
        }
    }
}
