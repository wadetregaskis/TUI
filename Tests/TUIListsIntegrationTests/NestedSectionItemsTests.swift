//  🖥️ TUI — A Terminal UI framework for Swift
//  NestedSectionItemsTests.swift
//
//  Status bar items and the focus sections they are declared in: those of the
//  sections round the one with the focus show with its own, and those written
//  after a `.focusSection` are that section's.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIApp
@testable import TUIAppTestSupport
import TUIChrome
@testable import TUICore
import TUIFoundation
import TUINavigation
import TUIPresentation
import TUITesting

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
@Suite("Status bar items in nested focus sections")
struct NestedSectionItemsTests {
    @MainActor private final class Log { var ran: [String] = [] }

    private let log = Log()

    private func item(_ key: Character, _ label: String) -> StatusBarItem {
        StatusBarItem(shortcut: String(key), label: label) { [log] in log.ran.append(label) }
    }

    /// Which of `labels` the bar shows.
    private func shown(_ labels: [String], in app: TestApp) -> [String] {
        let bar = app.screen.lines.suffix(3).joined()
        return labels.filter { bar.contains($0) }
    }

    @Test("An outer section's items show and run while a section inside it has the focus")
    func outer() {
        let app = TestApp(
            BarApp {
                VStack {
                    Button("Edit") {}
                    HStack {
                        Button("A") {}
                        Button("B") {}
                    }
                    .statusBarItems { item("b", "inner") }
                    .focusSection("inner")
                }
                .statusBarItems {
                    item("n", "outer")
                    item("b", "covered")
                }
                .focusSection("outer")
                .statusBarItems { item("g", "page") }
            }, width: 70, height: 10)
        app.advance(by: .milliseconds(17))
        #expect(shown(["inner", "outer", "covered", "page"], in: app) == ["outer", "covered", "page"], "\(app.screen)")
        app.press(.tab)
        #expect(shown(["inner", "outer", "covered", "page"], in: app) == ["inner", "outer", "page"], "\(app.screen)")
        app.press(KeyEvent(key: .character("n")))
        app.press(KeyEvent(key: .character("b")))
        app.press(KeyEvent(key: .character("g")))
        #expect(log.ran == ["outer", "inner", "page"])
    }

    @Test("A split view's column's items show while a section in the column has the focus")
    func splitView() {
        let app = TestApp(
            BarApp {
                NavigationSplitView {
                    Button("Side") {}
                } detail: {
                    VStack {
                        Button("Edit") {}
                        HStack { Button("A") {}.focusID("a") }.focusSection()
                    }
                    .statusBarItems { item("n", "new") }
                }
            }, width: 90, height: 12)
        app.advance(by: .milliseconds(17))
        var seen: [Bool] = []
        for _ in 0..<8 {
            if app.focusedID == "a" { seen.append(!shown(["new"], in: app).isEmpty) }
            app.press(.tab)
        }
        #expect(!seen.isEmpty && seen.allSatisfy { $0 }, "\(seen) \(app.screen)")
    }

    @Test("Items that replace the rest stop at their own section")
    func replacing() {
        let app = TestApp(
            BarApp {
                VStack {
                    Button("Edit") {}
                    Button("A") {}
                        .statusBarItems(.replace) { item("b", "inner") }
                        .focusSection("inner")
                }
                .statusBarItems { item("n", "outer") }
                .focusSection("outer")
            }, width: 70, height: 10)
        app.advance(by: .milliseconds(17))
        #expect(shown(["inner", "outer"], in: app) == ["outer"])
        app.press(.tab)
        #expect(shown(["inner", "outer"], in: app) == ["inner"])
        app.press(KeyEvent(key: .character("n")))
        #expect(log.ran.isEmpty)
    }

    @Test("Items written after a focus section are the section's")
    func after() {
        let app = TestApp(
            BarApp {
                HStack {
                    Button("One") {}
                        .focusSection("playlist")
                        .statusBarItems { item("p", "play") }
                    Button("Two") {}
                        .statusBarItems { item("i", "inside") }
                        .focusSection("tracklist")
                        .statusBarItems(.replace) { item("p", "select") }
                }
                .statusBarItems { item("g", "page") }
            }, width: 70, height: 10)
        app.advance(by: .milliseconds(17))
        #expect(shown(["play", "select", "inside", "page"], in: app) == ["play", "page"], "\(app.screen)")
        app.press(KeyEvent(key: .character("p")))
        app.press(.tab)
        #expect(shown(["play", "select", "inside", "page"], in: app) == ["select", "inside"], "\(app.screen)")
        app.press(KeyEvent(key: .character("p")))
        #expect(log.ran == ["play", "select"])
    }

    @Test("In a sheet, the sheet's items show in its sections and the page's in none")
    func sheet() {
        let app = TestApp(
            BarApp {
                Button("Page") {}
                    .focusSection("page")
                    .statusBarItems { item("g", "page") }
                    .sheet(isPresented: .constant(true)) {
                        VStack {
                            Button("First") {}
                            VStack {
                                Button("Second") {}
                                Button("Third") {}.focusSection("innermost")
                            }
                            .statusBarItems { item("m", "middle") }
                            .focusSection("middle")
                        }
                        .statusBarItems { item("s", "sheet") }
                    }
            }, width: 70, height: 16)
        app.advance(by: .milliseconds(17))
        #expect(shown(["page", "middle", "sheet"], in: app) == ["sheet"], "\(app.screen)")
        app.press(.tab)
        #expect(shown(["page", "middle", "sheet"], in: app) == ["middle", "sheet"], "\(app.screen)")
        app.press(.tab)
        #expect(shown(["page", "middle", "sheet"], in: app) == ["middle", "sheet"], "\(app.screen)")
    }
}
