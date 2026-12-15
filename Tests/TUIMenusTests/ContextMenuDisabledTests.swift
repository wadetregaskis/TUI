//  🖥️ TUI — A Terminal UI framework for Swift
//  ContextMenuDisabledTests.swift
//
//  A `.contextMenu` on a view that `.disabled(true)` covers, as SwiftUI does
//  it (measured on macOS 15.8.3: `Tools/SwiftUIProbes/Context menu on a
//  disabled view (Q-A)/`): a secondary click still presents the menu, on a
//  plain view, a button and a container alike. With the menu inside the
//  disabled scope (`.contextMenu { … }.disabled(true)`) its items come up
//  disabled, but a submenu's own row stays enabled, so the submenu opens, its
//  items disabled; outside it (`.disabled(true).contextMenu { … }`) they are
//  enabled. A disabled view takes no focus, so no key opens its menu. The
//  owner kept this as it is (Q-A, 2026-12-14); these pin it.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
import TUIMenus
import TUITesting

/// Which items ran.
@MainActor
private final class Record {
    var ran: [String] = []
}

/// Where `.disabled(true)` stands against the menu.
private enum Scope: CaseIterable, Sendable {
    /// No `.disabled`: the control.
    case enabled
    /// `.contextMenu { … }.disabled(true)`: the menu is inside the disabled scope.
    case inside
    /// `.disabled(true).contextMenu { … }`: only the content is.
    case outside
    /// `.contextMenu { … }` on a view whose own `body` says `.disabled(true)`:
    /// only the content is, as in ``outside``, out of the menu's sight.
    case outsideInBody
}

/// `content`, disabled in its own `body`.
private struct DisabledInBody<Content: View>: View {
    let content: Content

    var body: some View { content.disabled(true) }
}

/// The view the menu is on, as the probe has them.
private enum Kind: CaseIterable, Sendable {
    case text, button, vstack

    /// What to point at.
    var target: String {
        switch self {
        case .text: "Plain text"
        case .button: "Press"
        case .vstack: "One"
        }
    }
}

/// The keys that open a context menu from the keyboard.
private enum OpenKey: CaseIterable, Sendable {
    case shiftF10, menuKey, controlReturn
}

@MainActor
@ViewBuilder
private func content(_ kind: Kind, _ record: Record) -> some View {
    switch kind {
    case .text: Text(verbatim: "Plain text")
    case .button: Button("Press") { record.ran.append("Press") }
    case .vstack:
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "One")
            Text(verbatim: "Two")
        }
    }
}

/// Two buttons and a submenu of one, as the probe's menu is.
@MainActor
@ViewBuilder
private func items(_ record: Record) -> some View {
    Button("Copy") { record.ran.append("Copy") }
    Button("Delete") { record.ran.append("Delete") }
    Menu("More") { Button("Inner") { record.ran.append("Inner") } }
}

extension View {
    @MainActor
    @ViewBuilder
    fileprivate func scoped(_ scope: Scope, _ record: Record) -> some View {
        switch scope {
        case .enabled: contextMenu { items(record) }
        case .inside: contextMenu { items(record) }.disabled(true)
        case .outside: disabled(true).contextMenu { items(record) }
        case .outsideInBody: DisabledInBody(content: self).contextMenu { items(record) }
        }
    }
}

@MainActor
@Suite("A context menu on a disabled view, as SwiftUI's")
struct ContextMenuDisabledTests {
    private func app(_ kind: Kind, _ scope: Scope, _ record: Record) -> TestApp {
        TestApp(width: 40, height: 14) {
            VStack(alignment: .leading, spacing: 0) {
                content(kind, record).scoped(scope, record)
                Spacer()
            }
        }
    }

    @Test(
        "A secondary click presents the menu; its items run unless the menu is inside the disabled scope",
        arguments: Kind.allCases, Scope.allCases)
    fileprivate func pointer(kind: Kind, scope: Scope) throws {
        let record = Record()
        let app = app(kind, scope, record)
        try app.click(kind.target, button: .right)
        #expect(app.screen.contains("Copy"), "the menu presented: \(app.screen.lines)")
        try app.click("Copy")
        #expect(record.ran == (scope == .inside ? [] : ["Copy"]), "\(record.ran)")
    }

    @Test(
        "A submenu's row stays enabled inside the disabled scope: it opens, its items as disabled as the menu's",
        arguments: Kind.allCases, Scope.allCases)
    fileprivate func submenu(kind: Kind, scope: Scope) throws {
        let record = Record()
        let app = app(kind, scope, record)
        try app.click(kind.target, button: .right)
        try app.hover(over: "More")
        #expect(app.screen.contains("Inner"), "the submenu opened: \(app.screen.lines)")
        try app.click("Inner")
        #expect(record.ran == (scope == .inside ? [] : ["Inner"]), "\(record.ran)")
    }

    @Test(
        "A disabled view takes no focus, so no key opens its menu; an enabled one's opens",
        arguments: Kind.allCases, Scope.allCases)
    fileprivate func keyboard(kind: Kind, scope: Scope) {
        for key in OpenKey.allCases {
            let record = Record()
            let app = app(kind, scope, record)
            var opened = false
            // An enabled button is two stops, its own and the menu's: the
            // keys are tried at each.
            for _ in 0..<3 where !opened {
                app.press(.tab)
                if scope != .enabled {
                    #expect(app.focusedID == nil, "\(key): a disabled view took the focus: \(app.focusedID ?? "")")
                }
                switch key {
                case .shiftF10: app.press(.f10, modifiers: .shift)
                case .menuKey: app.press(.menu)
                case .controlReturn: app.press(.enter, modifiers: .control)
                }
                opened = app.screen.contains("Copy")
            }
            #expect(opened == (scope == .enabled), "\(key): \(app.screen.lines)")
            #expect(!record.ran.contains("Press"), "\(key) pressed the button: \(record.ran)")
        }
    }
}

/// Whether the view below is disabled.
@MainActor
@Observable
private final class SelfDisabling {
    var isOff = false
}

/// A view that disables itself in its own `body` once told to, and shows
/// whether it was told it holds the focus.
private struct DisablesItself: View {
    let model: SelfDisabling

    var body: some View {
        FocusReader().disabled(model.isOff)
    }
}

private struct FocusReader: View {
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        Text(verbatim: isFocused ? "Focused" : "Plain")
    }
}

extension ContextMenuDisabledTests {
    // The frame drawn as it disables itself is drawn by hand, and nothing
    // after it: the frame the change asks for next would mend what that one
    // showed.
    @Test("A focused view that disables itself in its body is not shown focused, and gives up the focus")
    func disablesItselfWhileFocused() {
        let record = Record()
        let model = SelfDisabling()
        let app = TestApp(width: 40, height: 14) {
            VStack(alignment: .leading, spacing: 0) {
                DisablesItself(model: model).contextMenu { items(record) }
                Spacer()
            }
        }
        app.press(.tab)
        #expect(app.screen.contains("Focused"), "Tab did not focus it: \(app.screen.lines)")
        model.isOff = true
        app.frame(atNanos: app.headless.lastFrameNanos + 1_000_000)
        #expect(app.screen.contains("Plain"), "shown focused while disabled: \(app.screen.lines)")
        #expect(app.focusedID == nil, "it kept the focus: \(app.focusedID ?? "")")
        app.press(.f10, modifiers: .shift)
        app.frame(atNanos: app.headless.lastFrameNanos + 1_000_000)
        #expect(!app.screen.contains("Copy"), "Shift+F10 opened its menu: \(app.screen.lines)")
    }
}
