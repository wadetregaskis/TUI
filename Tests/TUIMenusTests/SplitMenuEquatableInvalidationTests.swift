//  🖥️ TUI — A Terminal UI framework for Swift
//  SplitMenuEquatableInvalidationTests.swift
//
//  Verifies split-menu caret clicks invalidate equatable wrapper memos
//  and propagate state through StateBox.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
import TUIMenus
import TUITesting
@testable import TUITestSupport

@MainActor
private final class MenuActionLog {
    var items: [String] = []
}

private struct EquatableSplitMenuRow: View, @MainActor Equatable {
    let token: Int
    let log: MenuActionLog

    @MainActor static func == (lhs: Self, rhs: Self) -> Bool { lhs.token == rhs.token }

    var body: some View {
        Menu("Run") {
            Button("Item A") { log.items.append("item-a") }
        } primaryAction: {
            log.items.append("primary")
        }
    }
}

@MainActor
@Suite("Split menu equatable invalidation")
struct SplitMenuEquatableInvalidationTests {
    @Test("Split menu caret click invalidates equatable wrapper memo while sibling holds focus")
    func splitMenuCaretInvalidatesEquatableMemo() throws {
        let log = MenuActionLog()
        let app = TestApp(width: 40, height: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Button("Focus Anchor") { log.items.append("anchor") }
                EquatableSplitMenuRow(token: 1, log: log).equatable()
            }
        }
        // Settle initial focus assignment ("Focus Anchor") into the memo cache first.
        _ = app.screen
        app.advance(by: .milliseconds(1))
        let caret = try #require(app.screen.location(of: DropdownMenu.closedCaret), "\(app.screen.text)")
        app.click(at: caret)
        #expect(app.screen.contains("Item A"), "caret click inside equatable wrapper should open menu:\n\(app.screen.text)")
        try app.click("Item A")
        #expect(log.items == ["item-a"])
    }
}
