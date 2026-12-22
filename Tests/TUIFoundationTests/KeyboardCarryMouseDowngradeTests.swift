//  🖥️ TUI — A Terminal UI framework for Swift
//  KeyboardCarryMouseDowngradeTests.swift
//
//  Verifies that turning off mouse reporting mid-operation does not cancel an
//  active keyboard carry (`Ctrl+R`), while pointer-driven drags still cancel
//  cleanly when mouse reporting is lost.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIDragAndDrop
@testable import TUIFoundation
@testable import TUITestSupport

@MainActor
@Suite("Keyboard carry survives lost mouse reporting")
struct KeyboardCarryMouseDowngradeTests {

    @Test("Active keyboard carry stays active when mouse reporting is turned off")
    func keyboardCarrySurvivesCancelForLostMouseReporting() {
        let dispatcher = MouseEventDispatcher()
        let session = DragAndDropSession()
        let focus = FocusManager()
        session.dispatcher = dispatcher

        let handle = HitTestRegion.HandlerID(1)
        dispatcher.setRegions([
            HitTestRegion(offsetX: 0, offsetY: 0, width: 10, height: 1, handlerID: handle, focusID: "item")
        ])

        let started = session.beginCarry(
            payload: "item",
            preview: FrameBuffer(text: "item"),
            source: nil,
            allowedOperations: [.copy],
            origin: "item",
            handle: handle,
            focusManager: focus)
        #expect(started)
        #expect(session.isKeyboardCarry)

        session.cancelForLostMouseReporting()
        #expect(session.isKeyboardCarry, "keyboard carry must not be aborted when mouse reporting drops")
        #expect(session.active != nil)
    }

    @Test("Pointer-driven drags cancel cleanly when mouse reporting turns off")
    func pointerDragCancelsWhenMouseReportingTurnsOff() {
        let dispatcher = MouseEventDispatcher()
        let session = DragAndDropSession()
        session.dispatcher = dispatcher
        session.lastAbsoluteEvent = MouseEvent(button: .left, phase: .dragged, x: 2, y: 2)
        session.begin(payload: "item", preview: FrameBuffer(text: "item"))
        #expect(session.active != nil)
        #expect(!session.isKeyboardCarry)

        session.cancelForLostMouseReporting()
        #expect(session.active == nil)
    }
}
