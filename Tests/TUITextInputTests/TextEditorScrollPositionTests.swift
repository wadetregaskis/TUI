//  🖥️ TUI — A Terminal UI framework for Swift
//  TextEditorScrollPositionTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing
import TUIApp
@testable import TUIAppTestSupport
import TUICore
import TUIFoundation
import TUITesting
import TUITextInput

@MainActor
@Observable
private final class ScrollTestModel {
    var text: String
    var scroll = TextEditorScrollPosition()

    init(lineCount: Int) {
        self.text = (0..<lineCount).map { "line \($0)" }.joined(separator: "\n")
    }
}

@MainActor
@Suite("TextEditor scroll position")
struct TextEditorScrollPositionTests {
    @Test("Reads visible lines and scrolls programmatically without moving the caret")
    func readsAndScrollsWithoutMovingCaret() {
        let model = ScrollTestModel(lineCount: 40)
        let app = TestApp(width: 30, height: 6) {
            TextEditor(
                text: Binding(get: { model.text }, set: { model.text = $0 })
            )
            .textEditorScrollPosition(Binding(get: { model.scroll }, set: { model.scroll = $0 }))
        }

        _ = app.screen
        #expect(model.scroll.topLine == 0)
        #expect(model.scroll.visibleLines == 0..<6)

        // Scroll to line 20 without moving the caret.
        model.scroll.scrollTo(line: 20)
        let scrolled = app.screen.text
        #expect(scrolled.split(separator: "\n").first?.contains("line 20") == true, "\(scrolled)")
        #expect(model.scroll.topLine == 20)
        #expect(model.scroll.visibleLines == 20..<26)

        // Typing still inserts at line 0 (the caret did not move), snapping back to it.
        app.type("X")
        #expect(model.text.hasPrefix("Xline 0"))
        #expect(model.scroll.topLine == 0)
    }

    @Test("A scroll's new place is read in the frame that shows it, with no other frame to come")
    func reportsInTheFrame() {
        let model = ScrollTestModel(lineCount: 60)
        let app = TestApp(width: 30, height: 7) {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: "from \(model.scroll.topLine ?? -1)")
                TextEditor(text: Binding(get: { model.text }, set: { model.text = $0 }))
                    .textEditorScrollPosition(Binding(get: { model.scroll }, set: { model.scroll = $0 }))
            }
        }
        app.press(.tab)
        // The first page's caret is still on the screen it left.
        app.press(.pageDown)
        _ = app.screen
        for step in 1...4 {
            let before = model.scroll.topLine
            _ = app.headless.takeFrameRequest()
            app.send(KeyEvent(key: .pageDown))
            app.frame(atNanos: app.headless.lastFrameNanos + Int64(step) * 16_666_667)
            #expect(!app.headless.takeFrameRequest(), "the page's place cost a frame of its own")
            let lines = app.screen.lines
            #expect(model.scroll.topLine != before)
            #expect(lines[0].contains("from \(model.scroll.topLine ?? -1)"), "\(lines)")
            #expect(lines[1].contains("line \(model.scroll.topLine ?? -1)"), "\(lines)")
        }
    }

    @Test("A line the app asks for as the place changes is the one shown")
    func appRequestDuringAReport() {
        let model = ScrollTestModel(lineCount: 60)
        let app = TestApp(width: 30, height: 6) {
            TextEditor(text: Binding(get: { model.text }, set: { model.text = $0 }))
                .textEditorScrollPosition(Binding(get: { model.scroll }, set: { model.scroll = $0 }))
                .onChange(of: model.scroll.topLine) { _, line in
                    if let line, line > 0, line < 40 { model.scroll.scrollTo(line: 40) }
                }
        }
        app.press(.tab)
        app.press(.pageDown)
        app.press(.pageDown)
        #expect(app.screen.lines.first?.contains("line 40") == true, "\(app.screen)")
        #expect(model.scroll.topLine == 40)
    }

    @Test("Allows bringing a line in the final screenful to the top row when allowsOverscroll is true")
    func overscrollBringsLastScreenfulLineToTop() {
        for wraps in [true, false] {
            let model = ScrollTestModel(lineCount: 20)
            let app = TestApp(width: 30, height: 6) {
                TextEditor(
                    text: Binding(get: { model.text }, set: { model.text = $0 })
                )
                .textEditorWrapsLines(wraps)
                .textEditorScrollPosition(Binding(get: { model.scroll }, set: { model.scroll = $0 }))
            }

            _ = app.screen

            // Without overscroll, scrolling to line 18 clamps to the last full screenful (line 14).
            model.scroll.scrollTo(line: 18, allowsOverscroll: false)
            _ = app.screen
            #expect(model.scroll.topLine == 14, "wraps=\(wraps)")

            // With overscroll, line 18 sits at row 0.
            model.scroll.scrollTo(line: 18, allowsOverscroll: true)
            let overscrolled = app.screen.text
            #expect(
                overscrolled.split(separator: "\n").first?.contains("line 18") == true,
                "wraps=\(wraps):\n\(overscrolled)"
            )
            #expect(model.scroll.topLine == 18, "wraps=\(wraps)")

            // Calling scrollTo with the same line again after moving away still works.
            model.scroll.scrollTo(line: 2)
            _ = app.screen
            #expect(model.scroll.topLine == 2, "wraps=\(wraps)")
            model.scroll.scrollTo(line: 18, allowsOverscroll: true)
            _ = app.screen
            #expect(model.scroll.topLine == 18, "wraps=\(wraps)")
        }
    }
}
