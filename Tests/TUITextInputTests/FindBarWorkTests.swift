//  🖥️ TUI — A Terminal UI framework for Swift
//  FindBarWorkTests.swift
//
//  What the find bar draws for a key typed into the document: its options,
//  which the key does not change, as they were.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUITextInput
@testable import TUIView

@MainActor
@Suite("The find bar's work for a key in the document")
struct FindBarWorkTests {
    @Observable
    final class Document {
        var text = "one two one\ntwo one two"
    }

    /// A page that reads the document, as an app's does: a key's write of the
    /// text has every view below it looked at again.
    struct Page: View {
        @Bindable var document: Document

        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: "\(document.text.utf8.count) bytes")
                TextEditor(text: $document.text).findNavigator(isPresented: .constant(true))
            }
        }
    }

    @Test("A key in the document draws none of the bar's options afresh")
    func optionsAreKept() throws {
        let document = Document()
        let harness = InputChainHarness(width: 80, height: 12)
        for _ in 0..<2 { harness.frame(Page(document: document)) }
        for character in "one" {
            harness.press(KeyEvent(character: character))
            harness.frame(Page(document: document))
        }
        for phase in [MousePhase.pressed, .released] {
            harness.mouse(MouseEvent(button: .left, phase: phase, x: 2, y: 5))
            harness.frame(Page(document: document))
        }
        // The bodies evaluated for each key and its frame.
        var drawn: [Int] = []
        for character in "abcd" {
            let before = harness.tui.renderCache.rowWork
            harness.press(KeyEvent(character: character))
            let lines = harness.frame(Page(document: document)).lines.map(\.stripped)
            drawn.append(harness.tui.renderCache.rowWork.delta(since: before).bodies)
            #expect(lines.contains { $0.contains("Starts With") }, "\(lines)")
        }
        #expect(document.text.contains("abcd"), "\(document.text)")
        // The editor's, the fields' and the buttons' are 40; the options' are
        // 91 more.
        #expect(drawn.allSatisfy { $0 < 80 }, "bodies a key: \(drawn)")
    }

    @Test("Two keys on an option before the next frame each change it")
    func optionsReadLive() {
        let document = Document()
        let harness = InputChainHarness(width: 80, height: 12)
        func frame() -> [String] { harness.frame(Page(document: document)).lines.map(\.stripped) }
        _ = frame()
        _ = frame()
        for character in "ONE" {
            harness.press(KeyEvent(character: character))
            _ = frame()
        }
        #expect(frame().contains { $0.contains("1/3") }, "\(frame())")
        // Past the two arrows and Done, to the toggle.
        for _ in 0..<4 {
            harness.press(KeyEvent(key: .tab))
            _ = frame()
        }
        harness.press(KeyEvent(key: .space))
        #expect(frame().contains { $0.contains("0/0") }, "\(frame())")
        harness.press(KeyEvent(key: .space))
        harness.press(KeyEvent(key: .space))
        #expect(frame().contains { $0.contains("0/0") }, "\(frame())")
        harness.press(KeyEvent(key: .space))
        #expect(frame().contains { $0.contains("1/3") }, "\(frame())")
    }
}
