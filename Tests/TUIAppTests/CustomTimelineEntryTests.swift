//  🖥️ TUI — A Terminal UI framework for Swift
//  CustomTimelineEntryTests.swift
//
//  A timeline on a schedule of the app's own that counts from the date it is
//  asked from (`Tools/SwiftUIProbes/Custom timeline entries/custom.swift`). It
//  was asked at every draw, so it started again at each: one of 0, 1 and 3 s
//  updated once a second for good and never reached its third entry.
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
@Suite("A timeline walks the entries of an app's own schedule")
struct CustomTimelineEntryTests {
    private struct Countdown: TimelineSchedule {
        var offsets: [TimeInterval]
        var pace: @Sendable (TimeInterval) -> TimeInterval = { $0 }

        func entries(from startDate: Date, mode: TimelineScheduleMode) -> [Date] {
            offsets.map { startDate.addingTimeInterval(pace($0)) }
        }
    }

    /// Sixty a second without end, counting how many are read.
    private struct Endless: TimelineSchedule {
        final class Count { var read = 0 }
        let count: Count

        func entries(from startDate: Date, mode: TimelineScheduleMode) -> some Sequence<Date> {
            (0...).lazy.map { index in
                count.read += 1
                return startDate.addingTimeInterval(Double(index) / 60)
            }
        }
    }

    /// One timeline on `schedule`, and the frames drawn of it.
    @MainActor
    private final class Stage<Schedule: TimelineSchedule> {
        let base = Date(timeIntervalSinceReferenceDate: 800_000_000)
        private let tui = TUIContext()
        private let scheduler = AnimationScheduler()
        private let context: RenderContext
        var schedule: Schedule
        /// The date the content was last handed, as an offset from ``base``.
        private(set) var seen: TimeInterval?

        init(_ schedule: Schedule) {
            self.schedule = schedule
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
            let view = TimelineView(schedule) { [self] timeline in note(timeline) }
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

    @Test("Each entry comes when it is due, however often the timeline is drawn, and after the last nothing does")
    func walks() {
        let stage = Stage(Countdown(offsets: [0, 1, 3]))
        #expect([0, 0.5, 1, 2, 3, 9].map { stage.frame(at: $0) } == [0, 0, 1, 1, 3, 3])
    }

    @Test("It counts from when the timeline appeared")
    func countsFromItsStart() {
        let stage = Stage(Countdown(offsets: [0, 1, 3]))
        #expect([5, 5.5, 6, 8].map { stage.frame(at: $0) } == [5, 5, 6, 8])
    }

    @Test("A schedule with other values starts at once, and one with the same goes on")
    func otherValues() {
        let stage = Stage(Countdown(offsets: [0, 1, 3]))
        stage.frame(at: 0)
        stage.schedule = Countdown(offsets: [0, 1, 3])
        #expect(stage.frame(at: 0.5) == 0)
        stage.schedule = Countdown(offsets: [0, 10])
        #expect(stage.frame(at: 0.75) == 0.75)
        #expect(stage.frame(at: 10.75) == 10.75)
    }

    @Test("An endless schedule is read an entry at a time")
    func endless() {
        let count = Endless.Count()
        let stage = Stage(Endless(count: count))
        for tick in 0..<120 { stage.frame(at: Double(tick) / 60 + 0.001) }
        #expect(count.read <= 121, "\(count.read) entries read")
    }
}
