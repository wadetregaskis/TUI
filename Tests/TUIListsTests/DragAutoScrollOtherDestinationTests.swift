//  🖥️ TUI — A Terminal UI framework for Swift
//  DragAutoScrollOtherDestinationTests.swift
//
//  A scrollable the drag has left for another destination stops scrolling,
//  however far past its edge the pointer now is (hunt DND-7).
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUICore
@testable import TUIDragAndDrop
@testable import TUIFoundation
@testable import TUILists
@testable import TUITestSupport

@MainActor
@Suite("Drag auto-scroll over another destination")
struct DragAutoScrollOtherDestinationTests {
    private struct Track: Sendable {
        let name: String
    }

    /// Two overflowing lists stacked in one column, each taking a `Track`.
    @MainActor
    private final class Fixture {
        let tui = TUIContext()
        var env = EnvironmentValues()

        init() {
            env.focusManager = FocusManager()
            env.applyRuntimeServices(from: tui)
            tui.mouseEventDispatcher.setActiveSupport(.full)
            tui.dragAndDropSession.dispatcher = tui.mouseEventDispatcher
        }

        var dispatcher: MouseEventDispatcher { tui.mouseEventDispatcher }
        var session: DragAndDropSession { tui.dragAndDropSession }

        func list(_ prefix: String) -> some View {
            List(selection: .constant(String?.none)) {
                ForEach((0..<30).map { "\(prefix)\($0)" }, id: \.self) { Text($0) }
                    .dropDestination(for: Track.self) { _, _ in }
            }
            .frame(width: 20, height: 9)
        }

        func render() {
            dispatcher.beginRenderPass()
            session.beginFrame()
            let stack = VStack(spacing: 0) {
                list("a")
                list("b")
            }
            var context = RenderContext(
                availableWidth: 20, availableHeight: 18, environment: env, tuiContext: tui)
            context.hasExplicitHeight = true
            let buffer = renderToBuffer(stack, context: context)
            dispatcher.setRegions(buffer.hitTestRegions)
        }

        /// The upper list's zone: registered first, as it is drawn first.
        var upper: (any ScrollableOffsetState)? { session.autoScrollZones.first?.vertical }

        func drag(toY y: Int) {
            dispatcher.dispatch(MouseEvent(button: .left, phase: .dragged, x: 2, y: y))
            session.dragMoved()
        }

        /// Drives the auto-scroll for `seconds` of 1/20 s steps, past the delay.
        func drive(from start: Int, seconds: Int) {
            for step in start..<(start + seconds * 20) {
                session.driveAutoScroll(nowNanos: UInt64(step) &* 50_000_000)
                render()
            }
        }
    }

    @Test("The upper list holds still while the pointer is in the lower one's middle")
    func upperListHoldsStill() {
        let fixture = Fixture()
        fixture.render()
        #expect(fixture.session.autoScrollZones.count == 2, "both lists registered a zone")
        fixture.dispatcher.dispatch(MouseEvent(button: .left, phase: .pressed, x: 2, y: 3))
        fixture.session.begin(payload: Track(name: "a3"), preview: FrameBuffer(text: "x"))
        // Into the lower list's middle, past the upper one's bottom edge.
        fixture.drag(toY: 13)
        fixture.render()
        fixture.drive(from: 0, seconds: 3)
        #expect(fixture.upper?.hasContentAbove == false, "the upper list did not scroll")

        // The fixture can scroll it: back in the upper list's bottom margin it does.
        fixture.drag(toY: 7)
        fixture.render()
        fixture.drive(from: 60, seconds: 3)
        #expect(fixture.upper?.hasContentAbove == true, "the upper list scrolls at its own edge")
    }
}
