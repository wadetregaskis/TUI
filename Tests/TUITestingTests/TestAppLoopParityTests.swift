//  🖥️ TUI — A Terminal UI framework for Swift
//  TestAppLoopParityTests.swift
//
//  Where a `TestApp` does what a running app's loop does around an event or a
//  frame, and its reads and waits what the rest of its API does (hunt LOOP2-7,
//  LOOP2-8, TOOLS-13).
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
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
@Observable
private final class Model {
    var value = 0
}

/// Copies the model's value whenever it changes.
private struct ValueCopier: View {
    let model: Model
    @Environment(\.copyToClipboard) private var copyToClipboard

    var body: some View {
        Text("Value: \(model.value)")
            .onChange(of: model.value) { _, new in copyToClipboard("\(new)") }
    }
}

/// A plain class, which asks for no frame when it changes.
@MainActor
private final class Count {
    var value = 0
}

/// Counts the releases of `x` round its focused button, and takes none.
private struct ReleaseCounter: View {
    let count: Count

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Releases: \(count.value)")
            Button("Go") {}
        }
        .onKeyPress("x", phases: .up) { _ in
            count.value += 1
            return .ignored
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

    @Test("A key nothing takes, which asks for no frame, draws none, as in a running app")
    func untakenKeyDrawsNothing() {
        let count = Count()
        let app = TestApp(width: 20, height: 3) { ReleaseCounter(count: count) }
        #expect(app.screen.contains("Releases: 0"))
        // A release rings no bell, and the handler declined it and wrote only
        // a plain property: a running app draws nothing for it.
        #expect(!app.press(KeyEvent(key: .character("x"), phase: .release)))
        #expect(count.value == 1, "the handler heard it")
        #expect(app.screen.contains("Releases: 0"), "drawn as no running app draws it: \(app.screen)")
    }

    @Test("Nor does a click or a turn of the wheel that nothing takes")
    func untakenMouseDrawsNothing() throws {
        let count = Count()
        let app = TestApp(width: 20, height: 3) {
            Text("Events: \(count.value)").onMouseEvent { _ in
                count.value += 1
                return false
            }
        }
        // The first click of all draws: the app has gone from the keyboard to
        // the pointer. The right button: the page holds the left one's press,
        // which may start a selection.
        try app.click("Events", button: .right)
        app.advance(by: .seconds(1))
        let (drawn, clicks) = (app.screen.lines, count.value)
        try app.click("Events", button: .right)
        #expect(count.value > clicks, "the handler heard it")
        #expect(app.screen.lines == drawn, "\(app.screen)")
        try app.scroll(.down, over: "Events")
        #expect(app.screen.lines == drawn, "\(app.screen)")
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

    @Test("Whether the app asked to quit is read after its first frame, as every other read is")
    func quitReadDrawsFirst() {
        let app = TestApp(width: 20, height: 3) {
            Text("Bye").onAppear { DismissAction()() }
        }
        #expect(app.hasRequestedQuit)
    }

    @Test("The clipboard is read after the frames the app asked for, as the screen is")
    func clipboardReadDrawsAskedFrames() {
        let model = Model()
        let app = TestApp(width: 20, height: 3) { ValueCopier(model: model) }
        #expect(app.clipboard == nil)
        model.value = 1
        #expect(app.clipboard == "1")
    }

    @Test("A wait whose task is cancelled throws at once, rather than spinning until its timeout")
    func waitThrowsWhenCancelled() async {
        let app = TestApp(width: 20, height: 3) { Text("Here") }
        let wait = Task { try await app.wait(for: "never", timeout: .seconds(5)) }
        wait.cancel()
        let result = await wait.result
        #expect(throws: CancellationError.self) { try result.get() }
    }
}
