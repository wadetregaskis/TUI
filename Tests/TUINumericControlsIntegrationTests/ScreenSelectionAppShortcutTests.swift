//  🖥️ TUI — A Terminal UI framework for Swift
//  ScreenSelectionAppShortcutTests.swift
//
//  While a selection of the screen is drawn, its copy key and Escape give way
//  to an app's own keyboard shortcut on them: the app's ⌘C runs rather than
//  the selection being copied, and its cancel button rather than the
//  selection being cleared (the owner's ruling Q1215-TABKEY, 2026-12-15:
//  "app shortcuts win over built-in ones, in general").
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport

@MainActor
@Suite("Screen selection: an app's shortcut on its keys")
struct ScreenSelectionAppShortcutTests {
    final class Counts: @unchecked Sendable {
        var copies = 0
        var cancels = 0
    }

    /// Text to select, and buttons with the app's ⌘C and cancel shortcuts.
    struct Page: View {
        let counts: Counts
        var body: some View {
            VStack(alignment: .leading) {
                Text("alpha beta gamma")
                Button("Copy") { counts.copies += 1 }.keyboardShortcut("c")
                Button("Cancel") { counts.cancels += 1 }.keyboardShortcut(.cancelAction)
            }
        }
    }

    /// A harness with `page` drawn, and "alpha" selected by a drag.
    private func selected(_ page: Page, log: SystemClipboardLog) -> InputChainHarness {
        let harness = InputChainHarness(width: 40, height: 8)
        harness.tui.clipboardWriter = ClipboardWriter.stated(terminal: .unsupported, isLocal: true, log: log)
        harness.frame(page)
        let lines = harness.frame(page).lines.map(\.stripped)
        let row = lines.firstIndex { $0.contains("alpha") } ?? 0
        let column = lines[row].distance(from: lines[row].startIndex, to: lines[row].range(of: "alpha")!.lowerBound)
        for (phase, x) in [(MousePhase.pressed, column), (.dragged, column + 4), (.released, column + 4)] {
            harness.mouse(MouseEvent(button: .left, phase: phase, x: x, y: row))
            harness.frame(page)
        }
        return harness
    }

    @Test("The app's ⌘C runs, and the selection isn't copied")
    func copyGivesWay() {
        let counts = Counts()
        let log = SystemClipboardLog()
        let harness = selected(Page(counts: counts), log: log)
        #expect(harness.tui.screenSelection.current?.text == "alpha")
        #expect(harness.press(KeyEvent(key: .character("c"), ctrl: true)))
        #expect(counts.copies == 1)
        #expect(log.writes.isEmpty)
    }

    @Test("The app's cancel button takes Escape, and the selection stays")
    func escapeGivesWay() {
        let counts = Counts()
        let harness = selected(Page(counts: counts), log: SystemClipboardLog())
        #expect(harness.tui.screenSelection.hasSelection)
        #expect(harness.press(KeyEvent(key: .escape)))
        #expect(counts.cancels == 1)
        #expect(harness.tui.screenSelection.hasSelection)
    }
}
