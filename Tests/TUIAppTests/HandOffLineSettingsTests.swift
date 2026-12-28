//  🖥️ TUI — A Terminal UI framework for Swift
//  HandOffLineSettingsTests.swift
//
//  The run loop's half of a hand-off's line settings: what the terminal had
//  when it was handed over is put back when it is taken back, whatever the
//  other program left. Driven through the runner's own seam
//  (`AppRunner.handOffTerminal`) on a scripted terminal with a line
//  discipline of its own: the process's is whatever runs the tests'.
//
//  Created by Wade Tregaskis
//  License: MIT

#if !os(Windows) && !canImport(WASILibc)

import Foundation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation

/// A scene with one line in it: what it draws does not matter here.
private struct StillApp: App {
    init() {}

    var body: some Scene {
        WindowGroup {
            Text("content")
        }
    }
}

/// A line discipline with settings of its own, as a terminal has: what is
/// set is what is read next, and each set is kept with its `when`.
@MainActor
private final class HandOffTestLine {
    var current: termios
    private(set) var sets: [Int32] = []

    init() {
        var cooked = termios()
        cooked.c_lflag = tcflag_t(ECHO | ICANON | ISIG | IEXTEN | ECHOE)
        cooked.c_oflag = tcflag_t(OPOST)
        current = cooked
    }

    var discipline: LineDiscipline {
        LineDiscipline(
            get: { [self] in current },
            set: { [self] attributes, when in
                current = attributes
                sets.append(when)
            })
    }

    func forgetSets() { sets.removeAll() }

    /// The flags a program's raw mode, or an `stty`, changes.
    var flags: [tcflag_t] { [current.c_iflag, current.c_oflag, current.c_lflag] }
}

@MainActor
@Suite("A hand-off puts the line settings back as they were handed over")
struct HandOffLineSettingsTests {
    /// A runner on a scripted terminal whose line discipline is `line`, in
    /// raw mode, and a loop on that terminal.
    private static func launched(_ line: HandOffTestLine) -> (AppRunner<StillApp>, RenderLoop<StillApp>) {
        let runner = AppRunner(app: StillApp(), appState: AppState())
        unsafe runner.terminal.readSource = { _ in 0 }
        runner.terminal.exchangeTransport = .init(
            send: { _ in }, waitForInput: { _ in false }, armSignalRestore: { _, _ in })
        runner.terminal.scriptedLineDiscipline = line.discipline
        runner.terminal.enterAlternateScreen()
        runner.terminal.enableRawMode()
        let loop = RenderLoopHarness(tuiContext: runner.tuiContext).loop(StillApp(), on: runner.terminal)
        _ = loop.render()
        return (runner, loop)
    }

    /// The closure form cannot say how its program ended. One that died in
    /// raw mode left the shell with no echo once the app quit.
    @Test("What a closure's program left in raw mode is not what the shell gets at the quit")
    func aDeadProgramsRawModeIsNotAdopted() {
        let line = HandOffTestLine()
        let shells = line.flags
        let (runner, loop) = Self.launched(line)
        var handedOver: [tcflag_t] = []
        runner.handOffTerminal(renderer: loop, cursorTimer: CursorTimer(renderNotifier: AppState())) {
            handedOver = line.flags
            // The program's own raw mode, which it never undid.
            line.current.c_lflag &= ~tcflag_t(ECHO | ICANON)
            line.current.c_oflag &= ~tcflag_t(OPOST)
        }
        #expect(handedOver == shells, "the program gets the terminal as the shell had it")
        #expect(runner.terminal.isRawMode, "and the app has it back, in raw mode")
        runner.terminal.disableRawMode()
        #expect(line.flags == shells, "the quit gives the shell its own")
    }

    /// The price, which the ruling takes: a change made on purpose while the
    /// terminal was handed over does not outlast the hand-off.
    @Test("A setting changed on purpose during a hand-off is put back too")
    func aDeliberateChangeIsPutBack() {
        let line = HandOffTestLine()
        let shells = line.flags
        let (runner, loop) = Self.launched(line)
        runner.handOffTerminal(renderer: loop, cursorTimer: CursorTimer(renderNotifier: AppState())) {
            line.current.c_lflag &= ~tcflag_t(ECHOE)
        }
        runner.terminal.disableRawMode()
        #expect(line.flags == shells)
    }

    /// A second Return after an editor's `:wq` was the app's first key, and
    /// pressed the focused button. `TCSAFLUSH` is what drops the driver's
    /// unread input; `TCSANOW` keeps it.
    @Test("A hand-off's return drops the input the other program left unread; launch and resume keep early keys")
    func onlyAHandOffsReturnFlushes() {
        let line = HandOffTestLine()
        let (runner, loop) = Self.launched(line)
        #expect(line.sets == [TCSANOW], "launch: a key pressed as the app starts is kept")

        line.forgetSets()
        runner.handOffTerminal(renderer: loop, cursorTimer: CursorTimer(renderNotifier: AppState())) {}
        #expect(
            line.sets == [TCSAFLUSH, TCSAFLUSH, TCSANOW],
            "out: the app's unread input goes; back: the program's goes with the settings; then raw mode")

        // A suspend and its resume, by the runner's own seams.
        line.forgetSets()
        runner.handBackTerminal(renderer: loop)
        runner.retakeTerminal(renderer: loop)
        #expect(line.sets == [TCSAFLUSH, TCSANOW], "resume: nothing dropped on the way back")
    }
}

#endif
