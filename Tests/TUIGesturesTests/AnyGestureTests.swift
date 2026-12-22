//  🖥️ TUI — A Terminal UI framework for Swift
//  AnyGestureTests.swift
//
//  `AnyGesture` and an optional gesture: each is recognized as the gesture it
//  holds, and an absent one as nothing.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUIGestures
@testable import TUITestSupport

@MainActor
@Suite("AnyGesture and optional gestures")
struct AnyGestureTests {

    @Test("AnyGesture is recognized as the gesture it erases, and starts afresh when that changes type")
    func anyGesture() {
        let log = GestureRecord()
        let harness = InputChainHarness()
        var double = false
        let view = {
            gestureTestBox(
                (double
                    ? AnyGesture(TapGesture(count: 2).map { "double" })
                    : AnyGesture(SpatialTapGesture().map { "single at \(Int($0.location.x))" }))
                    .onEnded { log($0) })
        }
        harness.frame(view())
        harness.click(2, 1, view)
        #expect(log.entries == ["single at 2"])
        double = true
        harness.now = 1_000 * gestureMillisecond
        harness.frame(view())
        harness.click(2, 1, view)
        #expect(log.entries == ["single at 2"], "one click of a double tap is not a tap")
        harness.click(2, 1, view)
        #expect(log.entries == ["single at 2", "double"])
    }

    @Test("An optional gesture is recognized when present, and recognizes nothing when nil")
    func optionalGesture() {
        let log = GestureRecord()
        let harness = InputChainHarness()
        var enabled = true
        let view = { gestureTestBox(enabled ? TapGesture().onEnded { log("tap") } : nil) }
        harness.frame(view())
        harness.click(1, 1, view)
        #expect(log.entries == ["tap"])
        enabled = false
        harness.now = 1_000 * gestureMillisecond
        harness.frame(view())
        harness.click(1, 1, view)
        #expect(log.entries == ["tap"])
    }
}
