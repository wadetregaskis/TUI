//  🖥️ TUI — A Terminal UI framework for Swift
//  QuitWarningNestingTests.swift
//
//  A `.quitWarning` round another: each view's warning is gathered, so an
//  inactive one at the root of a scene does not silence one on a screen
//  inside it, and both are listed when both are active.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
@testable import TUITestSupport

@MainActor
@Suite("Quit warnings, one round another", .serialized)
struct QuitWarningNestingTests {
    private struct Page: App {
        nonisolated(unsafe) static var inner = false
        nonisolated(unsafe) static var outer = false

        var body: some Scene {
            WindowGroup {
                unsafe Content(inner: Self.inner, outer: Self.outer)
            }
        }
    }

    private struct Content: View {
        let inner: Bool
        let outer: Bool

        var body: some View {
            VStack {
                Button("Edit") {}
                    .quitWarning("Unsaved draft", isActive: inner)
                Text("Beside it")
                    .quitWarning("Second window open", isActive: inner)
            }
            .padding()
            .quitWarning("Uploading photos", isActive: outer)
        }
    }

    /// The screen after Control-Q, in an app with those warnings active.
    private func afterControlQ(inner: Bool, outer: Bool) -> (app: HeadlessApp, screen: String) {
        unsafe Page.inner = inner
        unsafe Page.outer = outer
        let app = HeadlessApp(Page(), width: 80, height: 24)
        app.frame(atNanos: 0)
        app.send(KeyEvent(key: .character("q"), ctrl: true))
        app.frame(atNanos: 20_000_000)
        return (app, app.screen.map(\.stripped).joined(separator: "\n"))
    }

    /// The outer modifier wrote its own list over what its content had
    /// gathered: empty when inactive, so Control-Q quit without asking.
    @Test("An inactive warning round an active one leaves it standing")
    func inactiveOuterKeepsInner() {
        let (app, screen) = afterControlQ(inner: true, outer: false)
        #expect(app.quitsRequested == 0)
        #expect(screen.contains("Unsaved draft"), "\(screen)")
        #expect(screen.contains("Second window open"), "siblings are still gathered: \(screen)")
        #expect(!screen.contains("Uploading photos"))
    }

    @Test("Both active, both are listed, once each")
    func bothListed() {
        let (app, screen) = afterControlQ(inner: true, outer: true)
        #expect(app.quitsRequested == 0)
        #expect(screen.components(separatedBy: "Unsaved draft").count == 2, "\(screen)")
        #expect(screen.components(separatedBy: "Uploading photos").count == 2, "\(screen)")
    }

    @Test("Only the outer active, it alone is listed; none active, Control-Q quits")
    func outerAloneAndNone() {
        let (app, screen) = afterControlQ(inner: false, outer: true)
        #expect(app.quitsRequested == 0)
        #expect(screen.contains("Uploading photos") && !screen.contains("Unsaved draft"), "\(screen)")
        #expect(afterControlQ(inner: false, outer: false).app.quitsRequested == 1)
    }
}
