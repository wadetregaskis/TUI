//  🖥️ TUI — A Terminal UI framework for Swift
//  TestAppLoopParityTests.swift
//
//  Where a `TestApp` does what a running app's loop does around an event or a
//  frame, and its reads and waits what the rest of its API does (hunt LOOP2-7,
//  LOOP2-8, TOOLS-13).
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing
import TUITesting

/// Thirty rows in a scroll view, whose `j` posts a Down arrow, as a gamepad's
/// button might: the arrow reaches the scroll view after the frame.
private struct PostingScroller: View {
    @Environment(\.postKeyEvent) private var postKeyEvent

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(0..<30, id: \.self) { Text("row \($0)") }
            }
        }
        .onKeyPress("j") {
            postKeyEvent(KeyEvent(key: .down))
            return .handled
        }
    }
}

@MainActor
@Suite("TestApp: what a running app's loop does around an event and a frame")
struct TestAppLoopParityTests {
    @Test("A key posted to be pressed after the frame is drawn, by the frame it asks for")
    func keyOwedAfterAFrameIsDrawn() {
        let app = TestApp(width: 20, height: 6) { PostingScroller() }
        #expect(app.screen.lines.first?.hasPrefix("row 0") == true, "\(app.screen)")
        app.press(.character("j"))
        // The Down arrow scrolled the view after the frame `j` drew, through a
        // handler's own property, which asks for no frame of itself.
        #expect(app.screen.lines.first?.hasPrefix("row 1") == true, "\(app.screen)")
    }

    @Test("A key sends the pointer's tooltip away, as in a running app")
    func keySendsThePointerTooltipAway() throws {
        let app = TestApp(width: 40, height: 6) {
            Text("Hover me").help("Some help")
        }
        try app.hover(over: "Hover me")
        app.advance(by: .seconds(3))
        #expect(app.screen.contains("Some help"), "\(app.screen)")
        app.press(.character("x"))
        #expect(!app.screen.contains("Some help"), "\(app.screen)")
    }

    @Test("A top-level dismissal, which no window's replaces, asks the app to quit")
    func topLevelDismissalQuits() {
        let app = TestApp(width: 20, height: 3) {
            Button("Leave") { DismissAction()() }
        }
        #expect(!app.hasRequestedQuit)
        app.press(.space)
        #expect(app.hasRequestedQuit)
    }
}
