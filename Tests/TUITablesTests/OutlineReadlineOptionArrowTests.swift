//  🖥️ TUI — A Terminal UI framework for Swift
//  OutlineReadlineOptionArrowTests.swift
//
//  Created by LAYERED.work
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUICore
@testable import TUIFoundation
@testable import TUITables
import TUITesting
@testable import TUIView

private struct FolderNode: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    var children: [Self]?
}

@MainActor
private struct OutlineReadlineHarness: View {
    @State private var expanded: Set<String> = []
    @State private var selection: String? = "root"

    let roots: [FolderNode] = [
        FolderNode(
            id: "root", name: "Root",
            children: [
                FolderNode(
                    id: "sub", name: "Sub",
                    children: [
                        FolderNode(id: "leaf", name: "Leaf", children: nil)
                    ])
            ])
    ]

    var body: some View {
        Table(roots, children: \.children, expansion: $expanded, selection: $selection) {
            TableColumn("Name", value: \.name)
        }
        .selectionFollowsCursor()
    }
}

@MainActor
@Suite("Outline Table accepts readline ESC b and ESC f for Option-Left and Option-Right")
struct OutlineReadlineOptionArrowTests {
    @Test("ESC f expands the focused branch and its descendants, and ESC b collapses them all")
    func escFAndEscBExpandAndCollapseRecursively() {
        let app = TestApp(width: 40, height: 10) {
            OutlineReadlineHarness()
        }
        #expect(app.screen.contains("Root"))
        #expect(!app.screen.contains("Sub"))
        #expect(!app.screen.contains("Leaf"))

        // macOS Terminal and iTerm2 default profile send ESC f for Option-Right.
        app.press(.character("f"), modifiers: .option)
        #expect(app.screen.contains("Sub"), "ESC f should open Root")
        #expect(app.screen.contains("Leaf"), "ESC f should also open descendant Sub")

        // macOS Terminal and iTerm2 default profile send ESC b for Option-Left.
        app.press(.character("b"), modifiers: .option)
        #expect(!app.screen.contains("Sub"), "ESC b should close Root")
        #expect(!app.screen.contains("Leaf"), "ESC b should hide Leaf")

        // Plain Right should now open only Root, proving Sub was also closed by ESC b.
        app.press(.right)
        #expect(app.screen.contains("Sub"))
        #expect(!app.screen.contains("Leaf"), "Sub should remain closed after ESC b collapsed descendants")
    }

    @Test("Where the terminal reports keys unambiguously, ESC f is Option-F and the tree leaves it alone")
    func disambiguatingTerminalLeavesOptionFAlone() {
        let app = TestApp(width: 40, height: 10) {
            OutlineReadlineHarness()
        }
        // A kitty-protocol terminal sends Option-Right as itself, so ESC f there
        // can only be Option-F: the menu bar's and the app's, not the tree's.
        app.terminalCapabilities = TerminalCapabilities(supported: .disambiguatedKeys, unsupported: [])
        app.press(.character("f"), modifiers: .option)
        #expect(!app.screen.contains("Sub"), "Option-F opens no branch")

        app.press(.right, modifiers: .option)
        #expect(app.screen.contains("Leaf"), "Option-Right still opens the branch and everything under it")
        app.press(.character("b"), modifiers: .option)
        #expect(app.screen.contains("Leaf"), "Option-B closes nothing")
        app.press(.left, modifiers: .option)
        #expect(!app.screen.contains("Sub"), "Option-Left closes it all")
    }
}
