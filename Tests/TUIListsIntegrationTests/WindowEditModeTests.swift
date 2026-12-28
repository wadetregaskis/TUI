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
@testable import TUIView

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

/// A page with no edit mode, by the app's own choice, and one with the
/// window's beside it.
private struct NoModePage: View {
    var body: some View {
        VStack {
            EditPage(name: "none").environment(\.editMode, nil)
            EditPage(name: "window")
        }
    }
}

/// A page whose binding is taken away from the view under it.
private struct OwnModeTakenAwayPage: View {
    @State private var mode = EditMode.active

    var body: some View {
        EditPage(name: "inner")
            .environment(\.editMode, nil)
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

    @Test("A nil the app writes is nil, as in SwiftUI: neither the window's mode nor an outer binding shows through")
    func appsNilWins() throws {
        let app = TestApp(width: 30, height: 6) { NoModePage() }
        #expect(app.screen.contains("none none") && app.screen.contains("window idle"), "\(app.screen)")
        // The first button is disabled, so the focus is on the second, which
        // sets the window's mode and leaves the first page without one.
        app.press(.enter)
        #expect(app.screen.contains("none none") && app.screen.contains("window editing"), "\(app.screen)")

        let taken = TestApp(width: 30, height: 6) { OwnModeTakenAwayPage() }
        #expect(taken.screen.contains("inner none"), "\(taken.screen)")
    }

    /// What a render keeps is served again under an environment whose stamp
    /// equals the one it was drawn under. An app's `nil` must stamp, and stamp
    /// alike in two frames' environments; a binding never could.
    @Test("A nil the app writes can be compared from frame to frame, and is told from nothing written")
    func appsNilIsComparable() throws {
        let stamps = EnvironmentStamps()
        func environment(_ build: (inout EnvironmentValues) -> Void) -> EnvironmentValues {
            var environment = EnvironmentValues()
            build(&environment)
            return environment
        }
        let first = try #require(stamps.build(environment { $0.editMode = nil }))
        let second = try #require(stamps.build(environment { $0.editMode = nil }))
        let unwritten = try #require(stamps.build(environment { _ in }))
        #expect(first.isEquivalent(to: second))
        #expect(!first.isEquivalent(to: unwritten))
        #expect(unwritten.entries.isEmpty, "a mode nobody wrote is in no environment")
    }
}
