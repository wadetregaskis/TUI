//  🖥️ TUI — A Terminal UI framework for Swift
//  TestAppEventClockTests.swift
//
//  What an event times in a `TestApp` is timed on the test's clock, which moves
//  only with `advance(by:)`: the clipboard's line in the status bar, the scroll
//  phase. Read off the machine's clock, as both once were, what a test saw
//  depended on how long its process had been running and how fast its machine
//  was (hunt LOOP2-6).
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing
import TUITesting

/// The phases an `onScrollPhaseChange` was told, in order.
@MainActor
private final class PhaseLog {
    var phases: [ScrollPhase] = []
}

@MainActor
@Suite("TestApp: what an event times runs on the test's clock")
struct TestAppEventClockTests {
    @Test("The clipboard's line in the status bar goes once its three seconds have passed on the test's clock")
    func clipboardNoteAges() throws {
        let destination = try #require(URL(string: "https://example.com/a"))
        let app = TestApp(width: 40, height: 8) {
            Link("Docs", destination: destination).linkActivation(.copy)
        }
        // An hour into the test's clock, which is not the machine's: a line
        // stamped on the machine's clock had expired before its first frame.
        app.advance(by: .seconds(3600))
        app.press(.enter)
        #expect(app.clipboard == destination.absoluteString)
        #expect(app.screen.contains("Copied"), "\(app.screen)")
        app.advance(by: .seconds(2))
        #expect(app.screen.contains("Copied"), "still fresh: \(app.screen)")
        app.advance(by: .seconds(2))
        #expect(!app.screen.contains("Copied"), "\(app.screen)")
    }

    @Test("A scroll's phase is interacting, then idle once the test's clock has been quiet a quarter of a second")
    func scrollPhaseSettles() {
        let log = PhaseLog()
        let app = TestApp(width: 20, height: 6) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(0..<30, id: \.self) { Text("row \($0)") }
                }
            }
            .onScrollPhaseChange { _, new in log.phases.append(new) }
        }
        app.scroll(.down, at: CellPoint(x: 2, y: 2))
        #expect(log.phases.last == .interacting, "\(log.phases)")
        // No real time passes here: on the machine's clock the quiet was the
        // microseconds the frames took, and the phase stayed interacting.
        app.advance(by: .seconds(1))
        #expect(log.phases.last == .idle, "\(log.phases)")
    }
}
