//  🖥️ TUI — A Terminal UI framework for Swift
//  NotificationF6ShortcutTests.swift
//
//  An app's keyboard shortcut on F6 runs while a toast is drawn, rather than
//  F6 moving the focus into the toasts, and the status bar stops naming F6
//  (the owner's ruling Q1215-TABKEY, 2026-12-15: "app shortcuts win over
//  built-in ones, in general").
//
//  Created by Wade Tregaskis
//  License: MIT

import Synchronization
import Testing

import TUIApp
@testable import TUIAppTestSupport
@testable import TUIChrome
@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport

@MainActor
@Suite("An app's shortcut on F6 and the toasts")
struct NotificationF6ShortcutTests {
    /// F6 as a key equivalent: AppKit's `NSF6FunctionKey`.
    private static let f6 = KeyEquivalent("\u{F709}")

    /// A page whose focused button has a shortcut on F6.
    private func page(_ count: ActionCount) -> some View {
        _WindowChromeHost(
            content: Button("Page") { count.value.withLock { $0 += 1 } }
                .focusID("page")
                .keyboardShortcut(Self.f6, modifiers: []))
    }

    @Test("F6 runs the app's shortcut, the focus stays on the page, and the bar doesn't name F6")
    func appShortcutOnF6() {
        let service = NotificationService()
        defer { service.dismissAll() }
        service.post("Saved", duration: 30, actions: [NotificationAction("Open") {}])
        let count = ActionCount()
        let harness = InputChainHarness(width: 70, height: 16) { $0.notificationService = service }
        harness.now = Int64(MonotonicClock.nowNanoseconds) + 1_000_000_000
        harness.frame(page(count))
        #expect(!harness.statusBar.currentItems.contains { $0.shortcut == Shortcut.f6 })
        harness.press(KeyEvent(key: .f6))
        harness.frame(page(count))
        #expect(count.value.withLock { $0 } == 1)
        #expect(harness.focusManager.currentFocusedID == "page")
    }
}
