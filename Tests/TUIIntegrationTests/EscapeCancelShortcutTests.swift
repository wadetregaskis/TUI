//  🖥️ TUI — A Terminal UI framework for Swift
//  EscapeCancelShortcutTests.swift
//
//  An app's cancel button, or any shortcut of its own on Escape, takes the
//  key where Escape would otherwise go back in a `NavigationStack` or close a
//  window, and the status bar stops offering those (the owner's ruling
//  Q1215-TABKEY, 2026-12-15: "app shortcuts win over built-in ones, in
//  general").
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
import TUINavigation
import TUITesting

/// How many times a cancel button ran.
private final class Cancels: @unchecked Sendable {
    var value = 0
}

@Observable
private final class Path: @unchecked Sendable {
    var screens: [String] = []
}

/// A stack whose pushed screen has a cancel button when `cancels` is set.
private struct Stack: View {
    let path: Path
    let cancels: Cancels?
    var body: some View {
        NavigationStack(path: Binding(get: { path.screens }, set: { path.screens = $0 })) {
            Button("open") { path.screens.append("detail") }
                .navigationDestination(for: String.self) { screen in
                    VStack {
                        Text("screen \(screen)")
                        if let cancels {
                            Button("Cancel") { cancels.value += 1 }.keyboardShortcut(.cancelAction)
                        }
                    }
                }
        }
        .toolbar { ToolbarItem(placement: .bottomBar) { StatusBar() } }
    }
}

/// The main window: a button that opens the second window.
private struct MainPage: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("second") { openWindow(id: "second") }
    }
}

/// A second window with a cancel button.
private struct SecondApp: App {
    let cancels: Cancels
    init() { self.init(cancels: Cancels()) }
    init(cancels: Cancels) { self.cancels = cancels }
    var body: some Scene {
        WindowGroup { MainPage() }
        Window("Second", id: "second") {
            VStack {
                Text("second window")
                Button("Cancel") { cancels.value += 1 }.keyboardShortcut(.cancelAction)
            }
            .toolbar { ToolbarItem(placement: .bottomBar) { StatusBar() } }
        }
    }
}

@MainActor
@Suite("An app's cancel shortcut and Escape's going back or closing a window")
struct EscapeCancelShortcutTests {
    private func pushed(_ cancels: Cancels?) -> (TestApp, Path) {
        let path = Path()
        let app = TestApp(width: 50, height: 10) { Stack(path: path, cancels: cancels) }
        app.press(.enter)
        #expect(path.screens == ["detail"])
        return (app, path)
    }

    /// Whether the status bar offers going back.
    private func offersGoBack(_ app: TestApp) -> Bool {
        app.screen.lines.joined(separator: "\n").contains(
            LocalizationService.shared.string(for: LocalizationKey.StatusBar.goBack))
    }

    @Test("A screen's cancel button takes Escape, the stack doesn't go back, and the bar offers no going back")
    func cancelBeatsGoBack() {
        let cancels = Cancels()
        let (app, path) = pushed(cancels)
        #expect(!offersGoBack(app))
        #expect(app.press(.escape))
        #expect(cancels.value == 1)
        #expect(path.screens == ["detail"])
    }

    @Test("Without one, Escape goes back")
    func escapeGoesBack() {
        let (app, path) = pushed(nil)
        #expect(offersGoBack(app))
        #expect(app.press(.escape))
        #expect(path.screens.isEmpty)
    }

    @Test("A window's cancel button takes Escape, the window stays open, and the bar offers no close")
    func cancelBeatsCloseWindow() {
        let cancels = Cancels()
        let app = TestApp(SecondApp(cancels: cancels), width: 50, height: 10)
        app.press(.enter)
        #expect(app.scenes.windows.count == 2)
        #expect(!app.screen.lines.joined(separator: "\n").contains("close window"))
        #expect(app.press(.escape))
        #expect(cancels.value == 1)
        #expect(app.scenes.windows.count == 2)
    }
}
