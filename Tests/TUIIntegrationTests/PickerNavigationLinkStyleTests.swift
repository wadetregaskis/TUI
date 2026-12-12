//  🖥️ TUI — A Terminal UI framework for Swift
//  PickerNavigationLinkStyleTests.swift
//
//  `.pickerStyle(.navigationLink)`: in a NavigationStack, a row showing the
//  label and the current value that pushes the options; choosing one sets
//  the value and pops. Outside a stack, a link with nowhere to go: disabled.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

import TUINavigation
import TUIPickers
import TUITesting

@Observable
private final class Flavours: @unchecked Sendable {
    var flavour = "Vanilla"
}

/// A flavour picker in the navigation link style, in a stack or not.
private struct Menu: View {
    let flavours: Flavours
    var inStack = true
    var disabled = false

    var body: some View {
        if inStack {
            NavigationStack { form }
        } else {
            form
        }
    }

    private var form: some View {
        @Bindable var flavours = flavours
        return VStack(alignment: .leading) {
            Picker("Flavour", selection: $flavours.flavour) {
                Text("Vanilla").tag("Vanilla")
                Text("Chocolate").tag("Chocolate")
                Text("Strawberry").tag("Strawberry")
            }
            .pickerStyle(.navigationLink)
            .disabled(disabled)
        }
        .navigationTitle("Ices")
    }
}

@MainActor
@Suite("A navigation link picker pushes its options and pops when one is chosen")
struct PickerNavigationLinkStyleTests {
    private func app(_ menu: Menu) -> TestApp {
        TestApp(width: 50, height: 12) { menu }
    }

    /// The row: the root's one Tab stop.
    private func focusRow(_ app: TestApp) {
        app.press(.tab)
    }

    @Test("The row shows the label, the current value and the link's chevron, and not the options")
    func rowShowsLabelAndValue() throws {
        let app = app(Menu(flavours: Flavours()))
        let row = try #require(app.screen.line(containing: "Flavour"), "\(app.screen.text)")
        #expect(row.contains("Vanilla") && row.contains("›"), "\(row)")
        #expect(!app.screen.contains("Chocolate"), "\(app.screen.text)")
    }

    @Test("Return pushes a list of the options with the current one checked")
    func returnPushesTheOptions() throws {
        let app = app(Menu(flavours: Flavours()))
        focusRow(app)
        app.press(.enter)
        let text = app.screen.text
        #expect(text.contains("Chocolate") && text.contains("Strawberry"), "\(text)")
        let checked = try #require(app.screen.line(containing: "Vanilla"), "\(text)")
        #expect(checked.contains("✓"), "\(checked)")
        #expect(app.screen.line(containing: "Chocolate")?.contains("✓") == false, "\(text)")
    }

    @Test("Choosing an option sets the value and pops, the focus back on the row")
    func choosingPops() throws {
        let flavours = Flavours()
        let app = app(Menu(flavours: flavours))
        focusRow(app)
        let row = app.focusedID
        app.press(.enter)
        // The focus starts on the current option; the next is a key away.
        app.press(.down)
        app.press(.enter)
        #expect(flavours.flavour == "Chocolate")
        let line = try #require(app.screen.line(containing: "Flavour"), "\(app.screen.text)")
        #expect(line.contains("Chocolate"), "\(line)")
        #expect(!app.screen.contains("Strawberry"), "the options were not popped:\n\(app.screen.text)")
        #expect(app.focusedID == row, "focused \(String(describing: app.focusedID)), not the row \(String(describing: row))")
    }

    @Test("Escape pops the options with the value as it was")
    func escapeLeavesTheValue() {
        let flavours = Flavours()
        let app = app(Menu(flavours: flavours))
        focusRow(app)
        app.press(.enter)
        app.press(.down)
        app.press(.escape)
        #expect(flavours.flavour == "Vanilla")
        #expect(!app.screen.contains("Strawberry"), "\(app.screen.text)")
    }

    @Test("A disabled picker's row pushes nothing")
    func disabledRowPushesNothing() {
        let app = app(Menu(flavours: Flavours(), disabled: true))
        focusRow(app)
        app.press(.enter)
        #expect(!app.screen.contains("Chocolate"), "\(app.screen.text)")
    }

    @Test("Outside a navigation stack the row is drawn, and disabled, as a link with nowhere to go")
    func outsideAStack() throws {
        let app = app(Menu(flavours: Flavours(), inStack: false))
        let row = try #require(app.screen.line(containing: "Flavour"), "\(app.screen.text)")
        #expect(row.contains("Vanilla"), "\(row)")
        focusRow(app)
        app.press(.enter)
        #expect(!app.screen.contains("Chocolate"), "\(app.screen.text)")
    }

    @Test("A foreground style on the picker reaches its label")
    func foregroundStyleReachesTheRow() {
        let app = TestApp(width: 50, height: 12) {
            NavigationStack {
                Picker("Flavour", selection: .constant("Vanilla")) {
                    Text("Vanilla").tag("Vanilla")
                }
                .pickerStyle(.navigationLink)
                .foregroundStyle(Color.rgb(200, 10, 10))
            }
        }
        #expect(app.screen.style(of: "Flavour")?.foreground == .rgb(red: 200, green: 10, blue: 10))
    }
}
