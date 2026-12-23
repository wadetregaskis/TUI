//  🖥️ TUI — A Terminal UI framework for Swift
//  MenuKeysBehindOpeningKeyTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
import TUIMenus
@testable import TUITestSupport

/// Keys read right behind the key that opens a menu are the menu's.
///
/// Keys bunch into one read over ssh, during a slow frame, and when they are
/// typed quickly. A menu takes the keyboard where it is drawn, and the key
/// that opened it only changed its state, so the keys behind it went to what
/// the last frame drew: Return pressed the page's focused button, or performed
/// a split menu's primary action, with the menu appearing afterwards.
@MainActor
@Suite("Keys read behind the key that opens a menu")
struct MenuKeysBehindOpeningKeyTests {
    private final class Log {
        var entries: [String] = []
    }

    /// Hands `keys` to `view` as one read of the terminal, after its opening
    /// frames.
    private func oneRead(_ keys: [KeyEvent], _ harness: InputChainHarness = InputChainHarness(), _ view: () -> some View) {
        harness.frame(view())
        harness.frame(view())
        harness.batch(keys.map(TerminalInput.key), view)
        harness.frame(view())
    }

    @Test("Down then Return on a menu with a primary action chooses its first item")
    func splitMenuDownThenReturn() {
        let log = Log()
        oneRead([KeyEvent(key: .down), KeyEvent(key: .enter)]) {
            Menu("Export") {
                Button("PDF") { log.entries.append("pdf") }
            } primaryAction: {
                log.entries.append("again")
            }
        }
        #expect(log.entries == ["pdf"])
    }

    @Test("Shift-F10 then Return chooses the context menu's first item, and presses nothing under it")
    func contextMenuKeyThenReturn() {
        let log = Log()
        oneRead([KeyEvent(key: .f10, shift: true), KeyEvent(key: .enter)]) {
            Button("Target") { log.entries.append("pressed") }
                .contextMenu {
                    Button("Cut") { log.entries.append("cut") }
                    Button("Copy") { log.entries.append("copy") }
                }
        }
        #expect(log.entries == ["cut"])
    }

    @Test("Right then Return on a submenu's row chooses the submenu's first item")
    func submenuRightThenReturn() {
        let log = Log()
        let harness = InputChainHarness()
        func view() -> some View {
            Menu("Actions") {
                Menu("Copy") {
                    Button("As Text") { log.entries.append("as text") }
                }
                Button("Delete") { log.entries.append("delete") }
            }
        }
        // Open, a frame after the key, on its first row: the submenu's.
        harness.play([KeyEvent(key: .enter)], view)
        harness.batch([.key(KeyEvent(key: .right)), .key(KeyEvent(key: .enter))], view)
        #expect(log.entries == ["as text"])
    }

    @Test("Arrows along an open menu stay one read")
    func arrowsInAMenuAskNoFrame() {
        let log = Log()
        let harness = InputChainHarness()
        func view() -> some View {
            Menu("Actions") {
                Button("One") { log.entries.append("one") }
                Button("Two") { log.entries.append("two") }
                Button("Three") { log.entries.append("three") }
            }
        }
        harness.play([KeyEvent(key: .enter)], view)
        var frames = 0
        harness.batch([.key(KeyEvent(key: .down)), .key(KeyEvent(key: .down)), .key(KeyEvent(key: .up))]) {
            frames += 1
            return view()
        }
        #expect(frames == 0, "moving the highlight drew \(frames) frames inside one read")
        harness.frame(view())
        harness.batch([.key(KeyEvent(key: .enter))], view)
        #expect(log.entries == ["two"])
    }
}
