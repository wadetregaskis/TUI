//  🖥️ TUI — A Terminal UI framework for Swift
//  SignalManagerTests.swift
//
//  Created by LAYERED.work
//  License: MIT

// wasip1 has no signals: its `SignalManager` is a stub that answers "nothing
// happened" to every question.
// Windows has the console's control events instead: WindowsConsoleTests.swift.
#if !canImport(WASILibc) && !os(Windows)

import Dispatch
import Synchronization
import Testing

@testable import TUIApp
@testable import TUIFoundation
@testable import TUITestSupport

#if canImport(Glibc)
    import Glibc
#elseif canImport(Musl)
    import Musl
#elseif canImport(Darwin)
    import Darwin
#endif

/// Exercises the libdispatch signal-source plumbing end to end by sending real
/// process signals and confirming the source handler ran (set its flag + woke
/// the loop).
///
/// `.serialized` because these send process-global signals — two of these
/// running concurrently would cross wires. Sending a signal is safe only
/// *after* `install()` returns: it awaits the registration barrier, so by then
/// every source is armed and even SIGTERM is caught rather than terminating
/// the test runner.
///
/// The time limit is for a source that never arms — a real bug, and one that
/// would otherwise hang the suite. It is 45 MINUTES, and the size is the
/// whole point: this limit cannot be a budget, only a hang-breaker, because of
/// where the wake arrives. The source's handler runs on the main queue, and in
/// a full run that queue already holds every main-actor test not yet started,
/// so the handler cannot run until they have: the wake lands seconds before
/// the run ends, WHATEVER the run's length. Any limit shorter than the run is
/// therefore a limit on the run, not on signal delivery — and it fails the
/// slowest lane rather than the broken one.
///
/// That is not hypothetical. One minute failed a Linux 6.2 lane whose run took
/// 72.7 s. Five minutes then failed `Linux · Swift 6.3 · x86_64` at 480bf113,
/// the last pushed commit: the limit expired at 300 s of a run that took
/// 338.4 s, so the wake was about 18 s from arriving. Then as the suite grew
/// to 17,905 tests, thirty minutes expired at 1,800 s in `macOS 26 · Xcode 26`
/// group `g1` (which ran 1,923.6 s before the main queue drained, and `macOS 15`
/// ran 1,908.4 s). Forty-five minutes matches `NamedTaskTests` and the
/// highlighter suites, and still fires if a source genuinely never arms. The
/// job's own timeout is the real backstop for a wedged run; this one only has
/// to be bigger than a run and smaller than forever.
@MainActor
@Suite("SignalManager", .serialized, .timeLimit(.minutes(45)))
struct SignalManagerTests {
    /// Installs `signals`, sends `signal`, and returns once the source handler
    /// has run and woken us — proving delivery reached the main-actor handler.
    private func afterDelivering(_ signal: Int32, to signals: SignalManager) async {
        let (wakes, continuation) = AsyncStream.makeStream(of: Void.self)
        await signals.install(wake: { continuation.yield() })
        // One that nothing catches would end the test runner, and say nothing of why.
        guard disposition(signal) != 0 else {
            Issue.record("signal \(signal) has its default action, which would end the process")
            return
        }
        kill(getpid(), signal)
        var iterator = wakes.makeAsyncIterator()
        _ = await iterator.next()  // suspends → main queue pumps the source handler
    }

    @Test("SIGWINCH sets the resize flag (consume-once)")
    func sigwinchSetsResizeFlag() async {
        let signals = SignalManager()
        defer { signals.stop() }

        await afterDelivering(SIGWINCH, to: signals)

        #expect(signals.consumeResizeFlag() == true, "the resize flag is set after SIGWINCH")
        #expect(signals.consumeResizeFlag() == false, "and cleared by the first read (consume-on-read)")
        #expect(signals.shouldShutdown == false, "a resize does not request shutdown")
    }

    @Test("SIGTERM requests a graceful shutdown (sticky)")
    func sigtermRequestsShutdown() async {
        let signals = SignalManager()
        defer { signals.stop() }

        await afterDelivering(SIGTERM, to: signals)

        #expect(signals.shouldShutdown == true, "SIGTERM requests a graceful shutdown")
        #expect(signals.shouldShutdown == true, "and the shutdown flag is sticky, not consume-on-read")
        #expect(signals.consumeResizeFlag() == false, "a shutdown is not a resize")
    }

    @Test("SIGHUP, the terminal closing, requests a graceful shutdown, and stays ignored after for the second one")
    func hangUpRequestsShutdown() async {
        var before = sigaction()
        _ = unsafe sigaction(SIGHUP, nil, &before)
        defer { _ = unsafe sigaction(SIGHUP, &before, nil) }
        signal(SIGHUP, nil)
        // A full run's main queue can take longer to answer than an app's may.
        let signals = SignalManager(hangUpPatience: .never)

        await afterDelivering(SIGHUP, to: signals)

        #expect(signals.shouldShutdown)
        signals.stop()
        #expect(disposition(SIGHUP) == 1, "the shell's own SIGHUP can't cut the app's saving short")
    }

    @Test("A second watch in the process hears its SIGHUP as the first does")
    func hangUpHeardAgain() async {
        var before = sigaction()
        _ = unsafe sigaction(SIGHUP, nil, &before)
        defer { _ = unsafe sigaction(SIGHUP, &before, nil) }
        for _ in 0..<2 {
            signal(SIGHUP, nil)
            let signals = SignalManager(hangUpPatience: .never)
            await afterDelivering(SIGHUP, to: signals)
            #expect(signals.shouldShutdown)
            signals.stop()
        }
    }

    @Test("SIGHUP is left alone where the app, or nohup, has it, and put back after a run that didn't hang up")
    func hangUpLeftAlone() async {
        var before = sigaction()
        _ = unsafe sigaction(SIGHUP, nil, &before)
        defer { _ = unsafe sigaction(SIGHUP, &before, nil) }
        signal(SIGHUP, SIG_IGN)
        let watch = HangUpWatch(armed: {}, hungUp: {})
        #expect(watch == nil)

        signal(SIGHUP, nil)
        let signals = SignalManager()
        await signals.install(wake: {})
        signals.stop()
        #expect(disposition(SIGHUP) == 0)
    }

    @Test("An app whose main actor doesn't answer once its terminal has closed is ended")
    func hungAppIsEnded() async {
        var before = sigaction()
        _ = unsafe sigaction(SIGHUP, nil, &before)
        defer { _ = unsafe sigaction(SIGHUP, &before, nil) }
        signal(SIGHUP, nil)
        final class Ended: Sendable { let flag = Atomic(false) }
        let ended = Ended()
        let (armed, continuation) = AsyncStream.makeStream(of: Void.self)
        let watch = HangUpWatch(
            armed: { continuation.yield() }, patience: .milliseconds(20),
            end: { ended.flag.store(true, ordering: .releasing) }, hungUp: {})
        var iterator = armed.makeAsyncIterator()
        _ = await iterator.next()
        kill(getpid(), SIGHUP)
        // The main actor held, as a hung app's is.
        let deadline = ContinuousClock.now + .seconds(60)
        while !ended.flag.load(ordering: .acquiring), ContinuousClock.now < deadline { usleep(1_000) }
        let wasEnded = ended.flag.load(ordering: .acquiring)
        #expect(wasEnded)
        watch?.stop()
    }

    @Test("stop() is idempotent")
    func stopIsIdempotent() async {
        let signals = SignalManager()
        await signals.install(wake: {})
        signals.stop()
        signals.stop()  // must not crash / double-cancel
    }

    // MARK: Handing the terminal to another program

    /// `number`'s disposition, as the address of its handler: 0 for `SIG_DFL`,
    /// 1 for `SIG_IGN`, anything else a handler. Read by setting one, as
    /// `signal` only can, and put back whole, flags and all.
    private func disposition(_ number: Int32) -> Int {
        var saved = sigaction()
        _ = unsafe sigaction(number, nil, &saved)
        let current = signal(number, SIG_IGN)
        _ = unsafe sigaction(number, &saved, nil)
        return unsafe unsafeBitCast(current, to: Int.self)
    }

    /// `number`'s handler address, as hex, read without setting anything:
    /// for a record taken between the steps of a stop, where setting one
    /// would be a step of its own.
    private func handlerNow(_ number: Int32) -> String {
        var action = sigaction()
        _ = unsafe sigaction(number, nil, &action)
        return SignalManager.handlerAddress(action)
    }

    /// The calling thread, as hex.
    private func thread() -> String {
        // Glibc's `pthread_t` is an integer; Darwin's and Musl's a pointer.
        #if canImport(Glibc)
            let id = UInt(pthread_self())
        #else
            let id = unsafe UInt(bitPattern: pthread_self())
        #endif
        return "0x" + String(id, radix: 16)
    }

    @Test("A hand-off ignores SIGINT and SIGQUIT, gives SIGTSTP its default, and puts all three back after")
    func handOffDispositions() async {
        let signals = SignalManager()
        defer { signals.stop() }
        await signals.install(wake: {})
        let numbers = [SIGINT, SIGQUIT, SIGTSTP]
        let before = numbers.map(disposition)

        signals.beginHandOff()
        #expect(signals.isHandedOff)
        #expect(disposition(SIGINT) == 1, "⌃C is the other program's")
        #expect(disposition(SIGQUIT) == 1, "and so is ⌃\\")
        #expect(disposition(SIGTSTP) == 0, "⌃Z stops the app with the other program, as job control does")
        signals.endHandOff()

        #expect(!signals.isHandedOff)
        #expect(numbers.map(disposition) == before, "each is back as it was")
    }

    @Test("A SIGINT and a SIGQUIT during a hand-off end nothing and shut nothing down after; one after it does")
    func interruptDuringHandOff() async {
        let signals = SignalManager()
        defer { signals.stop() }
        let (wakes, continuation) = AsyncStream.makeStream(of: Void.self)
        await signals.install(wake: { continuation.yield() })
        var iterator = wakes.makeAsyncIterator()

        signals.beginHandOff()
        // What ⌃C and ⌃\ send the whole foreground group in the terminal's own
        // settings. Ignored, these do nothing to the test runner either.
        kill(getpid(), SIGINT)
        kill(getpid(), SIGQUIT)
        signals.endHandOff()
        await signals.awaitRearmed()

        // A resize, watched throughout, so the main queue has run what was
        // queued behind it.
        kill(getpid(), SIGWINCH)
        _ = await iterator.next()
        #expect(signals.consumeResizeFlag())
        #expect(!signals.shouldShutdown, "the ⌃C was the other program's")
        #expect(signals.consumeSuspendRequest() == nil)

        // And after the hand-off, SIGINT is watched again.
        kill(getpid(), SIGINT)
        _ = await iterator.next()
        #expect(signals.shouldShutdown)
    }

    @Test("A SIGCONT during a hand-off, the fg after a ⌃Z there, leaves no second retake pending; one after it does")
    func continueDuringHandOff() async {
        let signals = SignalManager()
        defer { signals.stop() }
        let (wakes, continuation) = AsyncStream.makeStream(of: Void.self)
        await signals.install(wake: { continuation.yield() })
        var iterator = wakes.makeAsyncIterator()

        let continues = disposition(SIGCONT)
        signals.beginHandOff()
        // Ignored, not only unwatched: on Linux libdispatch's handler stays
        // installed with the source cancelled, and could send the continue on
        // late to the source made again after the hand-off (CI run 131, Linux
        // 6.3 arm64). Darwin ignores it all along.
        #expect(disposition(SIGCONT) == 1, "SIGCONT is ignored while the terminal is handed over")
        // What `fg` sends the job after a ⌃Z in the other program. A process
        // that is running just goes on.
        kill(getpid(), SIGCONT)
        signals.endHandOff()
        await signals.awaitRearmed()
        #expect(disposition(SIGCONT) == continues, "and is back as it was")

        kill(getpid(), SIGWINCH)
        _ = await iterator.next()
        #expect(signals.consumeResizeFlag())
        #expect(!signals.consumeContinueFlag(), "the hand-off takes the terminal back as the closure returns")

        // And after the hand-off, SIGCONT is watched again.
        kill(getpid(), SIGCONT)
        _ = await iterator.next()
        #expect(signals.consumeContinueFlag())
    }

    @Test("The suspend key's stop sends the group a copy this process ignores, then stops this thread at the default")
    func suspendKeyStopsThisThread() async {
        let signals = SignalManager()
        defer { signals.stop() }
        await signals.install(wake: {})
        let before = disposition(SIGTSTP)
        var sent: [(to: String, signal: Int32, disposition: Int)] = []
        // Where each step of the stop left SIGTSTP, on which thread: said with
        // a failure below, to tell a save of the wrong disposition, a restore
        // that did not take, and a change from elsewhere apart (CI run 117,
        // Linux 6.4 arm64: SIG_DFL after, a handler before).
        var trace = ["before \(handlerNow(SIGTSTP)) on \(thread()), watching \(signals.watchedSignalsForTesting)"]
        signals.stopSender = SignalManager.StopSender(
            group: { sent.append(("group", $0, self.disposition(SIGTSTP))) },
            own: { sent.append(("own", $0, self.disposition(SIGTSTP))) },
            note: { trace.append("\($0): \(self.handlerNow(SIGTSTP)) on \(self.thread())") })

        signals.stopForSuspend(.key)
        trace.append(
            "after \(handlerNow(SIGTSTP)) on \(thread()), watching \(signals.watchedSignalsForTesting)")

        // `kill(0, SIGTSTP)` alone left this process's copy to whichever thread
        // took it, and on Linux that was not this one: the stop could be
        // discarded untaken, and the app ran on (CI run 116).
        #expect(sent.map(\.to) == ["group", "own"] as [String])
        #expect(sent.map(\.signal) == [SIGTSTP, SIGTSTP] as [Int32])
        #expect(sent.first?.disposition == 1, "the group's copy is discarded here as it is sent: \(trace)")
        #expect(sent.last?.disposition == 0, "this thread's stops it, at the default action: \(trace)")
        #expect(disposition(SIGTSTP) == before, "and SIGTSTP is back as it was: \(trace)")

        // The fg's SIGCONT continues the app and is discarded: on Linux
        // libdispatch's handler sent it on late, to the source made again
        // after the stop, a second retake. (Darwin ignores it all along.)
        let continues = disposition(SIGCONT)
        var continueDuringStop: Int?
        signals.stopSender.own = { _ in continueDuringStop = self.disposition(SIGCONT) }
        signals.stopForSuspend(.key)
        #expect(continueDuringStop == 1, "SIGCONT is ignored while the app is stopped")
        #expect(disposition(SIGCONT) == continues, "and is back as it was")

        signals.stopSender.own = { sent.append(("own", $0, self.disposition(SIGTSTP))) }
        sent.removeAll()
        signals.stopForSuspend(.signal)
        #expect(sent.map(\.to) == ["own"] as [String], "a SIGTSTP sent to the app stops it alone")
        #expect(sent.map(\.signal) == [SIGSTOP] as [Int32])
    }

    @Test("SavedSignalAction survives low non-zero pointer bytes without turning into Optional.none")
    func savedSignalActionSurvivesLowPointerBytes() {
        var dirty = sigaction()
        withUnsafeMutableBytes(of: &dirty) { buffer in
            let stride = MemoryLayout<UInt>.size
            for offset in Swift.stride(from: 0, through: buffer.count - stride, by: stride) {
                unsafe buffer.storeBytes(
                    of: offset == 0 ? UInt(0xffd4_3bb5_ca00) : UInt(1),
                    toByteOffset: offset,
                    as: UInt.self)
            }
        }
        let saved = [
            SignalManager.SavedSignalAction(number: SIGTSTP, action: dirty),
            SignalManager.SavedSignalAction(number: SIGCONT, action: sigaction()),
        ]

        let matched = saved.first { $0.number == SIGTSTP }
        #expect(matched?.number == SIGTSTP)
        var visited: [Int32] = []
        for entry in saved {
            visited.append(entry.number)
        }
        #expect(visited == [SIGTSTP, SIGCONT])

        let restored = saved[0].action
        let expectedBytes = withUnsafeBytes(of: dirty) { unsafe Array($0) }
        let actualBytes = withUnsafeBytes(of: restored) { unsafe Array($0) }
        #expect(actualBytes == expectedBytes)
    }

    #if !os(Linux)
        @Test("stop() puts a default disposition back, rather than leaving the signal ignored")
        func stopRestoresTheDefaultDisposition() async {
            // Darwin ignores each signal while its source watches it, and stop()
            // puts the old disposition back. `signal` hands the old one back as
            // an optional, in which the default, SIG_DFL, is `nil` — so a
            // restore spelled `if let previous` skipped exactly the usual case,
            // and a process that went on after its app had run could no longer
            // be stopped by ⌃C, `kill` or ⌃Z, nor could anything it launched.
            let watched = [SIGINT, SIGTERM, SIGTSTP]
            let before = watched.map { signal($0, SIG_DFL) }
            defer { for (number, previous) in zip(watched, before) { signal(number, previous) } }

            let signals = SignalManager()
            await signals.install(wake: {})
            signals.stop()

            for number in watched {
                // Reading a disposition means setting one; the default is set
                // back either way.
                let after = signal(number, SIG_DFL)
                #expect(after == nil, "signal \(number) is not back at its default disposition")
            }
        }
    #endif
}

#endif
