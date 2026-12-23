//  🖥️ TUI — A Terminal UI framework for Swift
//  LostPressTests.swift
//
//  A press whose release never comes ends with the next press, or when the
//  terminal stops reporting the mouse.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
import TUITesting
@testable import TUITestSupport

private final class Tally: @unchecked Sendable {
    var held = 0
    var clicked = 0
}

/// A button that says whether it is drawn pressed.
private struct SaysWhenHeld: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Text(verbatim: configuration.isPressed ? "HELD" : "idle")
    }
}

/// What a ``HeldApp``'s button last heard.
private final class HeldLog: @unchecked Sendable {
    var hovers: [Bool] = []
    var isHeld = false
}

/// A window whose one button, at its top left, notes the pointer.
private struct HeldApp: App {
    let log = HeldLog()

    private struct Noting: ButtonStyle {
        let log: HeldLog

        func makeBody(configuration: Configuration) -> some View {
            log.isHeld = configuration.isPressed
            return Text(verbatim: configuration.isPressed ? "HELD" : "idle")
        }
    }

    var body: some Scene {
        WindowGroup {
            Button("hold") {}.buttonStyle(Noting(log: log)).onHover { log.hovers.append($0) }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

@MainActor
@Suite("A press whose release is lost")
struct LostPressTests {
    private func press(_ phase: MousePhase, _ x: Int, in harness: InputChainHarness) {
        harness.mouse(MouseEvent(button: .left, phase: phase, x: x, y: 0))
    }

    /// A repeating button in columns 0 to 3 and a plain one from 6.
    private func page(_ tally: Tally, _ clock: TestClock) -> some View {
        HStack(spacing: 2) {
            Button("+") { tally.held += 1 }.buttonRepeatBehavior(.enabled).buttonStyle(SaysWhenHeld())
            Button("Go") { tally.clicked += 1 }.buttonStyle(.plain)
        }
        .environment(\.autoRepeatClock, clock)
    }

    /// Presses the repeating button of ``page(_:_:)`` and waits for its first action.
    private func hold(_ tally: Tally, _ clock: TestClock, _ harness: InputChainHarness) async {
        harness.frame(page(tally, clock))
        press(.pressed, 1, in: harness)
        await TUITestSupport.settle(until: { tally.held == 1 && clock.sleepers == 1 })
        #expect(harness.frame(page(tally, clock)).lines[0].stripped.contains("HELD"), "precondition: it is held")
    }

    private func expectOver(_ tally: Tally, _ clock: TestClock, _ harness: InputChainHarness) async {
        #expect(clock.sleepers == 0, "nothing waits to repeat")
        clock.advance(by: .milliseconds(AutoRepeatTimer.defaultInitialDelayMs * 2))
        await yieldToSpawnedWork()
        #expect(tally.held == 1, "it repeated with no button held")
        #expect(harness.frame(page(tally, clock)).lines[0].stripped.contains("idle"), "and it is drawn let go")
    }

    @Test("A click elsewhere stops a repeating button whose release was lost")
    func clickElsewhereStopsTheRepeat() async {
        let (tally, clock, harness) = (Tally(), TestClock(), InputChainHarness(width: 20, height: 1))
        await hold(tally, clock, harness)
        press(.pressed, 6, in: harness)
        press(.released, 6, in: harness)
        await yieldToSpawnedWork()
        #expect(tally.clicked == 1)
        await expectOver(tally, clock, harness)
    }

    @Test("A terminal that stops reporting the mouse ends a held button's repeat")
    func lostReportingStopsTheRepeat() async {
        let (tally, clock, harness) = (Tally(), TestClock(), InputChainHarness(width: 20, height: 1))
        harness.tui.mouseEventDispatcher.setActiveSupport(.full, isFrameFinal: true)
        await hold(tally, clock, harness)
        harness.tui.mouseEventDispatcher.setActiveSupport(.disabled, isFrameFinal: true)
        await yieldToSpawnedWork()
        await expectOver(tally, clock, harness)
    }

    /// The runner's own seam, on a scripted terminal: the stop cannot run in a
    /// test.
    @Test("A suspend lets go of what the pointer was on and what it held")
    func suspendForgetsThePointer() {
        let app = HeldApp()
        let runner = AppRunner(app: app, appState: AppState())
        unsafe runner.terminal.readSource = { _ in 0 }
        runner.terminal.exchangeTransport = .init(
            send: { _ in }, waitForInput: { _ in false }, armSignalRestore: { _, _ in })
        runner.terminal.enterAlternateScreen()
        runner.terminal.enableRawMode()
        let loop = RenderLoopHarness(tuiContext: runner.tuiContext).loop(app, on: runner.terminal)
        _ = loop.render()
        let dispatcher = runner.tuiContext.mouseEventDispatcher
        dispatcher.setActiveSupport(.full)
        dispatcher.dispatch(MouseEvent(button: .none, phase: .moved, x: 1, y: 0))
        dispatcher.dispatch(MouseEvent(button: .left, phase: .pressed, x: 1, y: 0))
        _ = loop.render()
        #expect(app.log.hovers == [true] && app.log.isHeld, "precondition: \(app.log.hovers)")

        runner.handBackTerminal(renderer: loop)
        #expect(app.log.hovers == [true, false])
        runner.retakeTerminal(renderer: loop)
        _ = loop.render()
        #expect(!app.log.isHeld)
    }

    @Test("A click elsewhere lets go of a plain button whose release was lost")
    func clickElsewhereLetsGo() {
        let harness = InputChainHarness(width: 20, height: 1)
        func page() -> some View {
            HStack(spacing: 2) {
                Button("First") {}.buttonStyle(SaysWhenHeld())
                Button("Go") {}.buttonStyle(.plain)
            }
        }
        harness.frame(page())
        press(.pressed, 1, in: harness)
        #expect(harness.frame(page()).lines[0].stripped.contains("HELD"), "precondition: it is held")
        press(.pressed, 6, in: harness)
        press(.released, 6, in: harness)
        #expect(harness.frame(page()).lines[0].stripped.contains("idle"))
    }
}
