//  🖥️ TUI — A Terminal UI framework for Swift
//  DisabledRowContextMenuTests.swift
//
//  A list row's `.contextMenu` under `.disabled(true)`, as SwiftUI does a
//  disabled view's (measured on macOS 15.8.3: `Tools/SwiftUIProbes/Context
//  menu on a disabled view (Q-A)/`): a secondary click on the row still
//  presents its menu, its items disabled when it is written inside the disabled
//  part (a submenu's row enabled) and enabled when outside it, and the list's
//  Shift+F10, which opens the cursor row's menu, opens it in neither. The
//  owner kept this as it is (Q-A, 2026-12-14); these pin it.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIApp
@testable import TUIFoundation
import TUILists
import TUIMenus
import TUITesting

/// Which items ran.
@MainActor
private final class Record {
    var ran: [String] = []
}

/// Where the second row's `.disabled(true)` stands against its menu.
private enum Scope: CaseIterable, Sendable {
    /// `.contextMenu { … }.disabled(true)`.
    case inside
    /// `.disabled(true).contextMenu { … }`.
    case outside
    /// `.contextMenu { … }` on a view whose own `body` says `.disabled(true)`.
    case outsideInBody
}

/// A text, disabled in its own `body`.
private struct DisabledText: View {
    let text: String

    var body: some View { Text(verbatim: text).disabled(true) }
}

/// Two rows: the first's menu enabled, the second's view disabled, the menu
/// inside the disabled part or outside it.
private struct Rows: View {
    let record: Record
    let scope: Scope
    @State private var selection: Set<Int> = [1]

    var body: some View {
        List(selection: $selection) {
            ForEach([1, 2], id: \.self) { id in
                if id == 1 {
                    Text(verbatim: "alpha").contextMenu { Button("Rename") { record.ran.append("Rename") } }
                } else {
                    switch scope {
                    case .inside: Text(verbatim: "beta").contextMenu { items }.disabled(true)
                    case .outside: Text(verbatim: "beta").disabled(true).contextMenu { items }
                    case .outsideInBody: DisabledText(text: "beta").contextMenu { items }
                    }
                }
            }
        }
        .frame(height: 8)
    }

    @ViewBuilder private var items: some View {
        Button("Copy") { record.ran.append("Copy") }
        Menu("More") { Button("Inner") { record.ran.append("Inner") } }
    }
}

@MainActor
@Suite("A list row's context menu under .disabled, as SwiftUI's")
struct DisabledRowContextMenuTests {
    private func app(_ record: Record, _ scope: Scope) -> TestApp {
        TestApp(width: 40, height: 12) { Rows(record: record, scope: scope) }
    }

    @Test(
        "A secondary click on the row presents its menu, the items disabled inside the disabled part, and the submenu's row not",
        arguments: Scope.allCases)
    fileprivate func pointer(scope: Scope) throws {
        let inside = scope == .inside
        let record = Record()
        let app = app(record, scope)
        try app.click("beta", button: .right)
        #expect(app.screen.contains("Copy"), "the menu presented: \(app.screen.lines)")
        try app.click("Copy")
        #expect(record.ran == (inside ? [] : ["Copy"]), "\(record.ran)")
        app.press(.escape)
        try app.click("beta", button: .right)
        try app.hover(over: "More")
        #expect(app.screen.contains("Inner"), "the submenu opened: \(app.screen.lines)")
        try app.click("Inner")
        #expect(record.ran == (inside ? [] : ["Copy", "Inner"]), "\(record.ran)")
    }

    @Test("The list's Shift+F10 opens an enabled row's menu, and not the disabled row's", arguments: Scope.allCases)
    fileprivate func keyboard(scope: Scope) {
        let record = Record()
        let app = app(record, scope)
        // The list has the focus, its cursor on the selected first row.
        app.press(.tab)
        app.press(.f10, modifiers: .shift)
        #expect(app.screen.contains("Rename"), "the control: the first row's menu: \(app.screen.lines)")
        app.press(.escape)
        for key in [Key.down, .down] {
            app.press(key)
            app.press(.f10, modifiers: .shift)
            #expect(!app.screen.contains("Copy"), "the disabled row's menu opened: \(app.screen.lines)")
            app.press(.escape)
        }
        #expect(record.ran.isEmpty, "\(record.ran)")
    }
}
