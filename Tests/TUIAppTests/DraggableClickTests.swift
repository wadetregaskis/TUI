//  🖥️ TUI — A Terminal UI framework for Swift
//  DraggableClickTests.swift
//
//  What a view that can be dragged leaves to the views in and behind it: a
//  click, and the hover.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIDragAndDrop
@testable import TUIFoundation
@testable import TUIGestures
@testable import TUITestSupport

private final class Tally: @unchecked Sendable {
    var clicked = 0
}

@MainActor
@Suite("A click on a draggable view")
struct DraggableClickTests {
    @Test("A tap on a draggable view fires, and a drag does not fire it", arguments: [true, false])
    func tapOnDraggable(tapInside: Bool) {
        let log = GestureRecord()
        let harness = InputChainHarness()
        let build = {
            Group {
                if tapInside {
                    Text("Card").onTapGesture { log("tap") }.draggable("card")
                } else {
                    Text("Card").draggable("card").onTapGesture { log("tap") }
                }
            }
            .frame(width: 40, height: 12, alignment: .topLeading)
        }
        harness.frame(build())
        harness.click(1, 0, build)
        #expect(log.entries == ["tap"])
        harness.pointer([(.pressed, 1, 0), (.dragged, 6, 2), (.dragged, 9, 3)], build)
        #expect(harness.tui.dragAndDropSession.active != nil, "a drag still starts")
        harness.pointer([(.released, 9, 3)], build)
        #expect(log.entries == ["tap"], "\(log.entries)")
        // Dropped on nothing, the card flies home, and is drawn blank till then.
        let session = harness.tui.dragAndDropSession
        _ = session.driveReturnFlight(nowNanos: 0)
        _ = session.driveReturnFlight(nowNanos: 60_000_000_000)
        #expect(session.returnFlight == nil)
        harness.frame(build())
        harness.click(1, 0, build)
        #expect(log.entries == ["tap", "tap"], "and a click after it taps again")
    }

    @Test("A click on a draggable view that only watches for hover reaches what is behind it")
    func clickPassesAHover() {
        let tally = Tally()
        let harness = InputChainHarness()
        let build = {
            Button {
                tally.clicked += 1
            } label: {
                Text("Row").onHover { _ in }.draggable("row")
            }
            .buttonStyle(.plain)
            .frame(width: 40, height: 12, alignment: .topLeading)
        }
        harness.frame(build())
        harness.click(1, 0, build)
        #expect(tally.clicked == 1)
    }

    @Test("A button in a draggable view with a tap around it takes its own clicks")
    func buttonInside() {
        let log = GestureRecord()
        let harness = InputChainHarness()
        let build = {
            Button("Open") { log("button") }.buttonStyle(.plain).draggable("card").onTapGesture { log("tap") }
                .frame(width: 40, height: 12, alignment: .topLeading)
        }
        harness.frame(build())
        harness.click(1, 0, build)
        #expect(log.entries == ["button"], "\(log.entries)")
        harness.pointer([(.pressed, 1, 0), (.dragged, 6, 2), (.dragged, 9, 3)], build)
        #expect(harness.tui.dragAndDropSession.active != nil, "and the view can be dragged by it")
        harness.pointer([(.released, 9, 3)], build)
        #expect(log.entries == ["button"], "\(log.entries)")
    }

    @Test("Inside a draggable view the hover goes from one view to the next, as the pointer does")
    func hoverMovesAlong() {
        let log = GestureRecord()
        let harness = InputChainHarness()
        let build = {
            HStack(spacing: 2) {
                Text("One").onHover { log("one \($0)") }
                Text("Two").onHover { log("two \($0)") }
            }
            .draggable("card")
            .frame(width: 40, height: 12, alignment: .topLeading)
        }
        harness.frame(build())
        harness.hover([(1, 0), (2, 0), (6, 0), (4, 0), (5, 0), (20, 5)], build)
        #expect(
            log.entries == ["one true", "one false", "two true", "two false", "two true", "two false"],
            "\(log.entries)")
    }
}
