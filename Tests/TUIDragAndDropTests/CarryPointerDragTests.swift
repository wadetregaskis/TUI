//  🖥️ TUI — A Terminal UI framework for Swift
//  CarryPointerDragTests.swift
//
//  A pointer drag begun while the keyboard carries one: the carry is put back
//  first, as Escape would put it back, and the pointer's drag is a drag of its
//  own, so neither is left half-ended.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIDragAndDrop
@testable import TUIFoundation
@testable import TUITestSupport

private final class Log: @unchecked Sendable {
    var targeted: [Bool] = []
    var dropped: [String] = []
}

private let pickUp = KeyEvent(key: .character("r"), ctrl: true)

@MainActor
@Suite("A pointer drag begun during a carry")
struct CarryPointerDragTests {
    /// A chip, a drop zone, and two empty lines below them.
    private func board(_ log: Log) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("CHIP").draggable("seed")
            Text("ZONE====").dropDestination(for: String.self) { values, _ in
                log.dropped += values
                return true
            } isTargeted: { log.targeted.append($0) }
            Text(" ")
            Text(" ")
        }
    }

    /// Hunt H-34b: `begin` replaced the carried drag with the pointer's without
    /// ending it. The carry stayed set, so the next frame pulled the pointer's
    /// drag back to the carry's stop, the zone the carry was at never heard it
    /// leave, and the carry's keys went on answering for a drag the pointer
    /// held.
    @Test("The carry is put back, its zone hears it leave, and the pointer's drag follows the pointer")
    func pointerDragPutsTheCarryBack() {
        let log = Log()
        let harness = InputChainHarness(width: 20, height: 6)
        let session = harness.tui.dragAndDropSession
        harness.play([pickUp, KeyEvent(key: .tab)]) { board(log) }
        #expect(session.carry != nil, "carried to the zone")
        #expect(log.targeted == [true])

        harness.mouse(MouseEvent(button: .left, phase: .pressed, x: 1, y: 0))
        harness.frame(board(log))
        harness.mouse(MouseEvent(button: .left, phase: .dragged, x: 2, y: 3))
        #expect(session.carry == nil, "the carry is put back, as Escape puts it back")
        #expect(log.targeted == [true, false], "and the zone it was at hears it leave")
        #expect(session.returnFlight != nil, "its picture goes home")
        #expect(session.active != nil, "the pointer's drag is under way")
        harness.frame(board(log))
        let cursor = session.active.map { [$0.cursorX, $0.cursorY] }
        #expect(cursor == [2, 3], "at the pointer, not pulled back to the carry's stop")

        harness.mouse(MouseEvent(button: .left, phase: .dragged, x: 2, y: 1))
        harness.frame(board(log))
        harness.mouse(MouseEvent(button: .left, phase: .released, x: 2, y: 1))
        harness.frame(board(log))
        #expect(log.dropped == ["seed"], "the pointer's drag drops once, where it was let go")
        #expect(log.targeted == [true, false, true, false])
        #expect(session.active == nil)
    }
}
