//  🖥️ TUI — A Terminal UI framework for Swift
//  PagingKeyboardShortcutTests.swift
//
//  An app's `.keyboardShortcut` on Page Up, Page Down, Home or End takes the
//  key before the focus system scrolls the page with it, as one on an arrow
//  takes it before the focus moves (the owner's ruling Q1215-TABKEY,
//  2026-12-15: "app shortcuts win over built-in ones, in general"). The
//  focused control still has the key first.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
import TUITesting

/// How many times the action under test ran.
private final class Count: @unchecked Sendable {
    var value = 0
}

@MainActor
@Suite("Keyboard shortcuts on the paging keys")
struct PagingKeyboardShortcutTests {

    /// The keys that scroll a page down from its top, and their equivalents.
    nonisolated static let keys: [(KeyEquivalent, Key)] = [(.pageDown, .pageDown), (.end, .end)]

    /// A scroll view taller than the screen, whose focused button cannot
    /// scroll, and a shortcut on `key` (or none).
    private func page(_ count: Count, shortcut key: KeyEquivalent?) -> TestApp {
        TestApp(width: 30, height: 6) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Button("Go") { count.value += 1 }
                        .keyboardShortcut(key.map { KeyboardShortcut($0, modifiers: []) })
                    ForEach(0..<40, id: \.self) { Text("row \($0)") }
                }
            }
        }
    }

    @Test("A shortcut on a paging key fires, and the page stays where it was", arguments: keys.indices)
    func pagingShortcutFires(index: Int) {
        let (equivalent, key) = Self.keys[index]
        let count = Count()
        let app = page(count, shortcut: equivalent)
        let before = app.screen.lines
        #expect(app.press(key))
        #expect(count.value == 1)
        #expect(app.screen.lines == before)
    }

    @Test("Without a shortcut on it, a paging key still scrolls the page", arguments: keys.indices)
    func unboundPagingKeyScrolls(index: Int) {
        let count = Count()
        let app = page(count, shortcut: nil)
        let before = app.screen.lines
        #expect(app.press(Self.keys[index].1))
        #expect(count.value == 0)
        #expect(app.screen.lines != before)
    }
}
