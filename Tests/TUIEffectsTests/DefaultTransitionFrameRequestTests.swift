//  🖥️ TUI — A Terminal UI framework for Swift
//  DefaultTransitionFrameRequestTests.swift
//
//  A view an `if` fades in asks the run loop for the frames of its fade: its
//  clock is the `if`'s own, in no store the loop asked, so one that arrived
//  with nothing beside it moving was drawn once, at nothing, and stayed so
//  until a key or the pointer drew another frame. Driven through the run
//  loop, drawing only the frames it asks for (`DefaultTransitionTests` steps
//  its frames by hand).
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

@testable import TUIAppTestSupport
import TUITesting

/// What the page reads, written by the test.
@Observable
@MainActor
private final class Model {
    var isSaved = false
    var isCovered = false
}

/// A page with a note laid over it once it is saved, and nothing else that
/// moves; covered, it shows neither.
private struct SavedPage: View {
    let model: Model

    var body: some View {
        if model.isCovered {
            Text(verbatim: "Cover")
        } else {
            Text(verbatim: "A longer page").overlay { if model.isSaved { Text(verbatim: "Saved") } }
        }
    }
}

@MainActor
@Suite("A view an if fades in asks for the frames of its fade")
struct DefaultTransitionFrameRequestTests {
    /// The instant of the frame a change asks for, soon after the first.
    private static let changeNanos: Int64 = 1_000_000

    /// A page drawn for the first time, at `nanos`.
    private func page(_ model: Model, atNanos nanos: Int64 = 0) -> TestApp {
        let app = TestApp(width: 24, height: 4) { SavedPage(model: model) }
        app.frame(atNanos: nanos)
        return app
    }

    @Test("The note reaches full strength on the frames the loop asks for, and then it asks for no more")
    func arrivalAsksForItsFrames() {
        // The note as it is at rest: there from the first frame, it does not arrive.
        let shown = Model()
        shown.isSaved = true
        let atRest = page(shown).screen

        let model = Model()
        let app = page(model)
        withAnimation(.linear(duration: 0.3)) { model.isSaved = true }
        // The frame the change asks for, and after it only those a frame asks for.
        var now = Self.changeNanos
        app.frame(atNanos: now)
        var asked = 0
        while let wake = app.nextWake(after: now), asked < 60 {
            app.frame(atNanos: wake)
            now = wake
            asked += 1
        }
        #expect(asked >= 5, "about nine frames for a third of a second: \(asked)")
        #expect(app.screen == atRest, "\(app.screen.text)")
        #expect(app.nextWake(after: now) == nil, "arrived, the page is still")
    }

    @Test("A note that goes with its page part of the way in asks for nothing more")
    func removedArrivalAsksForNothing() throws {
        let model = Model()
        let app = page(model)
        withAnimation(.linear(duration: 0.3)) { model.isSaved = true }
        app.frame(atNanos: Self.changeNanos)
        let wake = try #require(app.nextWake(after: Self.changeNanos), "the arriving note asks for its next frame")
        // Not animated: the page and its note go at once.
        model.isCovered = true
        app.frame(atNanos: wake)
        #expect(app.screen.contains("Cover"), "\(app.screen.text)")
        #expect(app.nextWake(after: wake) == nil, "the note's record is of an `if` that has gone")
    }
}
