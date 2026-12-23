//  🖥️ TUI — A Terminal UI framework for Swift
//  MenuBarKeysBehindOpeningKeyTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICommands
@testable import TUIFoundation
import TUITesting

/// What the menus and the page did.
@MainActor
private final class Record {
    var log: [String] = []
}

/// Two menus over a page of two buttons, the scene's own commands taken away.
private struct TwoMenusApp: App {
    var record = Record()

    var body: some Scene {
        WindowGroup {
            VStack(spacing: 0) {
                Button("PageA") { record.log.append("page a") }
                Button("PageB") { record.log.append("page b") }
            }
        }
        .commandsRemoved()
        .commands {
            CommandMenu("Alpha") {
                Button("A1") { record.log.append("a1") }
                Button("A2") { record.log.append("a2") }
            }
            CommandMenu("Beta") {
                Button("B1") { record.log.append("b1") }
            }
        }
    }
}

/// Keys read right behind F10, or behind the key that opens one of the menu
/// bar's menus, are the bar's and the menu's: the page under them hears none.
///
/// The bar takes the keyboard where it is drawn, so F10, Down, Return in one
/// read (typed quickly, over ssh, or during a slow frame) lit the bar and
/// then pressed the page's focused button.
@MainActor
@Suite("Keys read behind the key that opens the menu bar")
struct MenuBarKeysBehindOpeningKeyTests {
    /// The app after its opening frames, with a clock that steps a frame at a
    /// time.
    @MainActor
    private final class Driver {
        let scene = TwoMenusApp()
        let app: TestApp
        private var now: Int64 = 0

        init() {
            app = TestApp(scene, width: 40, height: 12)
            frame()
            frame()
        }

        var log: [String] { scene.record.log }

        func frame() {
            now += 16_666_667
            app.frame(atNanos: now)
        }

        /// Hands `keys` to the app as one read of the terminal, as the run
        /// loop's drain does: with no frame between them, but for the frame a
        /// key that stops the reading asks for.
        func oneRead(_ keys: [Key]) throws {
            let state = try #require(app.headless.renderState as? AppState)
            _ = state.consumeControlActivated()
            for key in keys {
                if state.consumeControlActivated() { frame() }
                app.send(KeyEvent(key: key))
            }
            frame()
        }
    }

    @Test("F10, Down, Return in one read chooses the first menu's first item")
    func f10DownReturn() throws {
        let driver = Driver()
        try driver.oneRead([.f10, .down, .enter])
        #expect(driver.log == ["a1"])
    }

    @Test("F10 then Return in one read opens the first menu and presses nothing on the page")
    func f10Return() throws {
        let driver = Driver()
        try driver.oneRead([.f10, .enter])
        #expect(driver.log.isEmpty)
        #expect(driver.app.screen.contains("A1"), "\(driver.app.screen.lines)")
    }

    @Test("Right then Return in an open menu chooses the next menu's first item")
    func rightReturnInAnOpenMenu() throws {
        let driver = Driver()
        for key: Key in [.f10, .down] {
            driver.app.send(KeyEvent(key: key))
            driver.frame()
        }
        #expect(driver.app.screen.contains("A1"), "sanity: Alpha is open")
        try driver.oneRead([.right, .enter])
        #expect(driver.log == ["b1"])
    }

    @Test("Walking the titles stays one read")
    func walkingTheTitlesAsksNoFrame() throws {
        let driver = Driver()
        driver.app.send(KeyEvent(key: .f10))
        driver.frame()
        let state = try #require(driver.app.headless.renderState as? AppState)
        _ = state.consumeControlActivated()
        driver.app.send(KeyEvent(key: .right))
        driver.app.send(KeyEvent(key: .left))
        #expect(!state.consumeControlActivated(), "moving along the titles stopped the reading")
    }
}
