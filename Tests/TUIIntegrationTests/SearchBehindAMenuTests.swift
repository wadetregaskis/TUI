//  🖥️ TUI — A Terminal UI framework for Swift
//  SearchBehindAMenuTests.swift
//
//  An empty search field a menu is opened over is still being searched in: its
//  scopes stay on the screen, as the field gets the keyboard back when the
//  menu closes. Losing the focus to the menu used to end the search, so the
//  scopes went while a menu was open, and came back after it.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
import TUICommands
@testable import TUIFoundation
import TUISearch
import TUITesting

private struct FocusContentKey: FocusedValueKey {
    typealias Value = @MainActor () -> Void
}

extension FocusedValues {
    fileprivate var focusContent: (@MainActor () -> Void)? {
        get { self[FocusContentKey.self] }
        set { self[FocusContentKey.self] = newValue }
    }
}

private struct SearchPage: View {
    @State private var query = ""
    @State private var scope = 0
    @FocusState private var result: Bool
    var body: some View {
        VStack {
            Button("Result") {}.focused($result)
        }
        .searchable(text: $query)
        .searchScopes($scope) {
            Text("Everywhere").tag(0)
            Text("Here").tag(1)
        }
        .focusedSceneValue(\.focusContent) { result = true }
    }
}

private struct SearchMenuItems: View {
    @FocusedValue(\.focusContent) private var focusContent
    var body: some View {
        Button("Nothing Much") {}
        Button("Go to Result") { focusContent?() }
    }
}

private struct SearchApp: App {
    init() {}
    var body: some Scene {
        WindowGroup { SearchPage() }
            .commandsRemoved()
            .commands { CommandMenu("Extras") { SearchMenuItems() } }
    }
}

@MainActor
@Suite("A search behind an open menu", .serialized)
struct SearchBehindAMenuTests {
    private func searching() -> TestApp {
        let app = TestApp(SearchApp(), width: 60, height: 16)
        app.advance(by: .milliseconds(50))
        app.send(KeyEvent(key: .character("f"), ctrl: true))
        app.advance(by: .milliseconds(50))
        return app
    }

    private func press(_ app: TestApp, _ keys: Key...) {
        for key in keys {
            app.press(key)
            app.advance(by: .milliseconds(20))
        }
    }

    private func showsScopes(_ app: TestApp) -> Bool { app.screen.lines.contains { $0.contains("Everywhere") } }

    @Test("The scopes stay while a menu is open, and after it closes")
    func scopesStay() {
        let app = searching()
        #expect(showsScopes(app), "precondition: \(app.screen)")
        press(app, .f10)
        #expect(showsScopes(app), "walking the titles: \(app.screen)")
        press(app, .down)
        #expect(app.screen.lines.contains { $0.contains("Nothing Much") }, "precondition: \(app.screen)")
        #expect(showsScopes(app), "with the menu open: \(app.screen)")
        press(app, .enter)
        #expect(showsScopes(app), "once it closed: \(app.screen)")
        app.type("q")
        #expect(app.screen.lines.contains { $0.contains("q") && $0.contains("✗") }, "the field has the keys: \(app.screen)")
    }

    @Test("A menu item that moves the focus out of the empty field ends the search")
    func movingTheFocusEndsIt() {
        let app = searching()
        press(app, .f10, .down, .down)
        press(app, .enter)
        app.advance(by: .milliseconds(100))
        #expect(!showsScopes(app), "\(app.screen)")
    }

    @Test("Tab out of the empty field still ends it, after a menu was open")
    func leavingStillEndsIt() {
        let app = searching()
        press(app, .f10, .down, .escape)
        #expect(showsScopes(app), "\(app.screen)")
        press(app, .tab, .tab)
        #expect(!showsScopes(app), "\(app.screen)")
    }
}
