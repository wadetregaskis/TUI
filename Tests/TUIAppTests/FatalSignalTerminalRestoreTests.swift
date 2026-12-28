//  🖥️ TUI — A Terminal UI framework for Swift
//  FatalSignalTerminalRestoreTests.swift
//
//  What the signal handler's helpers do, short of a signal: the process's own
//  handlers are never installed by a test (a scripted terminal arms its debt
//  with its transport instead), so these drive the pieces directly.
//
//  Created by Wade Tregaskis
//  License: MIT

// Windows pays the debt from an exception filter and a console handler instead
// (FatalSignalTerminalRestore+Windows.swift), measured under ConPTY: Windows port.md.
#if !canImport(WASILibc) && !os(Windows)

import Foundation
import Synchronization
import Testing

@testable import TUIApp

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

@Suite("Fatal signals: paying the terminal back")
struct FatalSignalTerminalRestoreTests {

    /// A debt written to a full, non-blocking pipe
    /// that a reader starts draining a little later: one `write` took what
    /// fitted and left the rest — the input modes, the cursor — unpaid.
    @Test("The debt goes out whole through a full non-blocking descriptor that drains in time")
    func debtWaitsForRoom() throws {
        var ends: [Int32] = [-1, -1]
        try unsafe #require(pipe(&ends) == 0)
        defer {
            close(ends[0])
            if ends[1] >= 0 { close(ends[1]) }
        }
        _ = fcntl(ends[1], F_SETFL, fcntl(ends[1], F_GETFL) | O_NONBLOCK)
        // Full: the next write reports EAGAIN.
        var filler = [UInt8](repeating: 0x2E, count: 4096)
        var filled = 0
        while true {
            let result = unsafe write(ends[1], &filler, filler.count)
            if result <= 0 { break }
            filled += result
        }
        let debt = [UInt8]((0..<20_000).map { UInt8(truncatingIfNeeded: $0 % 251) })
        let reader = ends[0]
        let expected = filled + debt.count
        let drained = DrainedBytes()
        let thread = Thread {
            // Real time, on purpose: the writer gives a full descriptor a
            // wall-clock while to drain, and this reader is the one that
            // drains "a little later" — within it.
            usleep(100_000)
            var chunk = [UInt8](repeating: 0, count: 65536)
            while drained.count < expected {
                let result = unsafe read(reader, &chunk, chunk.count)
                if result <= 0 { break }
                drained.append(chunk[0..<result])
            }
            drained.finish()
        }
        thread.start()
        debt.withUnsafeBufferPointer { buffer in
            unsafe FatalSignalTerminalRestore.writeOwed(buffer.baseAddress!, count: buffer.count, to: ends[1])
        }
        // Close the write end so the reader sees EOF (rather than blocking
        // forever) if `writeOwed` ever drops a byte.
        close(ends[1])
        ends[1] = -1
        #expect(drained.waitUntilFinished(), "reader thread drained within deadline")
        #expect(drained.count == expected)
        #expect(Array(drained.bytes.suffix(debt.count)) == debt, "every byte of the debt, once, in order")
    }

    /// An app that calls `exit()` — from a button's action, say — runs no
    /// teardown and dies of no signal: before the `atexit` handler it left
    /// the shell raw, on the alternate screen, with every mode on. In a child
    /// process, which the handlers and the `atexit` registration belong to.
    @Test("An exit() with a debt owed pays a quit's debt, and once disarmed pays nothing")
    func exitPaysTheQuitDebt() async throws {
        let owed = try #require(
            await #expect(processExitsWith: .exitCode(3), observing: [\.standardOutputContent]) {
                await MainActor.run {
                    FatalSignalTerminalRestore.arm(owing: "<crash>", onQuit: "<quit>", restoring: nil)
                }
                exit(3)
            })
        let paid = (String(bytes: owed.standardOutputContent, encoding: .utf8) ?? "")
        #expect(paid.contains("<quit>"), "the alternate screen left, as a quit leaves it")
        #expect(!paid.contains("<crash>"))

        let disarmed = try #require(
            await #expect(processExitsWith: .exitCode(3), observing: [\.standardOutputContent]) {
                await MainActor.run {
                    FatalSignalTerminalRestore.arm(owing: "<crash>", onQuit: "<quit>", restoring: nil)
                    FatalSignalTerminalRestore.disarm()
                }
                exit(3)
            })
        #expect(!(String(bytes: disarmed.standardOutputContent, encoding: .utf8) ?? "").contains("<quit>"))
    }

    /// The handler is installed with `SA_ONSTACK`, which is only as good as
    /// the thread's alternate stack: without one a stack overflow's
    /// `SIGSEGV` cannot be delivered, and the process dies with the debt
    /// unpaid. On a thread of its own, as a Linux pool thread the main actor
    /// lands on would be.
    @Test("A thread is given an alternate signal stack once, and keeps it")
    func alternateStack() {
        let seen = AlternateStacks()
        let thread = Thread {
            var before = unsafe stack_t()
            _ = unsafe sigaltstack(nil, &before)
            FatalSignalTerminalRestore.provideAlternateStack()
            var first = unsafe stack_t()
            _ = unsafe sigaltstack(nil, &first)
            FatalSignalTerminalRestore.provideAlternateStack()
            var second = unsafe stack_t()
            _ = unsafe sigaltstack(nil, &second)
            unsafe seen.record(before: before, first: first, second: second)
        }
        thread.start()
        #expect(seen.waitUntilRecorded(), "alternate-stack probe thread finished within deadline")
        #expect(seen.enabled, "the thread has one")
        #expect(seen.kept, "and the second call kept it")
        #expect(seen.ownSize == nil || seen.ownSize == FatalSignalTerminalRestore.alternateStackSize)
    }

    /// The stall watchdog pops the kitty flags so a hung app's next ⌃\ is
    /// the byte the driver quits on — and that quit paid the armed debt,
    /// pop and all: a second pop, of an entry this process never pushed (on
    /// a terminal whose screens share a stack, the shell's). Through the
    /// `atexit` handler, which pays the same way the signal handler does,
    /// in a child process.
    @Test("Once the stall watchdog has popped the kitty flags, the debt is paid without its pop")
    func watchdogPopIsNotPaidTwice() async throws {
        let skipped = try #require(
            await #expect(processExitsWith: .exitCode(3), observing: [\.standardOutputContent]) {
                await MainActor.run {
                    FatalSignalTerminalRestore.arm(
                        owing: "<crash>", onQuit: "<before>" + KeyboardProtocolQuery.pop + "<after>", restoring: nil)
                }
                FatalSignalTerminalRestore.notePoppedByWatchdog(true)
                exit(3)
            })
        #expect((String(bytes: skipped.standardOutputContent, encoding: .utf8) ?? "").contains("<before><after>"))

        let paid = try #require(
            await #expect(processExitsWith: .exitCode(3), observing: [\.standardOutputContent]) {
                await MainActor.run {
                    FatalSignalTerminalRestore.arm(
                        owing: "<crash>", onQuit: "<before>" + KeyboardProtocolQuery.pop + "<after>", restoring: nil)
                }
                FatalSignalTerminalRestore.notePoppedByWatchdog(true)
                FatalSignalTerminalRestore.notePoppedByWatchdog(false)
                exit(3)
            })
        #expect(
            (String(bytes: paid.standardOutputContent, encoding: .utf8) ?? "")
                .contains("<before>" + KeyboardProtocolQuery.pop + "<after>"),
            "pushed back: the pop is owed again")
    }

    /// The app arms its debt again whenever what it owes changes — just after
    /// a frame that set a title has gone out, say — and an arm used to clear
    /// the termios and the debt before writing them again: a signal in that
    /// moment found the shell's termios not owed, and left it raw. CI run 118
    /// (Linux, Swift 6.2, arm64): an abort sent as frame one appeared popped
    /// the kitty flags and left the line discipline off. A thread looks at
    /// what is owed while the main actor arms again and again, long debts
    /// making each arm's moment as long as it can be; in a child process,
    /// which the handlers and the `atexit` registration belong to.
    @Test("Arming again never passes through a moment that owes nothing")
    func rearmingAlwaysOwes() async {
        await #expect(processExitsWith: .success) {
            let watch = ArmingWatch()
            await MainActor.run {
                // Standard input's own termios, so that nothing paid by
                // mistake could change it; zeros, where it has none, which
                // a `tcsetattr` on it then refuses.
                var shell = termios()
                _ = unsafe tcgetattr(STDIN_FILENO, &shell)
                watch.shell = shell
                FatalSignalTerminalRestore.arm(owing: "<crash>", onQuit: "<quit>", restoring: shell)
            }
            Thread { watch.look() }.start()
            // Exit code 2: the thread never began to look, so the arming
            // below would be seen by nobody and "nothing seen" would pass.
            guard watch.waitUntilLooking() == .success else { exit(2) }
            await MainActor.run {
                let shell = watch.shell
                for round in 0..<20_000 {
                    let crash = String(repeating: "c", count: 200 + round % 50)
                    let quit = String(repeating: "q", count: 4000 + round % 50)
                    FatalSignalTerminalRestore.arm(owing: crash, onQuit: quit, restoring: shell)
                }
            }
            // Exit code 2 again: a thread still looking would see the
            // disarm, and one that never stopped has not said all it saw.
            guard watch.stopLooking() == .success else { exit(2) }
            await MainActor.run { FatalSignalTerminalRestore.disarm() }
            exit(watch.sawNothingOwed.load(ordering: .acquiring) ? 1 : 0)
        }
    }

    /// A descriptor nothing reads: the handler must still return, so the
    /// signal can end the process.
    @Test("A descriptor that never drains is given up on, not waited on for ever")
    func debtGivesUp() throws {
        var ends: [Int32] = [-1, -1]
        try unsafe #require(pipe(&ends) == 0)
        defer {
            close(ends[0])
            if ends[1] >= 0 { close(ends[1]) }
        }
        _ = fcntl(ends[1], F_SETFL, fcntl(ends[1], F_GETFL) | O_NONBLOCK)
        var filler = [UInt8](repeating: 0x2E, count: 4096)
        while unsafe write(ends[1], &filler, filler.count) > 0 {}
        let started = Date()
        filler.withUnsafeBufferPointer { buffer in
            unsafe FatalSignalTerminalRestore.writeOwed(buffer.baseAddress!, count: buffer.count, to: ends[1])
        }
        #expect(Date().timeIntervalSince(started) < 5)
    }

    /// After a fatal signal hands the terminal back to the shell, any in-flight
    /// write completes before the debt is paid, and late writes, re-arms, or
    /// line-discipline changes on other threads cannot overwrite the shell's
    /// restored state.
    @Test("Hand-back waits for an in-flight write and blocks late writes, re-arms, and line-discipline changes")
    func handBackWaitsAndBlocksLateTerminalMutations() async {
        await #expect(processExitsWith: .success) {
            var ends: [Int32] = [-1, -1]
            precondition(unsafe pipe(&ends) == 0)
            defer {
                close(ends[0])
                close(ends[1])
            }

            var controller: Int32 = -1
            var peer: Int32 = -1
            precondition(unsafe openpty(&controller, &peer, nil, nil, nil) == 0)
            defer {
                close(controller)
                close(peer)
            }
            precondition(dup2(peer, STDIN_FILENO) >= 0)

            var cooked = termios()
            precondition(unsafe tcgetattr(STDIN_FILENO, &cooked) == 0)
            cooked.c_lflag |= tcflag_t(ICANON | ECHO)
            precondition(unsafe tcsetattr(STDIN_FILENO, TCSANOW, &cooked) == 0)

            var raw = cooked
            raw.c_lflag &= ~tcflag_t(ICANON | ECHO)
            precondition(unsafe tcsetattr(STDIN_FILENO, TCSANOW, &raw) == 0)

            await MainActor.run {
                FatalSignalTerminalRestore.arm(
                    owing: "<crash>", onQuit: "<quit>", restoring: cooked, writingTo: ends[1])
            }

            let entered = DispatchSemaphore(value: 0)
            let release = DispatchSemaphore(value: 0)
            let writerDone = DispatchSemaphore(value: 0)
            let writeFD = ends[1]

            Thread {
                _ = FatalSignalTerminalRestore.duringWrite {
                    entered.signal()
                    _ = release.wait(timeout: .now() + .seconds(5))
                    let bytes = Array("<in-flight>".utf8)
                    bytes.withUnsafeBufferPointer { buffer in
                        _ = unsafe write(writeFD, buffer.baseAddress!, buffer.count)
                    }
                }
                writerDone.signal()
            }.start()

            func wait(_ semaphore: DispatchSemaphore) {
                _ = semaphore.wait(timeout: .now() + .seconds(5))
            }

            wait(entered)

            Thread {
                let deadline = Date().addingTimeInterval(5)
                while !FatalSignalTerminalRestore.hasHandedBack, Date() < deadline {
                    _ = sched_yield()
                }
                release.signal()
            }.start()

            FatalSignalTerminalRestore.noteHandedBackAndPay(asQuit: false)
            wait(writerDone)

            // Late write, late arm, and late raw-mode tcsetattr must all be no-ops.
            let lateRan =
                FatalSignalTerminalRestore.duringWrite {
                    let bytes = Array("<late>".utf8)
                    bytes.withUnsafeBufferPointer { buffer in
                        _ = unsafe write(writeFD, buffer.baseAddress!, buffer.count)
                    }
                    return true
                } ?? false
            await MainActor.run {
                FatalSignalTerminalRestore.arm(
                    owing: "<rearmed>", onQuit: "<rearmed>", restoring: cooked, writingTo: ends[1])
            }
            let owedAfter = FatalSignalTerminalRestore.owedNow
            LineDiscipline.standardInput.set(raw, TCSANOW)

            var current = termios()
            precondition(unsafe tcgetattr(STDIN_FILENO, &current) == 0)
            let cookedRestored = (current.c_lflag & tcflag_t(ICANON | ECHO)) == tcflag_t(ICANON | ECHO)

            close(ends[1])
            ends[1] = -1
            var received: [UInt8] = []
            var chunk = [UInt8](repeating: 0, count: 128)
            while true {
                let count = unsafe read(ends[0], &chunk, chunk.count)
                if count <= 0 { break }
                received.append(contentsOf: chunk[0..<count])
            }
            let output = String(bytes: received, encoding: .utf8) ?? ""
            let ok = output == "<in-flight><crash>" && !lateRan && !owedAfter.crash && !owedAfter.quit
                && !owedAfter.termios && cookedRestored
            exit(ok ? 0 : 1)
        }
    }
}

/// What the looking thread saw of the debt while the main actor armed it
/// again and again.
private final class ArmingWatch: @unchecked Sendable {
    /// The termios armed: written on the main actor before the thread starts.
    var shell = termios()
    private let started = DispatchSemaphore(value: 0)
    private let finished = DispatchSemaphore(value: 0)
    private let stop = Atomic(false)
    let sawNothingOwed = Atomic(false)

    /// Until the thread has begun to look: whether it did in time. The time
    /// is there to end a hang, and a wait that ran out of it has shown
    /// nothing, so the caller must not go on as though the thread looked.
    func waitUntilLooking() -> DispatchTimeoutResult { started.wait(timeout: .now() + .seconds(5)) }

    /// Tells the thread to stop, and waits until it has: whether it did in
    /// time.
    func stopLooking() -> DispatchTimeoutResult {
        stop.store(true, ordering: .releasing)
        return finished.wait(timeout: .now() + .seconds(5))
    }

    func look() {
        started.signal()
        while !stop.load(ordering: .acquiring) {
            let owed = FatalSignalTerminalRestore.owedNow
            if !owed.crash || !owed.quit || !owed.termios {
                sawNothingOwed.store(true, ordering: .releasing)
            }
        }
        finished.signal()
    }
}

/// What a thread saw of its alternate signal stack, handed to the test under
/// a lock.
private final class AlternateStacks: @unchecked Sendable {
    private let condition = NSCondition()
    private var recorded = false
    private(set) var enabled = false
    private(set) var kept = false
    /// The size of the stack, where this process's function made it; `nil`
    /// where the thread already had one of its own.
    private(set) var ownSize: Int?

    func record(before: stack_t, first: stack_t, second: stack_t) {
        condition.withLock {
            let disabled = Int32(SS_DISABLE)
            enabled = unsafe first.ss_flags & disabled == 0
            kept = unsafe second.ss_sp == first.ss_sp
            ownSize = unsafe before.ss_flags & disabled != 0 ? first.ss_size : nil
            recorded = true
            condition.broadcast()
        }
    }

    func waitUntilRecorded(timeout: TimeInterval = 5) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        condition.lock()
        defer { condition.unlock() }
        while !recorded {
            if !condition.wait(until: deadline) { return recorded }
        }
        return true
    }
}

/// What the draining thread read, handed to the test under a lock.
private final class DrainedBytes: @unchecked Sendable {
    private let condition = NSCondition()
    private var storage: [UInt8] = []
    private var done = false

    var count: Int { condition.withLock { storage.count } }
    var bytes: [UInt8] { condition.withLock { storage } }

    func append(_ chunk: ArraySlice<UInt8>) { condition.withLock { storage += chunk } }

    func finish() {
        condition.withLock {
            done = true
            condition.broadcast()
        }
    }

    func waitUntilFinished(timeout: TimeInterval = 5) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        condition.lock()
        defer { condition.unlock() }
        while !done {
            if !condition.wait(until: deadline) { return done }
        }
        return true
    }
}

#endif
