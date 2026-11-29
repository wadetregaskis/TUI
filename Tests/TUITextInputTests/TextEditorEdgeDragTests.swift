//  🖥️ TUI — A Terminal UI framework for Swift
//  TextEditorEdgeDragTests.swift
//
//  A drag selection held below a TextEditor scrolls it a row at a time and
//  carries the selection on (hunt DND-10); a release ends it, and so does a
//  newer press, which says the release was lost.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIApp
import TUICore
import TUIFoundation
import TUITesting
import TUITextInput

private struct Probe: View {
    @State private var text = (0..<200).map { "line \($0)" }.joined(separator: "\n")
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TextEditor(text: $text).frame(width: 20, height: 10)
            // Unselectable, so a press on it is taken by nothing at all, and
            // the dispatcher keeps the editor's capture.
            Text(verbatim: "lines=\(text.split(separator: "\n", omittingEmptySubsequences: false).count)")
                .textSelection(.disabled)
        }
    }
}

@MainActor
@Suite("A drag held past a TextEditor's edge")
struct TextEditorEdgeDragTests {
    private func send(_ app: TestApp, _ phase: MousePhase, y: Int) {
        app.mouse(MouseEvent(button: .left, phase: phase, x: 2, y: y))
    }

    /// How many lines the text has: typing over the selection takes out the
    /// lines it spans.
    private func lineCount(_ app: TestApp) -> Int? {
        app.screen.line(containing: "lines=").flatMap { Int($0.split(separator: "=").last ?? "") }
    }

    @Test("Held below the editor for a second, the selection's head is past the first screenful")
    func dragBelowScrolls() {
        let app = TestApp(width: 30, height: 16) { Probe() }
        send(app, .pressed, y: 2)
        send(app, .dragged, y: 13)
        app.advance(by: .seconds(1))
        send(app, .released, y: 13)
        app.type("X")
        // From line 2 to the head's line L, replaced by one: 200 − (L − 2)
        // lines. Clamped to the rows on screen, L was 9, the last drawn.
        let count = lineCount(app)
        #expect(count.map { $0 <= 192 } == true, "the head reached line 10 or later: \(app.screen)")
    }

    @Test("A newer press ends the repeat whose release was lost")
    func newerPressEndsIt() {
        let app = TestApp(width: 30, height: 16) { Probe() }
        send(app, .pressed, y: 2)
        send(app, .dragged, y: 13)
        // The release never comes; the next press is on the label below the
        // editor, which nothing takes, so the old capture stays where it was.
        send(app, .pressed, y: 10)
        let after = app.screen.text
        app.advance(by: .seconds(1))
        #expect(app.screen.text == after, "nothing scrolled after the newer press: \(app.screen)")
    }
}
