//  🖥️ TUI — A Terminal UI framework for Swift
//  AsyncSettling.swift
//
//  Waiting for work a test spawned, without guessing how long it will take.
//
//  `for _ in 0..<20 { await Task.yield() }` is what the suites here used, and
//  it is a BUDGET rather than a wait. A refresh action is `@Sendable` and runs
//  off the test's actor, so what a test waits for is a round trip — main actor
//  to the cooperative pool and back. Twenty yields is plenty while that pool is
//  idle and not enough when other PROCESSES, each with an oversubscribed pool
//  of its own, compete for the same cores: measured at 2 failures in 12 with
//  six competing helper processes, and 0 in 18 without them, which is also why
//  plain CPU load does not reproduce it.
//
//  Created by Wade Tregaskis
//  License: MIT

// Built for tests only: a plain `swift build -c release` compiles this file empty (see TUITestSupport in Package.swift).
#if TUI_TEST_SUPPORT && canImport(Testing)

import Testing
import TUICore
import TUIFoundation

extension HangBreaker {
    // 60 seconds until 2026-12-26. The owner has kept 15 for now (2026-12-27),
    // to be raised if it proves a problem.
    /// How long a wait for work a test spawned goes on before it counts as a
    /// hang: the one number for ``settle(until:timeout:)``, the file panels'
    /// `waitFor`, the registration storm's poll, and (by value, since it is
    /// TUITesting's own default) `TestApp.wait`.
    ///
    /// A hang-breaker, not a schedule: work that is healthy is done in
    /// milliseconds, and nothing should pass a shorter number to say how long
    /// it expects to take. It was once 60 seconds, chosen because a single
    /// `Task.yield()` hop had been measured at 17.4 s and at 21.7 s with
    /// parallel builds loading the machine. At 15 seconds a hop that slow
    /// outlasts the deadline, and what saves the wait then is the grace
    /// (``graceTurns`` turns and ``minimumGrace`` after the deadline), not the
    /// deadline: a wait whose work needs MORE than the grace's turns after
    /// such a hop fails, on a machine that slow, through no fault of the
    /// change under test. Raise it here, and in `TestApp.wait`, not at a call.
    static let defaultTimeout: Duration = .seconds(15)
}

/// Waits until `condition` holds, or gives up once `timeout` has passed and
/// ``HangBreaker/graceTurns`` more turns have not made it hold either.
///
/// Mostly by yielding, because a yield is the thing that actually helps here:
/// what these tests wait for is usually a `Task { @MainActor in … }`, and
/// yielding is how a test on that actor hands it over. Every fiftieth turn
/// naps instead — when the work is on the cooperative pool and the pool is
/// starved by other PROCESSES, no amount of yielding this actor helps and
/// briefly parking it does.
///
/// (Measured the expensive way: a first version napped for everything past
/// twenty yields, and full-suite runs went from green to failing four of five,
/// in these same assertions. Why was never established. A wait that stops
/// yielding stops handing the actor over directly; the same run also found a
/// spinning gate starving the pool (19e2ce85); and each failure was a deadline
/// running out. So the steady state here yields, and only the grace naps.)
///
/// The deadline is a HANG-BREAKER, NOT A SCHEDULE
/// (``HangBreaker/defaultTimeout``, which says what the number rests on): a
/// wait that gives up fails cleanly, with `Issue.record` and `HangBreaker`'s
/// report, well before `parallel_test.py`'s stall killer (`STALL_SECONDS`)
/// ends the whole test process.
///
/// And no deadline is long enough by itself. On 2026-09-23, with parallel
/// builds loading the machine, waits in the refresh suites gave up the moment
/// their first hop came back — "gave up after 1 iterations in 100.67 seconds"
/// (the deadline was 60 seconds then) — on work queued behind that hop, which
/// had not had a turn of its own. So
/// the deadline starts a grace instead of ending the wait (``HangBreaker`` has
/// the rule): a slow main-actor turn (one measured at 17.4 s and another at
/// 21.7 s on a saturated main actor, each longer than the deadline is now)
/// still gets ``HangBreaker/graceTurns`` turns and at least
/// ``HangBreaker/minimumGrace`` after waking, costing wait time rather than
/// its verdict. Every turn of the grace naps. There are few of them, and as
/// yields they could all be over before a hop to the pool had been picked up —
/// so the grace is also at least ``HangBreaker/minimumGrace`` long, which gives
/// the pool's leg of the work that long too. That is a margin, not a guarantee:
/// a pool starved for longer still reads as stuck.
///
/// Giving up is reported here, with the turn count, the elapsed time and how
/// long the grace took: the caller's `#expect` says what was not true, and only
/// this can say whether the wait was served slowly, spun without being served,
/// or never really ran.
///
/// - Important: wait on an edge the code under test actually crosses. "A run
///   has started" is sound to observe from inside a refresh body, because the
///   run state is claimed before the body runs. "A run has ended" is not:
///   `RefreshAction.callAsFunction` clears that state after `await action()`
///   returns, with a suspension point in between, so the end has to be read
///   from the state itself (`isRunning`) or from a frame rendered after it.
@MainActor
func settle(
    until condition: @MainActor () -> Bool, timeout: Duration = HangBreaker.defaultTimeout
) async {
    var wait = HangBreaker(timeout: timeout)
    while !condition() {
        guard !wait.hasTripped else {
            // Say so. The caller's `#expect` reports what was not true; only
            // this knows whether the wait was served slowly, spun without being
            // served, or never really ran at all.
            Issue.record("settle(until:) gave up after \(wait.report())")
            return
        }
        let turn = wait.nextTurn()
        if wait.isOverdue || turn.isMultiple(of: 50) {
            // A deliberate nap, which `check-ratchets.py` counts: a
            // backoff, not a wait for anything, for the measured reason above.
            try? await Task.sleep(for: .milliseconds(1))
        } else {
            await Task.yield()
        }
    }
}

/// Gives work a test spawned a chance to run, for an assertion that it did NOT
/// happen — or to let work wind down when nothing is asserted after it.
///
/// A budget is sound here, and only here: the claim is that no edge is crossed,
/// so waiting too little can only make the assertion weaker — never make it
/// fail. An assertion that something DID happen needs ``settle(until:timeout:)``;
/// a budget there is the race this file exists to remove.
@MainActor
func yieldToSpawnedWork() async {
    for _ in 0..<20 { await Task.yield() }
}

/// Waits for every task `lifecycle` has started — a view's `.task`, an image's
/// load — to finish: the end of that work itself, rather than a sleep long
/// enough for it on a good day.
///
/// Only for tasks that end; one that loops until cancelled waits for ever.
@MainActor
func finishStartedTasks(of lifecycle: LifecycleManager) async {
    for task in lifecycle.startedTasksForTesting { await task.value }
}

#endif
