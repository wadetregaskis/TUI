//  🖥️ TUI — A Terminal UI framework for Swift
//  CustomStatusBarItemTests.swift
//
//  A status bar item of an app's own type: its key runs it, a click runs it, and
//  one with neither key nor action does nothing.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
import TUIChrome
@testable import TUICore
@testable import TUIFoundation
import TUITesting

private struct SaveItem: StatusBarItemProtocol {
    let id = "save"
    let shortcut = "s"
    let label = "save"
    var triggerKey: Key? = .character("s")
    let saved: @MainActor () -> Void

    func execute() { MainActor.assumeIsolated { saved() } }
}

/// An app with a status bar along the bottom, which a `TestApp` of a view alone
/// has not.
private struct BarApp<Content: View>: App {
    let page: @MainActor () -> Content
    /// `App`'s requirement; these are built with ``init(_:)``.
    init() { page = { fatalError("built with init(_:)") } }
    init(@ViewBuilder _ page: @escaping @MainActor () -> Content) { self.page = page }

    var body: some Scene {
        WindowGroup {
            page().toolbar { ToolbarItem(placement: .bottomBar) { StatusBar() } }
        }
    }
}

@MainActor
@Suite("A status bar item of an app's own type")
struct CustomStatusBarItemTests {
    @MainActor private final class Saves { var made = 0 }

    @Test("Its key runs it, and so does a click")
    func runs() throws {
        let saves = Saves()
        let app = TestApp(
            BarApp {
                Button("Body") {}.statusBarItems([SaveItem { saves.made += 1 }])
            }, width: 60, height: 8)
        app.advance(by: .milliseconds(17))
        app.press(KeyEvent(key: .character("s")))
        #expect(saves.made == 1)
        app.click(at: try #require(app.screen.location(of: "save")))
        #expect(saves.made == 2)
    }

    @Test("One with no key is there to be read")
    func informational() throws {
        let saves = Saves()
        let app = TestApp(
            BarApp {
                Button("Body") {}.statusBarItems([SaveItem(triggerKey: nil) { saves.made += 1 }])
            }, width: 60, height: 8)
        app.advance(by: .milliseconds(17))
        app.press(KeyEvent(key: .character("s")))
        app.click(at: try #require(app.screen.location(of: "save")))
        #expect(saves.made == 0)
    }

    /// Only a `StatusBarItem` can say whether it repeats, and an item of
    /// another type was taken for one that does not.
    @Test("A held key runs it again on each repeat, as it does a StatusBarItem")
    func repeats() {
        let saves = Saves()
        let app = TestApp(
            BarApp {
                Button("Body") {}.statusBarItems([SaveItem { saves.made += 1 }])
            }, width: 60, height: 8)
        app.advance(by: .milliseconds(17))
        app.press(KeyEvent(key: .character("s")))
        app.press(KeyEvent(key: .character("s"), phase: .repeat))
        app.press(KeyEvent(key: .character("s"), phase: .repeat))
        #expect(saves.made == 3)
    }
}
