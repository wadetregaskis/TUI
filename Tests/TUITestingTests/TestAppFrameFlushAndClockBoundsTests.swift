//  🖥️ TUI — A Terminal UI framework for Swift
//  TestAppFrameFlushAndClockBoundsTests.swift
//
//  Verifies TestApp frame flushing before input/focus/resize events,
//  zero-width TestScreen.style alignment, TestClock cancellation and
//  duration saturation.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing
@testable import TUIApp
@testable import TUITesting

@MainActor
@Observable
private final class ToggleModel {
    var ready = false
    var fired = false
}

@MainActor
@Suite("TUITesting frame flushing, style alignment and clock bounds")
struct TestAppFrameFlushAndClockBoundsTests {
    @Test("Event dispatch flushes pending Observable frames before routing keys")
    func keyPressFlushesPendingObservableFrame() {
        let model = ToggleModel()
        let app = TestApp(width: 30, height: 4) {
            Button("Go") { model.fired = true }
                .disabled(!model.ready)
        }
        // First frame draws with Go disabled.
        app.press(.character("a"))
        // Enable the button outside any event and press Enter WITHOUT reading app.screen first.
        model.ready = true
        app.press(.enter)
        #expect(model.fired, "pending frame from @Observable mutation should flush before press(.enter)")
    }

    @Test("TestScreen style(at:) aligns with location(of:) after zero-width scalars")
    func zeroWidthStyleAlignment() throws {
        let app = TestApp(width: 30, height: 3) {
            HStack(spacing: 0) {
                Text(verbatim: "a\u{200B}")
                Text(verbatim: "word").foregroundStyle(.red)
            }
        }
        let loc = try #require(app.screen.location(of: "word"))
        let styleAtLoc = app.screen.style(at: loc)
        let styleOfWord = app.screen.style(of: "word")
        #expect(styleAtLoc != nil)
        #expect(styleAtLoc == styleOfWord)
        #expect(styleOfWord?.foreground != nil)
    }

    @Test("TestClock.sleep(for: .zero) throws CancellationError when task is already cancelled")
    func testClockCancelledZeroSleepThrows() async {
        let clock = TestClock()
        let task = Task {
            try await clock.sleep(for: .zero)
        }
        task.cancel()
        do {
            try await task.value
            Issue.record("Expected CancellationError when sleeping on already-cancelled task")
        } catch is CancellationError {
            // Expected.
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test("TestApp.advance(by:) saturates huge durations without negative wrap")
    func advanceSaturatesHugeDuration() {
        let app = TestApp(width: 20, height: 3) { Text("Hi") }
        app.advance(by: .seconds(Int64(10_000_000_000)))
        #expect(app.headless.lastFrameNanos > 0)
    }
}
