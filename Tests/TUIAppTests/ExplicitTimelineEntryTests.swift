//  🖥️ TUI — A Terminal UI framework for Swift
//  ExplicitTimelineEntryTests.swift
//
//  A `TimelineView(.explicit(dates))` is woken at each date, and its content
//  must then be handed that date. An explicit schedule answers every date it
//  has wherever it is asked from, and the timeline took the first of them for
//  its entry at every render: woken at the second date and the third, it went
//  on showing the first.
//
//  Where a timeline starts among dates that are partly behind it is SwiftUI's
//  first evaluation, measured with the view hosted in no window:
//  `Tools/SwiftUIProbes/Explicit timeline entries/explicit.swift`.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing
import TUICore

@testable import TUIApp
@testable import TUIFoundation
@testable import TUITestSupport

@MainActor
@Suite("An explicit timeline moves through its dates")
struct ExplicitTimelineEntryTests {
    /// One timeline over dates offset from `base`, and the frames drawn of it.
    @MainActor
    private final class Stage {
        let base = Date(timeIntervalSinceReferenceDate: 800_000_000)
        private let tui = TUIContext()
        private let scheduler = AnimationScheduler()
        private let context: RenderContext
        /// The schedule's dates, as offsets from ``base``.
        var offsets: [TimeInterval]
        /// The date the content was last handed, as an offset from ``base``.
        private(set) var seen: TimeInterval?

        init(_ offsets: [TimeInterval]) {
            self.offsets = offsets
            var environment = EnvironmentValues()
            environment.focusManager = FocusManager()
            environment.applyRuntimeServices(from: tui)
            environment.terminalWidth = 40
            environment.animationScheduler = scheduler
            context = RenderContext(
                availableWidth: 40, availableHeight: 4, environment: environment, tuiContext: tui)
        }

        private func note(_ timeline: TimelineViewDefaultContext) -> Text {
            seen = timeline.date.timeIntervalSince(base)
            return Text("tick")
        }

        /// Draws a frame whose date is `offset` from ``base``, fenced as the
        /// loop fences one, and answers the date the content was handed.
        @discardableResult
        func frame(at offset: TimeInterval) -> TimeInterval? {
            let dates = offsets.map { base.addingTimeInterval($0) }
            let view = TimelineView(.explicit(dates)) { [self] timeline in note(timeline) }
            tui.mouseEventDispatcher.beginRenderPass()
            tui.stateStorage.beginRenderPass()
            tui.renderCache.beginRenderPass()
            tui.renderCache.frameDate = base.addingTimeInterval(offset)
            context.environment.focusManager?.beginRenderPass()
            scheduler.beginFrame()
            seen = nil
            _ = renderToBuffer(view, context: context)
            scheduler.endFrame()
            tui.stateStorage.endRenderPass()
            context.environment.focusManager?.endRenderPass()
            return seen
        }
    }

    @Test("Each date that arrives while the timeline is up becomes its entry")
    func movesToEachDateAsItArrives() {
        let stage = Stage([0, 10, 20])
        #expect(stage.frame(at: 0) == 0)
        #expect(stage.frame(at: 5) == 0)
        #expect(stage.frame(at: 10) == 10, "woken at the second date and still showing the first")
        #expect(stage.frame(at: 15) == 10)
        #expect(stage.frame(at: 20) == 20)
        #expect(stage.frame(at: 60) == 20, "the last date stays once it is behind")
    }

    @Test("A timeline up before its first date moves on from it as the later ones arrive")
    func movesOnFromADateAhead() {
        let stage = Stage([1, 2, 3])
        #expect(stage.frame(at: 0) == 1)
        #expect(stage.frame(at: 1) == 1)
        #expect(stage.frame(at: 2.5) == 2)
        #expect(stage.frame(at: 3) == 3)
    }

    @Test("Several dates gone by between two frames leave the latest of them")
    func skipsToTheLatestDateArrived() {
        let stage = Stage([0, 10, 20, 30])
        #expect(stage.frame(at: 0) == 0)
        #expect(stage.frame(at: 25) == 20)
    }

    @Test("A timeline that appears part-way through its dates starts on the latest one passed")
    func startsOnTheLatestDatePassed() {
        #expect(Stage([-2, -1, 1.5]).frame(at: 0) == -1)
        #expect(Stage([-2, 1, 2]).frame(at: 0) == -2)
        #expect(Stage([-1, 1.5]).frame(at: 0) == -1)
        let stage = Stage([-2, -1, 1.5])
        stage.frame(at: 0)
        #expect(stage.frame(at: 1.5) == 1.5)
    }

    @Test("Dates all behind a timeline when it appears never move it")
    func datesBehindItNeverMoveIt() {
        // SwiftUI's first evaluation: the last but one of three, the first of two.
        let three = Stage([-3, -2, -1])
        #expect(three.frame(at: 0) == -2)
        #expect(three.frame(at: 50) == -2)
        let two = Stage([-600, -300])
        #expect(two.frame(at: 0) == -600)
        #expect(two.frame(at: 50) == -600)
    }

    @Test("New dates that do not hold the entry shown are resolved afresh")
    func otherDatesStartAgain() {
        let stage = Stage([0, 10, 20])
        #expect(stage.frame(at: 12) == 10)
        stage.offsets = [100, 110]
        #expect(stage.frame(at: 12) == 100)
        #expect(stage.frame(at: 110) == 110)
    }
}
