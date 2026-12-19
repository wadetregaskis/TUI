//  🖥️ TUI — A Terminal UI framework for Swift
//  ListOutlineReadlineArrowTests.swift
//
//  A hierarchical `List` takes readline's ESC f / ESC b as Option-Right /
//  Option-Left only where the terminal sends those arrows that way. Where it
//  reports keys unambiguously, ESC f is Option-F, which the menu bar's File
//  menu is owed.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIApp
@testable import TUICore
@testable import TUIFoundation
import TUILists
import TUITesting

private struct Node: Identifiable, Hashable, Sendable {
    let id: String
    var children: [Self]?
}

private let tree = [
    Node(id: "Sources", children: [Node(id: "Views", children: [Node(id: "Leaf", children: nil)])])
]

@MainActor
@Suite("Readline arrows in a hierarchical List")
struct ListOutlineReadlineArrowTests {
    private func makeApp() -> TestApp {
        let app = TestApp(width: 30, height: 8) {
            List(tree, children: \.children) { Text($0.id) }
        }
        app.press(.tab)
        return app
    }

    @Test("ESC f and ESC b open and close a branch where the terminal sends them for Option-arrows")
    func legacyTerminalTakesReadlineArrows() {
        let app = makeApp()
        app.press(.character("f"), modifiers: .option)
        #expect(app.screen.contains("Leaf"), "ESC f opens the branch and everything under it")
        app.press(.character("b"), modifiers: .option)
        #expect(!app.screen.contains("Views"), "ESC b closes it all")
    }

    @Test("Option-F and Option-B are left alone where the terminal reports keys unambiguously")
    func disambiguatingTerminalLeavesThemAlone() {
        let app = makeApp()
        app.terminalCapabilities = TerminalCapabilities(supported: .disambiguatedKeys, unsupported: [])
        app.press(.character("f"), modifiers: .option)
        #expect(!app.screen.contains("Views"), "Option-F opens no branch")
        app.press(.right, modifiers: .option)
        #expect(app.screen.contains("Leaf"), "Option-Right still opens it all")
        app.press(.character("b"), modifiers: .option)
        #expect(app.screen.contains("Leaf"), "Option-B closes nothing")
    }
}
