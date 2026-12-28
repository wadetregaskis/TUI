//  🖥️ TUI — A Terminal UI framework for Swift
//  WindowEditModeTests.swift
//
//  Every window supplies a live `\.editMode` binding, as iOS's containers do:
//  an `EditButton` works, and `@Environment(\.editMode)` reads the mode, with
//  no binding written by the app. Each window's mode is its own, and a
//  binding the app does write goes over it.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
import TUILists
import TUITesting
@testable import TUITestSupport

/// An Edit button, and beside it what a view of the app's reads of the mode.
private struct EditPage: View {
    @Environment(\.editMode) private var editMode
    let name: String

    var body: some View {
        VStack {
            EditButton()
            Text(verbatim: "\(name) \(editMode.map { $0.wrappedValue.isEditing ? "editing" : "idle" } ?? "none")")
        }
    }
}

private struct MainPage: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack {
            EditPage(name: "main")
            Button("open") { openWindow(id: "second") }
        }
    }
}

private struct TwoWindowsApp: App {
    init() {}
    var body: some Scene {
        WindowGroup { MainPage() }
        Window("Second", id: "second") { EditPage(name: "second") }
    }
}

/// A page that keeps the mode in state of its own, starting in the edit.
private struct OwnModePage: View {
    @State private var mode = EditMode.active

    var body: some View {
        VStack {
            EditPage(name: "own")
            Text(verbatim: "state \(mode.isEditing ? "editing" : "idle")")
        }
        .environment(\.editMode, $mode)
    }
}

@MainActor
@Suite("A window's own edit mode", .rendersEnglishUI)
struct WindowEditModeTests {
    @Test("An EditButton with no binding of the app's takes the focus, and Return flips the mode its neighbours read")
    func buttonWorksUnaided() throws {
        let app = TestApp(width: 30, height: 6) { EditPage(name: "page") }
        #expect(app.screen.contains("Edit") && app.screen.contains("page idle"), "\(app.screen)")
        #expect(app.focusedID != nil, "the button is enabled, so it has the focus")
        app.press(.enter)
        #expect(app.screen.contains("Done") && app.screen.contains("page editing"), "\(app.screen)")
        app.press(.enter)
        #expect(app.screen.contains("Edit") && app.screen.contains("page idle"), "\(app.screen)")
    }

    @Test("Each window's mode is its own, and is kept while another is in front")
    func eachWindowItsOwn() throws {
        let app = TestApp(TwoWindowsApp(), width: 30, height: 8)
        try app.click("Edit")
        #expect(app.screen.contains("main editing"), "\(app.screen)")
        try app.click("open")
        #expect(app.screen.contains("second idle") && app.screen.contains("Edit"), "\(app.screen)")
        try app.click("Edit")
        try app.click("Done")
        try app.click("Edit")
        #expect(app.screen.contains("second editing"), "\(app.screen)")
        app.press(.escape)
        #expect(app.screen.contains("main editing") && app.screen.contains("Done"), "\(app.screen)")
    }

    @Test("A binding the app writes goes over the window's")
    func appsBindingWins() throws {
        let app = TestApp(width: 30, height: 6) { OwnModePage() }
        #expect(app.screen.contains("Done") && app.screen.contains("own editing"), "\(app.screen)")
        app.press(.enter)
        #expect(app.screen.contains("own idle") && app.screen.contains("state idle"), "\(app.screen)")
    }
}
