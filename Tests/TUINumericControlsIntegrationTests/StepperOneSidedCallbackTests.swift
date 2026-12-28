//  🖥️ TUI — A Terminal UI framework for Swift
//  StepperOneSidedCallbackTests.swift
//
//  A Stepper made from callbacks, with none for one direction: that side is
//  disabled, as SwiftUI's button is. Its key, its wheel notch, its arrow and a
//  hold on it step nothing, begin no edit and leave the app's undo manager
//  alone, and its arrow is drawn as a disabled stepper's.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUINumericControls
import TUITesting
@testable import TUITestSupport

@MainActor
@Suite("A callbacks Stepper with no callback for one direction")
struct StepperOneSidedCallbackTests {
    private final class Log {
        var ups = 0
        var downs = 0
        var edits: [Bool] = []
        /// What a page has left to step down through (``paged(_:_:)``).
        var page = 1
    }

    private enum Side { case up, down, both }

    private func makeManager() -> UndoManager {
        let manager = UndoManager()
        manager.groupsByEvent = false
        return manager
    }

    private func stepper(_ side: Side, _ log: Log) -> some View {
        Stepper(
            "x", onIncrement: side == .down ? nil : { log.ups += 1 },
            onDecrement: side == .up ? nil : { log.downs += 1 },
            onEditingChanged: { log.edits.append($0) })
    }

    /// The column of `arrow` in the frame's one line.
    private func column(of arrow: Character, in buffer: FrameBuffer) throws -> Int {
        let line = buffer.lines[0].stripped
        let index = try #require(line.firstIndex(of: arrow), "no \(arrow) in \(line)")
        return line.distance(from: line.startIndex, to: index)
    }

    /// The escape sequence that colours `arrow` in the frame's one line.
    private func ink(of arrow: Character, in buffer: FrameBuffer) throws -> String {
        let line = buffer.lines[0]
        let match = try #require(
            line.range(of: "\u{1B}\\[[0-9;]*m\(arrow)", options: .regularExpression), "no coloured \(arrow)")
        return String(line[match].dropLast())
    }

    @Test(
        "The keys of the side with no callback step nothing, begin no edit and record no undo step",
        arguments: [
            [KeyEvent(key: .left), KeyEvent(key: .character("-")), KeyEvent(key: .left, shift: true)],
            [KeyEvent(key: .right), KeyEvent(key: .character("+")), KeyEvent(key: .right, shift: true)],
        ])
    func keys(_ events: [KeyEvent]) {
        let (manager, log) = (makeManager(), Log())
        let harness = InputChainHarness(undoManager: manager)
        let side: Side = events[0].key == .left ? .up : .down
        let consumed = harness.play(events) { stepper(side, log) }
        #expect(consumed == [true, true, true], "the keys stay the stepper's")
        #expect(log.ups == 0 && log.downs == 0)
        #expect(log.edits.isEmpty, "\(log.edits)")
        #expect(!manager.canUndo)

        // The other side still steps, and that is an edit.
        harness.play([KeyEvent(key: side == .up ? .right : .left)]) { stepper(side, log) }
        #expect(log.ups + log.downs == 1)
        #expect(log.edits == [true])
        #expect(!manager.canUndo, "a callback's step is the app's to record")
    }

    @Test("A wheel notch towards the side with no callback is no edit; the other way steps")
    func wheel() throws {
        let (manager, log) = (makeManager(), Log())
        let harness = InputChainHarness(undoManager: manager)
        let column = try column(of: "◀", in: harness.frame(stepper(.up, log)))
        // Wheel up is towards smaller.
        harness.mouse(MouseEvent(button: .scrollUp, phase: .scrolled, x: column, y: 0))
        harness.frame(stepper(.up, log))
        #expect(log.ups == 0 && log.edits.isEmpty && !manager.canUndo)
        harness.mouse(MouseEvent(button: .scrollDown, phase: .scrolled, x: column, y: 0))
        #expect(log.ups == 1 && log.edits == [true])
    }

    @Test("A click on the arrow with no callback steps nothing and begins no edit; the other arrow steps")
    func click() async throws {
        let (manager, log, clock) = (makeManager(), Log(), TestClock())
        let harness = InputChainHarness(undoManager: manager)
        let page = { self.stepper(.up, log).environment(\.autoRepeatClock, clock) }
        let buffer = harness.frame(page())
        let (dead, live) = (try column(of: "◀", in: buffer), try column(of: "▶", in: buffer))
        harness.mouse(MouseEvent(button: .left, phase: .pressed, x: dead, y: 0))
        harness.mouse(MouseEvent(button: .left, phase: .released, x: dead, y: 0))
        harness.frame(page())
        #expect(log.ups == 0 && log.edits.isEmpty && !manager.canUndo)
        #expect(clock.sleepers == 0, "nothing waits to repeat")

        harness.mouse(MouseEvent(button: .left, phase: .pressed, x: live, y: 0))
        harness.mouse(MouseEvent(button: .left, phase: .released, x: live, y: 0))
        #expect(log.ups == 1 && log.edits == [true, false])
    }

    private func paged(_ log: Log, _ clock: TestClock) -> some View {
        Stepper(
            "x", onIncrement: { log.page += 1 }, onDecrement: log.page > 0 ? { log.page -= 1 } : nil,
            onEditingChanged: { log.edits.append($0) }
        )
        .environment(\.autoRepeatClock, clock)
    }

    @Test("A hold on an arrow ends, with its edit, when the arrow's callback goes")
    func holdEndsWhenTheCallbackGoes() async throws {
        let (log, clock) = (Log(), TestClock())
        let harness = InputChainHarness()
        let column = try column(of: "◀", in: harness.frame(paged(log, clock)))
        harness.mouse(MouseEvent(button: .left, phase: .pressed, x: column, y: 0))
        await TUITestSupport.settle(until: { log.page == 0 && clock.sleepers == 1 })
        #expect(log.edits == [true], "precondition: the hold is an edit")

        // The first page: the frame hands the stepper no way down.
        harness.frame(paged(log, clock))
        await yieldToSpawnedWork()
        #expect(log.edits == [true, false])
        #expect(clock.sleepers == 0, "nothing waits to repeat")
        clock.advance(by: .milliseconds(AutoRepeatTimer.defaultInitialDelayMs * 2))
        await yieldToSpawnedWork()
        #expect(log.page == 0)
    }

    @Test("The arrow with no callback is drawn as a disabled stepper's, and does not breathe with the focus")
    func drawnDisabled() throws {
        let log = Log()
        let harness = InputChainHarness()
        harness.frame(stepper(.both, log))
        let both = harness.frame(stepper(.both, log))
        let disabled = InputChainHarness().frame(stepper(.both, log).disabled(true))
        let greyArrow = try ink(of: "◀", in: disabled)
        #expect(try ink(of: "◀", in: both) != greyArrow, "precondition: a focused stepper's arrows are not grey")

        for (side, dead, live) in [(Side.up, Character("◀"), Character("▶")), (.down, "▶", "◀")] {
            let other = InputChainHarness()
            other.frame(stepper(side, log))
            let buffer = other.frame(stepper(side, log))
            #expect(try ink(of: dead, in: buffer) == greyArrow, "\(dead)")
            #expect(try ink(of: live, in: buffer) == (try ink(of: live, in: both)), "\(live)")
            #expect(buffer.animatedCells.count == both.animatedCells.count - 1, "only the live arrow breathes")
        }
        #expect(both.animatedCells.count == 2, "precondition: both arrows of a focused stepper breathe")
    }

    @Test("A value stepper drawn where a callbacks stepper was steps its own value, and the reverse")
    func handlerIsNotShared() {
        final class Box { var value = 3 }
        let (log, box) = (Log(), Box())
        let binding = Binding(get: { box.value }, set: { box.value = $0 })
        let harness = InputChainHarness()
        harness.play([KeyEvent(key: .left)]) { AnyView(stepper(.up, log)) }
        #expect(box.value == 3)
        harness.play([KeyEvent(key: .left)]) { AnyView(Stepper("x", value: binding)) }
        #expect(box.value == 2, "a value stepper has no dead side")
        harness.play([KeyEvent(key: .left)]) { AnyView(stepper(.up, log)) }
        #expect(box.value == 2 && log.ups == 0)
    }
}
