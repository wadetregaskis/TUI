//  🖥️ TUI — A Terminal UI framework for Swift
//  ClickedButtonFocusReturnTests.swift
//
//  A screen a click on a `Button` pushed, or a surface it presented, gives the
//  focus back to where it was before the click when it goes, not to the
//  clicked button (owner ruling NR-CLICKFOCUS (a), 2026-11-30). The click
//  focused the button on its way to the action, and the push remembered the
//  button as the focus to come back to: after the pop the focus sat on a
//  control the user had never moved it to. A push or presentation the
//  keyboard activates still comes back to the control that activated it.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

import TUINavigation
import TUIPresentation
import TUITesting

@Observable
private final class Model: @unchecked Sendable {
    var path: [Int] = []
    var presented = false
}

/// How the page's last button opens a screen.
enum ClickFocusOpening: CaseIterable, Sendable {
    /// A `NavigationLink`.
    case link
    /// A `Button` whose action appends to the stack's path.
    case pathButton
    /// A `Button` presenting a sheet, a full-screen cover, a popover or an alert.
    case sheet, fullScreenCover, popover, alert
}

/// Two buttons, then the one that opens a screen, in a stack.
private struct Page: View {
    let model: Model
    let opening: ClickFocusOpening

    var body: some View {
        NavigationStack(path: Binding(get: { model.path }, set: { model.path = $0 })) {
            VStack {
                Button("First") {}
                Button("Second") {}
                opener
            }
            .navigationDestination(for: Int.self) { _ in
                VStack {
                    Text("pushed screen")
                    Button("Inside") {}
                }
            }
        }
    }

    private var isPresented: Binding<Bool> {
        Binding(get: { model.presented }, set: { model.presented = $0 })
    }

    private var presentedContent: some View {
        VStack {
            Text("presented screen")
            Button("Close") { model.presented = false }
        }
    }

    @ViewBuilder private var opener: some View {
        switch opening {
        case .link:
            NavigationLink("Open", value: 1)
        case .pathButton:
            Button("Open") { model.path.append(1) }
        case .sheet:
            Button("Open") { model.presented = true }.sheet(isPresented: isPresented) { presentedContent }
        case .fullScreenCover:
            Button("Open") { model.presented = true }.fullScreenCover(isPresented: isPresented) { presentedContent }
        case .popover:
            Button("Open") { model.presented = true }.popover(isPresented: isPresented) { presentedContent }
        case .alert:
            Button("Open") { model.presented = true }.alert("Alerted", isPresented: isPresented) {
                Button("OK") {}
                Button("Cancel", role: .cancel) {}
            }
        }
    }
}

@MainActor
@Suite("The focus after a screen a clicked button opened")
struct ClickedButtonFocusReturnTests {
    /// The app, with the focus moved to "Second" by Tab: a place the user put it.
    private func app(_ opening: ClickFocusOpening, model: Model) -> (TestApp, focused: String?) {
        let app = TestApp(width: 60, height: 16) { Page(model: model, opening: opening) }
        app.press(.tab)
        return (app, app.focusedID)
    }

    /// Whether what `opening` opened is up.
    private func isOpen(_ model: Model, _ opening: ClickFocusOpening) -> Bool {
        switch opening {
        case .link, .pathButton: !model.path.isEmpty
        case .sheet, .fullScreenCover, .popover, .alert: model.presented
        }
    }

    @Test("A click: the focus comes back to where it was before the click", arguments: ClickFocusOpening.allCases)
    func clicked(opening: ClickFocusOpening) throws {
        let model = Model()
        let (app, before) = app(opening, model: model)
        #expect(before != nil)
        try app.click("Open")
        #expect(isOpen(model, opening), "the click opened nothing:\n\(app.screen)")
        app.press(.escape)
        #expect(!isOpen(model, opening), "Escape closed nothing:\n\(app.screen)")
        #expect(app.focusedID == before, "the focus came back to \(String(describing: app.focusedID)):\n\(app.screen)")
    }

    @Test("Return: the focus comes back to the control that opened it", arguments: ClickFocusOpening.allCases)
    func keyboard(opening: ClickFocusOpening) {
        let model = Model()
        let (app, before) = app(opening, model: model)
        app.press(.tab)
        let opener = app.focusedID
        #expect(opener != before)
        app.press(.enter)
        #expect(isOpen(model, opening), "Return opened nothing:\n\(app.screen)")
        app.press(.escape)
        #expect(app.focusedID == opener, "the focus came back to \(String(describing: app.focusedID)):\n\(app.screen)")
    }

    @Test("A click, then Return on the button: the key made it the keyboard's, and the focus comes back to it")
    func clickThenKey() throws {
        let model = Model()
        var presses = 0
        let app = TestApp(width: 60, height: 16) {
            VStack {
                Button("First") {}
                Button("Second") {}
                // Opens on its second press.
                Button("Open") {
                    presses += 1
                    if presses == 2 { model.presented = true }
                }
                .sheet(isPresented: Binding(get: { model.presented }, set: { model.presented = $0 })) {
                    Button("Close") { model.presented = false }
                }
            }
        }
        app.press(.tab)
        try app.click("Open")
        let opener = app.focusedID
        #expect(!model.presented)
        app.press(.enter)
        #expect(model.presented, "\(app.screen)")
        app.press(.escape)
        #expect(app.focusedID == opener, "the focus came back to \(String(describing: app.focusedID)):\n\(app.screen)")
    }
}
