//  🖥️ TUI — A Terminal UI framework for Swift
//  LazyStackOffViewportDemandTests.swift
//
//  Off-viewport margin rows and off-band focus rows rendered by a LazyVStack
//  must not fire lifecycle hooks, schedule TimelineView wakes, or keep
//  triggerless PhaseAnimators spinning when scrolled outside the viewport.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUICore
import TUIEffects
@testable import TUIFoundation
@testable import TUITesting
@testable import TUITestSupport

@MainActor
private final class AppearanceLog {
    var appears = 0
    var disappears = 0
}

@MainActor
@Suite("LazyVStack off-viewport demand isolation")
struct LazyStackOffViewportDemandTests {
    @Test("Off-viewport margin and beyond-margin rows with TimelineView never schedule wakes")
    func offViewportMarginTimelineDoesNotWake() {
        let marginLog = AppearanceLog()
        let beyondLog = AppearanceLog()
        let app = TestApp(width: 40, height: 10) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: "block 0").frame(height: 6)
                    Text(verbatim: "block 1").frame(height: 4)
                    TimelineView(.animation(minimumInterval: 0.05)) { context in
                        Text(verbatim: "tick \(Int(context.date.timeIntervalSinceReferenceDate))")
                    }
                    .frame(height: 4)
                    .onAppear { marginLog.appears += 1 }
                    .onDisappear { marginLog.disappears += 1 }
                    TimelineView(.animation(minimumInterval: 0.05)) { context in
                        Text(verbatim: "beyond \(Int(context.date.timeIntervalSinceReferenceDate))")
                    }
                    .frame(height: 4)
                    .onAppear { beyondLog.appears += 1 }
                }
            }
        }
        // Row 2 starts at y = 10 == viewport 10: the 1-row prefetch margin materialises its
        // lifecycle without scheduling wakes, while row 3 beyond the margin stays unmounted.
        _ = app.screen
        #expect(marginLog.appears == 1, "1-row prefetch margin fires onAppear per LazyVStack semantics")
        #expect(beyondLog.appears == 0, "rows past the 1-row margin stay unmounted")
        #expect(app.headless.nextWake(after: 0) == nil, "margin TimelineView must not schedule wakes")

        // Scroll down until row 2 enters the viewport.
        app.scroll(.down, by: 4)
        #expect(app.headless.nextWake(after: app.headless.lastFrameNanos) != nil, "visible TimelineView must schedule wakes")

        // Scroll back to the top so row 2 leaves the viewport again.
        app.scroll(.up, by: 4)
        #expect(app.headless.nextWake(after: app.headless.lastFrameNanos) == nil, "margin TimelineView must stop waking once scrolled off")
    }

    @Test("Off-viewport PhaseAnimator stops cycling even if its row stays focused off-screen")
    func offViewportFocusedPhaseAnimatorStops() {
        let app = TestApp(width: 40, height: 10) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Button("Top Button") {}
                        .frame(height: 6)
                    Text(verbatim: "Spacer Block")
                        .frame(height: 10)
                    HStack(spacing: 1) {
                        Button("Focused Row Button") {}
                        PhaseAnimator([0, 4, 8]) { offset in
                            Text(verbatim: "●").offset(x: offset)
                        } animation: { _ in
                            .easeInOut(duration: 0.3)
                        }
                    }
                    .frame(height: 2)
                }
            }
        }
        _ = app.screen
        // Move focus down into row 2 so the ScrollView brings it into view and PhaseAnimator starts.
        app.press(.tab)
        app.advance(by: .milliseconds(50))
        #expect(app.screen.contains("●"))
        #expect(app.headless.nextWake(after: app.headless.lastFrameNanos) != nil)

        // Scroll back to the top with the mouse wheel while focus remains on row 2 off-screen.
        app.scroll(.up, by: 20)
        app.advance(by: .seconds(1))
        #expect(!app.screen.contains("●"))
        #expect(
            app.headless.nextWake(after: app.headless.lastFrameNanos) == nil,
            "off-viewport focused row's PhaseAnimator must not keep waking")
        #expect(
            !app.headless.animations.hasLiveAnimations(at: app.headless.lastFrameNanos),
            "off-viewport PhaseAnimator must not keep live animations running")
    }

    @Test("Off-viewport bottom focus-entry stop with TimelineView does not schedule wakes")
    func edgeFocusEntryProbeTimelineDoesNotWake() {
        let app = TestApp(width: 40, height: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Button("Outside") {}
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: "top").frame(height: 15)
                        HStack {
                            Button("Bottom") {}
                            TimelineView(.animation(minimumInterval: 0.05)) { context in
                                Text(verbatim: "\(context.date.timeIntervalSinceReferenceDate)")
                            }
                        }
                    }
                }
            }
        }
        _ = app.screen
        #expect(!app.screen.contains("Bottom"))
        #expect(
            app.headless.nextWake(after: app.headless.lastFrameNanos) == nil,
            "focus-entry probe of off-viewport TimelineView must not leak wakes")
    }
}
