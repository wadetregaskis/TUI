//  🖥️ TUI — A Terminal UI framework for Swift
//  StdinArrivalNotifierTests.swift
//
//  Created by LAYERED.work
//  License: MIT

import Testing

#if canImport(Glibc)
    import Glibc
#elseif canImport(Musl)
    import Musl
#elseif canImport(Darwin)
    import Darwin
#endif

@testable import TUIApp
@testable import TUIFoundation
@testable import TUITestSupport

/// Tests for `StdinArrivalNotifier` — the main-loop "wait for stdin OR a
/// timeout" race.
///
/// Only the deterministic behaviours are exercised: the timeout firing and
/// `stop()` waking a pending waiter. The stdin-DATA path still can't be unit
/// tested without redirecting `STDIN_FILENO` (flaky and process-global), so
/// most of these never call `start()` — without a dispatch source attached,
/// the timeout and `stop()` are the only wake sources, which is exactly
/// what's being verified. The notifier is `@MainActor`, so the tests are
/// too.
///
/// The exceptions are the end-of-file tests, which need a real source because
/// what they pin is a property OF the source. They get one without touching
/// stdin: `start(descriptor:)` takes the read end of a pipe, and closing its
/// write end — see ``closeWriteEnd(_:awaitingHangUpOn:)`` for why that is not
/// one call — makes a descriptor at EOF that is nothing else's business.
@Suite("StdinArrivalNotifier")
struct StdinArrivalNotifierTests {
    /// The timeout of a wait that only a `wake()` or a `stop()` may end: an hour.
    ///
    /// A wait that runs out on its own is a wait the test lost track of. The
    /// tests that `settle` on ``StdinArrivalNotifier/hasWaiter`` read a state that
    /// the waiter's own timeout ends, so a timeout shorter than the test's next
    /// turn on the main actor ends it before the test can see it, and the test
    /// fails on scheduling. CI run 115 (Linux 6.2) measured that turn: the whole
    /// suite stalled, and one `settle` turn came back after about 580 s, by when
    /// the 60-second timeouts these used had resumed their waiters. The settle
    /// then never saw a waiter, `wake()` found none and set a pending wake, and
    /// three tests failed with no fault in the notifier. An hour is far past any
    /// stall measured, and still finite: a waiter that `wake()` or `stop()`
    /// fails to resume ends after it, so a regression fails late rather than
    /// hanging the suite for ever. A resumed waiter cancels its timeout, so no
    /// hour-long sleep outlives its test.
    static let longerThanAnyStall: UInt64 = 3_600_000_000_000

    // For the pipe tests, which wasip1 cannot run, and which test the dispatch
    // source Windows does not arm (its console's reader wakes the loop).
    #if !canImport(WASILibc) && !os(Windows)
        /// Closes a pipe's write end, and returns once its read end reports the
        /// hang-up: `false` if it never does.
        ///
        /// Closing the write end is not end of file. A pipe hangs up when the LAST
        /// descriptor for its write end closes, and this process does not hold
        /// every one: other suites spawn children while these tests run —
        /// `SystemClipboardTests` runs `/bin/sh`, exit tests run this binary — and
        /// a spawn copies the parent's whole descriptor table into the child,
        /// dropping what the child may not keep only at its `exec`. A write end
        /// closed inside that window stays open in the child until then, and a
        /// zero-timeout poll of the read end meanwhile sees an open, empty pipe.
        /// That, and not the code under test, is what failed
        /// `zeroReadyBytesBeforeEOFKeepsTheSource` and
        /// `endOfInputIsAskedOfTheDescriptor` in parallel runs and never alone: the
        /// descriptor was still the test's own pipe, empty, with no hang-up yet.
        /// (Measured on macOS 15, with `Process` spawning on another thread: a
        /// write end was still open just after its close in 285 of 4,578 spawns —
        /// and in 907 of 4,627 with `FD_CLOEXEC` set on it, which XNU copies too —
        /// for up to 180 ms.)
        ///
        /// The child's copy goes at its `exec`, so the wait is short and always
        /// ends; the bound only makes a regression fail instead of hang. What the
        /// tests assert is unchanged — whether a descriptor whose writer has gone
        /// is recognised — and this only makes "the writer has gone" true before
        /// they ask.
        private static func closeWriteEnd(_ writeEnd: Int32, awaitingHangUpOn readEnd: Int32) -> Bool {
            close(writeEnd)
            let deadline = ContinuousClock.now.advanced(by: .seconds(30))
            var probe = pollfd(fd: readEnd, events: Int16(POLLIN), revents: 0)
            while ContinuousClock.now < deadline {
                probe.revents = 0
                let ready = unsafe poll(&probe, 1, 100)
                if ready == 1 { return probe.revents & Int16(POLLHUP) != 0 }
                if ready < 0, errno != EINTR { return false }
            }
            return false
        }
    #endif

    @MainActor
    @Test("waitForArrival returns once the timeout elapses")
    func timeoutResumesWaiter() async {
        let notifier = StdinArrivalNotifier()
        let clock = ContinuousClock()

        let start = clock.now
        await notifier.waitForArrival(timeoutNanoseconds: 10_000_000)  // 10 ms
        let elapsed = clock.now - start

        // `Task.sleep` never resumes early, so the wait must have lasted at
        // least most of the requested timeout. Only a lower bound is
        // asserted — an upper bound would be jitter-prone under load.
        #expect(elapsed >= .milliseconds(5))
    }

    @MainActor
    @Test("stop() promptly resumes a waiter that would otherwise wait a long time")
    func stopResumesPendingWaiter() async {
        let notifier = StdinArrivalNotifier()

        let waiter = Task { @MainActor in
            // `longerThanAnyStall`: only stop() may end this wait.
            await notifier.waitForArrival(timeoutNanoseconds: Self.longerThanAnyStall)
        }

        await settle(until: { notifier.hasWaiter })  // registered, not merely started
        notifier.stop()

        await waiter.value  // returns only because stop() resumed the waiter
    }

    #if !canImport(WASILibc) && !os(Windows)  // wasip1 has no pipe(2); Windows arms no source.
        /// A read source is level-triggered, so a descriptor at EOF is permanently
        /// "readable": the handler re-arms as it returns and fires again forever.
        /// Every firing used to wake the loop, so the demand-driven wait stopped
        /// waiting and the process burned a whole core rendering nothing — for any
        /// app run with stdin closed or pointed at `/dev/null`, which is how a CI
        /// step or a process supervisor launches one.
        ///
        /// The oracle is the wait itself. Spinning, `wake()` fires continuously and
        /// `waitForArrival` returns immediately every time; quiescent, it lasts its
        /// timeout. A pipe with its write end closed is the EOF descriptor, and a
        /// `pipe(2)` is the only way to get one — hence `start(descriptor:)`.
        @MainActor
        @Test("A descriptor at EOF does not spin the run loop")
        func eofDoesNotSpin() async throws {
            var fds: [Int32] = [-1, -1]
            try unsafe #require(pipe(&fds) == 0)
            defer { close(fds[0]) }
            // Write end gone: the read end is at EOF from here on.
            try #require(Self.closeWriteEnd(fds[1], awaitingHangUpOn: fds[0]))

            let notifier = StdinArrivalNotifier()
            notifier.start(descriptor: fds[0])
            defer { notifier.stop() }

            // Let the source fire and take itself down before measuring.
            await settle(until: { !notifier.isWatching })
            // Says which half failed, if it did (CI run 101, Linux 6.2: still
            // watching after 245 s): the source's event never reaching the
            // handler, or the handler not reading the descriptor as at its end.
            if notifier.isWatching {
                Issue.record(
                    "the EOF source is still watching; isAtEndOfInput = \(StdinArrivalNotifier.isAtEndOfInput(fds[0]))")
            }

            let clock = ContinuousClock()
            let start = clock.now
            await notifier.waitForArrival(timeoutNanoseconds: 60_000_000)  // 60 ms
            #expect(
                clock.now - start >= .milliseconds(30),
                "an EOF descriptor kept waking the loop, so the wait never waited")
        }
    #endif

    #if !canImport(WASILibc) && !os(Windows)  // wasip1 has no pipe(2); Windows arms no source.
        /// A count of 0 from the source is not end of file when the bytes were
        /// read before the count was taken: on Linux, libdispatch counts on its own
        /// thread after `epoll` wakes it, while the run loop reads the descriptor.
        /// That race cancelled the source, and the app heard no more keys unless
        /// something animated — so every Linux CI lane's PTY walk went deaf on a
        /// static page. No test can make libdispatch lose that race on cue, so
        /// this hands the handler the 0 itself, on a descriptor that is open and
        /// empty.
        ///
        /// Whether the source is still there, not how soon a key wakes the loop:
        /// under the full suite the main actor can be held for tens of seconds, so
        /// a time budget would test the machine.
        @MainActor
        @Test("A source told 0 bytes are ready, on a descriptor not at EOF, keeps watching it")
        func zeroReadyBytesBeforeEOFKeepsTheSource() throws {
            var fds: [Int32] = [-1, -1]
            try unsafe #require(pipe(&fds) == 0)
            defer { close(fds[0]) }  // the write end is closed below

            let notifier = StdinArrivalNotifier()
            notifier.start(descriptor: fds[0])
            defer { notifier.stop() }

            notifier.handleReadable(reportedBytes: 0)
            #expect(notifier.isWatching, "the source was cancelled, so no key would wake the loop again")

            try #require(Self.closeWriteEnd(fds[1], awaitingHangUpOn: fds[0]))
            notifier.handleReadable(reportedBytes: 0)
            #expect(!notifier.isWatching, "at end of file the source must go, or it fires forever")
        }

        @Test("A byte another thread takes between the two questions is not an end of file")
        func byteTakenBetweenTheQuestions() throws {
            var fds: [Int32] = [-1, -1]
            try unsafe #require(pipe(&fds) == 0)
            defer {
                close(fds[0])
                close(fds[1])
            }
            _ = unsafe write(fds[1], "a", 1)
            #expect(
                !StdinArrivalNotifier.isAtEndOfInput(
                    fds[0],
                    betweenCalls: {
                        var byte: UInt8 = 0
                        _ = unsafe read(fds[0], &byte, 1)
                    }))
        }

        /// CI run 105, Linux 6.3 arm64: on a descriptor at end of file the
        /// source was still watching after 188 s, with `isAtEndOfInput` true —
        /// and the run starved the main actor that long, the signature of a
        /// handler firing again and again. Whatever count libdispatch reports
        /// with a hang-up, end of file is the descriptor's to say, so a firing
        /// told some bytes are ready asks it too.
        @MainActor
        @Test("A source told bytes are ready, on a descriptor at EOF, stops watching it")
        func readyBytesAtEOFStopsTheSource() throws {
            var fds: [Int32] = [-1, -1]
            try unsafe #require(pipe(&fds) == 0)
            defer { close(fds[0]) }

            let notifier = StdinArrivalNotifier()
            notifier.start(descriptor: fds[0])
            defer { notifier.stop() }

            try #require(Self.closeWriteEnd(fds[1], awaitingHangUpOn: fds[0]))
            notifier.handleReadable(reportedBytes: 1)
            #expect(!notifier.isWatching, "at end of file the source must go, whatever count it was handed")
        }

        /// The other way the same run could have gone: no event at all for a
        /// descriptor already at its end when the source starts. Stdin is that
        /// whenever an app is run with `< /dev/null` or a finished pipe, so the
        /// start asks the descriptor once, not only the source.
        @MainActor
        @Test("A descriptor already at EOF when watching starts is not watched")
        func startAtEOFDoesNotWatch() throws {
            var fds: [Int32] = [-1, -1]
            try unsafe #require(pipe(&fds) == 0)
            defer { close(fds[0]) }
            try #require(Self.closeWriteEnd(fds[1], awaitingHangUpOn: fds[0]))

            let notifier = StdinArrivalNotifier()
            notifier.start(descriptor: fds[0])
            defer { notifier.stop() }
            #expect(!notifier.isWatching, "nothing will ever arrive, and a source would only fire at the end")
        }
    #endif

    #if !canImport(WASILibc) && !os(Windows)  // wasip1 has no pipe(2); Windows arms no source.
        @Test("End of input is a descriptor that is readable with nothing to read")
        func endOfInputIsAskedOfTheDescriptor() throws {
            var fds: [Int32] = [-1, -1]
            try unsafe #require(pipe(&fds) == 0)
            defer { close(fds[0]) }

            #expect(!StdinArrivalNotifier.isAtEndOfInput(fds[0]), "open and empty: the bytes were taken, more may come")
            var byte: UInt8 = 0x61
            unsafe #expect(write(fds[1], &byte, 1) == 1)
            #expect(!StdinArrivalNotifier.isAtEndOfInput(fds[0]), "a byte waiting")
            unsafe #expect(read(fds[0], &byte, 1) == 1)
            try #require(Self.closeWriteEnd(fds[1], awaitingHangUpOn: fds[0]))
            #expect(StdinArrivalNotifier.isAtEndOfInput(fds[0]), "the writer is gone and nothing is left")

            let null = unsafe open("/dev/null", O_RDONLY)
            try #require(null >= 0)
            defer { close(null) }
            #expect(StdinArrivalNotifier.isAtEndOfInput(null), "stdin redirected from /dev/null")
        }
    #endif

    @MainActor
    @Test("stop() is safe to call with no waiter and is idempotent")
    func stopIsSafeWithoutWaiter() {
        let notifier = StdinArrivalNotifier()
        // No waiter registered, never started — these must not crash.
        notifier.stop()
        notifier.stop()
    }

    @MainActor
    @Test("wake() before waiting makes the next waitForArrival return at once")
    func wakeBeforeWaitReturnsImmediately() async {
        let notifier = StdinArrivalNotifier()
        notifier.wake()  // no waiter yet — remembered as pendingWake

        let clock = ContinuousClock()
        let start = clock.now
        // A 60-second timeout: it must NOT block (the pending wake short-circuits
        // it), or this test hangs far past any reasonable runtime.
        await notifier.waitForArrival(timeoutNanoseconds: 60_000_000_000)
        #expect(clock.now - start < .milliseconds(100))
    }

    @MainActor
    @Test("wake() promptly resumes a suspended waiter")
    func wakeResumesPendingWaiter() async {
        let notifier = StdinArrivalNotifier()
        let waiter = Task { @MainActor in
            await notifier.waitForArrival(timeoutNanoseconds: Self.longerThanAnyStall)
        }
        await settle(until: { notifier.hasWaiter })  // registered, not merely started
        notifier.wake()
        await waiter.value  // returns only because wake() resumed it
    }

    @MainActor
    @Test("wake() that resumes a waiter leaves no spurious pending wake")
    func wakeResumeLeavesNoPendingWake() async {
        let notifier = StdinArrivalNotifier()
        let waiter = Task { @MainActor in
            await notifier.waitForArrival(timeoutNanoseconds: Self.longerThanAnyStall)
        }
        await settle(until: { notifier.hasWaiter })  // registered, not merely started
        notifier.wake()  // resumes the waiter; the wake is consumed
        await waiter.value

        // Regression guard: a wake that resumed a waiter must NOT also set
        // pendingWake, or the next wait would return instantly — the busy spin
        // that pegged animating screens. Asked of the notifier itself: timing
        // the next wait, as this did until 2026-11-10, failed once on a loaded
        // Linux 6.2 runner (0.7 µs against 15 ms) with nothing to show why.
        #expect(!notifier.hasPendingWake, "the wake that resumed the waiter was kept as pending too")
    }

    /// The defensive branch at the top of `waitForArrival`'s continuation body.
    /// It is unreachable through the real run loop — that loop is single-waiter
    /// by construction — which is exactly why it reads as dead code and why
    /// nothing pinned it. What it prevents is not a wrong pixel but a hang: a
    /// dropped `CheckedContinuation` is never resumed, so the first waiter's
    /// task is suspended for the life of the process and the loop it belongs to
    /// stops waking. A second `await waitForArrival` added later — a resize
    /// watcher, a paste drain — is all it takes.
    @MainActor
    @Test("A second waiter resumes the first rather than dropping its continuation")
    func secondWaiterResumesTheStaleOne() async {
        @MainActor final class Flags {
            var firstStarted = false
            var firstReturned = false
            var secondStarted = false
            var secondReturned = false
        }
        let notifier = StdinArrivalNotifier()
        let flags = Flags()

        /// Polls for a condition instead of sleeping a fixed interval.
        ///
        /// Every actor in this test is the MAIN one, and under the full suite
        /// it is contended by hundreds of other `@MainActor` tests — a fixed
        /// 20 ms sleep was enough when this suite ran alone and nowhere near it
        /// when the whole suite ran, so the test failed on scheduling rather
        /// than on behaviour.
        func waitUntil(_ condition: @MainActor () -> Bool) async -> Bool {
            await settle(until: condition)
            return condition()
        }

        // `longerThanAnyStall` throughout: nothing here may be resumed BY a
        // timeout, or the test would pass without the guard.
        let first = Task { @MainActor in
            flags.firstStarted = true
            await notifier.waitForArrival(timeoutNanoseconds: Self.longerThanAnyStall)
            flags.firstReturned = true
        }
        // Observing `firstStarted` means the task has also run ON to its
        // suspension: `waitForArrival` is same-actor, so it registers the
        // continuation synchronously and the test body cannot get the actor
        // back until it has.
        #expect(await waitUntil { flags.firstStarted })

        let second = Task { @MainActor in
            flags.secondStarted = true
            await notifier.waitForArrival(timeoutNanoseconds: Self.longerThanAnyStall)
            flags.secondReturned = true
        }
        #expect(await waitUntil { flags.secondStarted })

        // The guard fires while `second` registers, so `first` comes back with
        // no wake of any kind having been delivered.
        #expect(
            await waitUntil { flags.firstReturned },
            "the stale continuation was dropped instead of resumed")
        #expect(!flags.secondReturned, "the newer waiter must still be waiting")

        // And the newer waiter is the one a single wake now finishes — the
        // guard leaves it installed, not the one it displaced.
        notifier.wake()
        #expect(await waitUntil { flags.secondReturned })

        // Awaited only once the flags say both have returned: without the guard
        // the first task is parked on a continuation nobody will ever resume,
        // and awaiting it would hang the suite instead of failing it.
        if flags.firstReturned { await first.value }
        if flags.secondReturned { await second.value }
    }

    @MainActor
    @Test("a cancelled timeout never resumes a later waiter (no cascade spin)")
    func cancelledTimeoutDoesNotCascade() async {
        // Reproduces the run-loop shape that exposed the bug: a task that waits,
        // is woken, and immediately waits again. Each wake() cancels the pending
        // timeout; if a cancelled timeout still fell through to signal(), it would
        // resume the NEXT wait early and cancel ITS timeout — a self-sustaining
        // cascade. One real wake would then spin the loop indefinitely, each
        // "wait" returning at once. We detect that by counting completed waits:
        // with correct behaviour only a handful complete in the window; a cascade
        // races straight to the loop's safety cap.
        @MainActor final class Counter {
            var entered = 0
            var completed = 0
            var stop = false
        }
        let notifier = StdinArrivalNotifier()
        let counter = Counter()

        let loop = Task { @MainActor in
            // Each wait's timeout is long enough never to run out here, even
            // on a machine so loaded that a wake takes seconds to land: the
            // cascade is in a CANCELLED timeout, which ends at once whatever
            // its length, so a correct notifier completes one wait per wake.
            for _ in 0..<10_000 {
                if counter.stop { break }
                counter.entered += 1
                await notifier.waitForArrival(timeoutNanoseconds: Self.longerThanAnyStall)
                counter.completed += 1
            }
        }

        // Wake repeatedly, as stdin / animation deadlines would. Each wake cancels
        // the in-flight timeout — the precondition for the old cascade, where the
        // cancelled timeout's stale signal() resumed the NEXT wait and cancelled
        // ITS timeout, self-sustaining. Many tight wakes make the triggering race
        // overwhelmingly likely to land at least once if the bug is present.
        //
        // Each wake goes to a waiter that is there: one counted in and not yet
        // out is suspended in the wait, because the notifier registers its
        // continuation on this same actor before the loop can give it back.
        for _ in 0..<40 {
            await settle(until: { counter.entered > counter.completed })
            notifier.wake()
        }
        // A cascade, if there is one, spins on its own from here: a budget is
        // enough for it to show, and sound for an assertion that it did not.
        await yieldToSpawnedWork()

        counter.stop = true
        notifier.wake()  // release the final wait so the loop exits
        await loop.value

        // Correct behaviour completes one wait per wake (41) — well under 100.
        // The cascade instead spins between wakes; the pre-fix code recorded
        // 300+. With 50 ms timeouts a parallel run on Windows, its main actor
        // starved, let enough run out to pass 100 (152 and 157, 2026-11-18);
        // with timeouts that never run out, the count is the wakes'.
        #expect(counter.completed < 100)
    }
}
