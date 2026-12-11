//  🖥️ TUI — A Terminal UI framework for Swift
//  DisabledAutoRepeatStopTests.swift
//
//  Stopping a held Stepper or Slider arrow repeat when the control becomes
//  disabled mid-hold so no timer keeps firing without a release.
//
//  Created by LAYERED.work
//  License: MIT

import Testing

@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUINumericControls
import TUITesting
@testable import TUITestSupport
@testable import TUIView

private final class ControlStateBox: @unchecked Sendable {
    var count = 0
    var value = 0.0
    var editingEvents: [Bool] = []
}

@MainActor
@Suite("Disabled Auto-Repeat Stop")
struct DisabledAutoRepeatStopTests {
    @Test("Stepper stops held arrow auto-repeat and editing span when disabled")
    func stepperStopsHeldRepeatWhenDisabled() async {
        let state = ControlStateBox()
        let clock = TestClock()
        let harness = InputChainHarness(width: 40, height: 3)
        func page() -> some View {
            Stepper(
                "",
                value: Binding(get: { state.count }, set: { state.count = $0 }),
                in: 0...100,
                onEditingChanged: { state.editingEvents.append($0) }
            )
            .labelsHidden()
            .disabled(state.count >= 1)
            .environment(\.autoRepeatClock, clock)
        }

        let buffer = harness.frame(page())
        let row = buffer.lines[0].stripped
        let incrementX = row.strippedLength - 1
        harness.mouse(MouseEvent(button: .left, phase: .pressed, x: incrementX, y: 0))
        await TUITestSupport.settle(until: { state.count == 1 && clock.sleepers == 1 })
        #expect(state.count == 1)

        harness.frame(page())
        #expect(clock.sleepers == 0, "the frame that disabled the stepper should stop its repeat timer")
        #expect(state.editingEvents == [true, false])

        clock.advance(by: .milliseconds(AutoRepeatTimer.defaultInitialDelayMs * 2))
        await yieldToSpawnedWork()
        #expect(state.count == 1, "no extra step should fire once disabled")
    }

    @Test("Slider stops held arrow auto-repeat and editing span when disabled")
    func sliderStopsHeldArrowRepeatWhenDisabled() async {
        let state = ControlStateBox()
        let clock = TestClock()
        let harness = InputChainHarness(width: 40, height: 3)
        func page() -> some View {
            Slider(
                value: Binding(get: { state.value }, set: { state.value = $0 }),
                in: 0...10,
                step: 1,
                onEditingChanged: { state.editingEvents.append($0) }
            )
            .disabled(state.value >= 1)
            .environment(\.autoRepeatClock, clock)
        }

        let buffer = harness.frame(page())
        let row = buffer.lines[0].stripped
        let arrow = Character(TerminalSymbols.rightArrow)
        guard let arrowIndex = row.firstIndex(of: arrow) else {
            Issue.record("Expected right arrow \(TerminalSymbols.rightArrow) in slider row: \(row)")
            return
        }
        let rightArrowX = row.distance(from: row.startIndex, to: arrowIndex)
        harness.mouse(MouseEvent(button: .left, phase: .pressed, x: rightArrowX, y: 0))
        await TUITestSupport.settle(until: { state.value == 1 && clock.sleepers == 1 })
        #expect(state.value == 1)

        harness.frame(page())
        #expect(clock.sleepers == 0, "the frame that disabled the slider should stop its repeat timer")
        #expect(state.editingEvents == [true, false])

        clock.advance(by: .milliseconds(AutoRepeatTimer.defaultInitialDelayMs * 2))
        await yieldToSpawnedWork()
        #expect(state.value == 1, "no extra step should fire once disabled")
    }
}
