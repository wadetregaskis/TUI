//  🖥️ TUI — A Terminal UI framework for Swift
//  ButtonRepeatBehaviorTests.swift
//
//  `buttonRepeatBehavior(_:)`: under `.enabled` a mouse press is the
//  activation, repeated while held; otherwise a button acts once, on the
//  release.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
import TUITesting
@testable import TUITestSupport

/// Counts presses of the button under test.
private final class PressCount: @unchecked Sendable {
    var value = 0
}

@MainActor
@Suite("buttonRepeatBehavior")
struct ButtonRepeatBehaviorTests {
    /// Waits for the repeat timer's first, immediate firing: `presses` of
    /// them, counted, rather than a sleep long enough for one on a good day.
    private static func settle(until count: PressCount, reaches presses: Int) async {
        await TUITestSupport.settle(until: { count.value >= presses })
    }

    /// Gives a firing that should NOT come its chance to come — a budget, which
    /// can only make an assertion that nothing happened weaker, never false.
    private static func settle() async {
        await yieldToSpawnedWork()
    }

    /// On the test's clock, which moves only when told: on the real one the
    /// repeat's first firing, 700 ms after the press, came before the checks
    /// whenever the wait for the press's own action took that long, as it did
    /// under a loaded suite on a Windows VM (17 actions, then 3).
    @Test("Enabled, the press acts at once and the release adds nothing")
    func enabledActsOnThePress() async {
        let count = PressCount()
        let clock = TestClock()
        let harness = InputChainHarness()
        harness.frame(
            Button("+") { count.value += 1 }.buttonRepeatBehavior(.enabled).environment(\.autoRepeatClock, clock))
        harness.mouse(MouseEvent(button: .left, phase: .pressed, x: 2, y: 0))
        await Self.settle(until: count, reaches: 1)
        #expect(count.value == 1)
        harness.mouse(MouseEvent(button: .left, phase: .released, x: 2, y: 0))
        await Self.settle()
        #expect(count.value == 1, "the hold was the activation; letting go stops it")
    }

    /// Disabled under a held press, the button's handler is no longer
    /// registered, so no release reaches it: the frame that disables it stops
    /// the repeat (2026-10-29 review).
    @Test("A held repeat stops when the button is disabled")
    func disablingStopsTheRepeat() async {
        let count = PressCount()
        let clock = TestClock()
        let harness = InputChainHarness()
        func page(disabled: Bool) -> some View {
            Button("+") { count.value += 1 }.buttonRepeatBehavior(.enabled).disabled(disabled)
                .environment(\.autoRepeatClock, clock)
        }
        harness.frame(page(disabled: false))
        harness.mouse(MouseEvent(button: .left, phase: .pressed, x: 2, y: 0))
        await Self.settle(until: count, reaches: 1)
        #expect(count.value == 1)
        // The timer is asleep on the test's clock, its initial delay to go.
        await TUITestSupport.settle(until: { clock.sleepers == 1 })
        harness.frame(page(disabled: true))
        #expect(clock.sleepers == 0, "the frame that disabled it ended the timer's wait")
        // Past the delay, where a repeat left running would fire.
        clock.advance(by: .milliseconds(AutoRepeatTimer.defaultInitialDelayMs * 2))
        await Self.settle()
        #expect(count.value == 1, "no repeat once disabled")
    }

    @Test("A held repeat stops when buttonRepeatBehavior turns off mid-hold")
    func switchingRepeatBehaviorOffMidHoldStopsTheRepeat() async {
        let count = PressCount()
        let clock = TestClock()
        let harness = InputChainHarness()
        func page(repeats: Bool, disabled: Bool = false) -> some View {
            Button("+") { count.value += 1 }
                .buttonRepeatBehavior(repeats ? .enabled : .disabled)
                .disabled(disabled)
                .environment(\.autoRepeatClock, clock)
        }
        harness.frame(page(repeats: true))
        harness.mouse(MouseEvent(button: .left, phase: .pressed, x: 2, y: 0))
        await Self.settle(until: count, reaches: 1)
        await TUITestSupport.settle(until: { clock.sleepers == 1 })

        harness.frame(page(repeats: false))
        #expect(clock.sleepers == 0, "turning repeat behaviour off mid-hold should stop the timer")

        clock.advance(by: .milliseconds(AutoRepeatTimer.defaultInitialDelayMs * 2))
        await Self.settle()
        #expect(count.value == 1, "no repeat once repeat behaviour is off")

        harness.mouse(MouseEvent(button: .left, phase: .released, x: 2, y: 0))
        await Self.settle()
        #expect(count.value == 1, "release after a held repeat should not fire a second action")
    }

    @Test("A held repeat stops when disabled while repeat behaviour is also turned off")
    func disablingWhileTurningRepeatOffAlsoStopsTheRepeat() async {
        let count = PressCount()
        let clock = TestClock()
        let harness = InputChainHarness()
        func page(repeats: Bool, disabled: Bool) -> some View {
            Button("+") { count.value += 1 }
                .buttonRepeatBehavior(repeats ? .enabled : .disabled)
                .disabled(disabled)
                .environment(\.autoRepeatClock, clock)
        }
        harness.frame(page(repeats: true, disabled: false))
        harness.mouse(MouseEvent(button: .left, phase: .pressed, x: 2, y: 0))
        await Self.settle(until: count, reaches: 1)
        await TUITestSupport.settle(until: { clock.sleepers == 1 })

        harness.frame(page(repeats: false, disabled: true))
        #expect(clock.sleepers == 0, "disabling while turning repeat off should stop the timer")

        clock.advance(by: .milliseconds(AutoRepeatTimer.defaultInitialDelayMs * 2))
        await Self.settle()
        #expect(count.value == 1)
    }

    @Test("By default, and disabled, the button acts once on the release")
    func defaultActsOnTheRelease() async {
        for behavior in [ButtonRepeatBehavior.automatic, .disabled] {
            let count = PressCount()
            let harness = InputChainHarness()
            harness.frame(Button("+") { count.value += 1 }.buttonRepeatBehavior(behavior))
            harness.mouse(MouseEvent(button: .left, phase: .pressed, x: 2, y: 0))
            await Self.settle()
            #expect(count.value == 0)
            harness.mouse(MouseEvent(button: .left, phase: .released, x: 2, y: 0))
            #expect(count.value == 1)
        }
    }

    @Test("The environment value reads what was set")
    func environmentValue() {
        #expect(EnvironmentValues().buttonRepeatBehavior == .automatic)
    }
}
