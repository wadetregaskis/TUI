//  🖥️ TUI — A Terminal UI framework for Swift
//  PreciseSleep.swift
//
//  A sleep that wakes when it was asked to, where `Task.sleep` wakes late: what
//  the run loop's timed wait and the animation clocks sleep by, so a frame
//  lands when it is due. Windows's is in `PreciseSleep+Windows.swift`.
//
//  Created by Wade Tregaskis
//  License: MIT

import Synchronization

#if canImport(Darwin)
    import Dispatch
#endif

// Measured 2026-12-23 on macOS 15.8, in a virtual machine, from Ghostty and from a pipe alike.
/// Sleeps for a time to within a fraction of a millisecond, for a frame that is
/// due.
///
/// macOS coalesces timers: it wakes a process later than it asked, so as to wake
/// for several at once. `Task.sleep` came back half its length late (1.1 ms for
/// 2 ms, 3.6 for 7, 3 to 7 for 14), at any tolerance, zero included, and so did
/// `nanosleep` and `mach_wait_until`. The loop waits 7 ms or so between the
/// frames of a busy animation, so a frame due every 16.7 ms came every 20. A
/// dispatch timer marked strict, which the system leaves out of that, came back
/// 0.06 ms late.
///
/// A sleep of more than ``strictLimitNanos`` is left to `Task.sleep`: no frame
/// waits on it to the millisecond, and the battery is better for the company.
///
/// Elsewhere but Windows this is `Task.sleep`, which wakes on time.
enum PreciseSleep {
    #if !os(Windows)
        /// The longest sleep that is kept to the moment: a second, which takes in
        /// every animation's step and a caret's blink.
        static let strictLimitNanos: UInt64 = 1_000_000_000

        /// Sleeps `nanoseconds`, or until the task is cancelled, which ends it at
        /// once and without `Task.sleep`'s error: the caller asks
        /// `Task.isCancelled`.
        static func sleep(nanoseconds: UInt64) async {
            #if canImport(Darwin)
                guard nanoseconds > strictLimitNanos else {
                    await strictSleep(nanoseconds: nanoseconds)
                    return
                }
            #endif
            try? await Task.sleep(nanoseconds: nanoseconds)
        }
    #endif

    #if canImport(Darwin)
        private static func strictSleep(nanoseconds: UInt64) async {
            let signal = Signal()
            let timer = DispatchSource.makeTimerSource(flags: .strict, queue: .global(qos: .userInteractive))
            timer.setEventHandler { signal.finish() }
            timer.schedule(deadline: .now() + .nanoseconds(Int(clamping: nanoseconds)), leeway: .nanoseconds(0))
            timer.activate()
            await withTaskCancellationHandler {
                await withCheckedContinuation { continuation in signal.hold(continuation) }
            } onCancel: {
                signal.finish()
            }
            timer.cancel()
        }
    #endif

    /// Who is waiting, and whether the wait is over: the timer fired, or the
    /// task was cancelled, whichever came first, resumes the waiter once.
    final class Signal: Sendable {
        private struct State: ~Copyable {
            var continuation: CheckedContinuation<Void, Never>?
            var finished = false
        }

        private let state = Mutex(State())

        /// Holds `continuation` until the wait is over; resumes it at once
        /// where it is over already.
        func hold(_ continuation: CheckedContinuation<Void, Never>) {
            let finished = state.withLock { state in
                if !state.finished { state.continuation = continuation }
                return state.finished
            }
            if finished { continuation.resume() }
        }

        /// The wait is over: resumes the waiter, if one is held, once.
        func finish() {
            let continuation = state.withLock { state -> CheckedContinuation<Void, Never>? in
                state.finished = true
                defer { state.continuation = nil }
                return state.continuation
            }
            continuation?.resume()
        }
    }
}
