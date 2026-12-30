//  🖥️ TUI — A Terminal UI framework for Swift
//  TestClock.swift
//
//  A clock a test moves by hand, for the waits a view's own code makes.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Synchronization

/// A `Clock` whose time passes only when a test says, for the waits a view's own
/// code makes.
///
/// ``TestApp/advance(by:)`` moves what the frames read, but a `Task.sleep` in a
/// `.task` sleeps on the machine's clock, which nothing can hurry. So have the
/// view sleep on a clock it is given, the real one in the app and this one in a
/// test:
///
/// ```swift
/// struct Ticker<C: Clock<Duration>>: View {
///     let clock: C
///     @State private var ticks = 0
///
///     var body: some View {
///         Text("Ticks: \(ticks)").task {
///             while let _ = try? await clock.sleep(for: .seconds(1)) { ticks += 1 }
///         }
///     }
/// }
///
/// @MainActor
/// @Test func ticks() async throws {
///     let clock = TestClock()
///     let app = TestApp { Ticker(clock: clock) }
///     try await app.wait(until: { clock.sleepers == 1 })
///     clock.advance(by: .seconds(1))
///     try await app.wait(for: "Ticks: 1")
/// }
/// ```
public final class TestClock: Clock {
    /// A reading of a ``TestClock``.
    public struct Instant: InstantProtocol {
        fileprivate var offset: Duration

        /// Returns the instant `duration` after this one on the test clock.
        public func advanced(by duration: Duration) -> Self { Self(offset: offset + duration) }
        /// Returns the signed duration from this instant to `other`.
        public func duration(to other: Self) -> Duration { other.offset - offset }
        // Not `<`: an explicit `<` is one more overload in every `a < b` an importer type-checks (Q-API-1, 2026-12-13).
        @_implements(Comparable, <(_:_:))
        public static func _isLess(_ lhs: Self, _ rhs: Self) -> Bool { lhs.offset < rhs.offset }
    }

    /// A task asleep on the clock.
    private struct Sleeper {
        let id: Int
        let deadline: Instant
        let continuation: CheckedContinuation<Void, any Error>
    }

    /// What the clock knows.
    private struct State {
        var reading = Instant(offset: .zero)
        var asleep: [Sleeper] = []
        var nextSleeperID = 0
    }

    private let state = Mutex(State())

    /// Creates a clock reading zero.
    public init() {}

    /// The clock's reading.
    public var now: Instant { state.withLock { $0.reading } }

    /// The clock has no resolution to speak of: it reads what it was told.
    public var minimumResolution: Duration { .nanoseconds(1) }

    /// How many tasks are asleep on the clock, for a test that must not move it
    /// until a task has gone to sleep.
    public var sleepers: Int { state.withLock { $0.asleep.count } }

    /// Sleeps until the clock reads `deadline`, which is at once if it already
    /// has, or until the task is cancelled, which throws `CancellationError`.
    public func sleep(until deadline: Instant, tolerance: Duration? = nil) async throws {
        let id = state.withLock { state in
            state.nextSleeperID &+= 1
            return state.nextSleeperID
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                let cancelledBeforeEnqueue = Task.isCancelled
                let isDue: Bool? = state.withLock { state in
                    if cancelledBeforeEnqueue { return nil }
                    guard state.reading < deadline else { return true }
                    state.asleep.append(Sleeper(id: id, deadline: deadline, continuation: continuation))
                    return false
                }
                switch isDue {
                case nil:
                    continuation.resume(throwing: CancellationError())
                case true:
                    continuation.resume()
                case false:
                    if Task.isCancelled { wake(id, with: .failure(CancellationError())) }
                }
            }
        } onCancel: {
            wake(id, with: .failure(CancellationError()))
        }
    }

    /// Moves the clock on by `duration`, and wakes every task whose time has come.
    ///
    /// A task that wakes runs when it gets its turn, which on the main actor is
    /// when your test next suspends, so wait for what it does with
    /// ``TestApp/wait(for:timeout:)``.
    ///
    /// The clock moves in one step, so a task that sleeps again and again — the
    /// `Ticker` above, once a second — wakes once however far it moves: it
    /// runs after this returns, and its next sleep starts from the new
    /// reading. `advance(by: .seconds(3))` is one tick, not three. Move such a
    /// clock a period at a time, waiting for the task to sleep again between:
    ///
    /// ```swift
    /// for tick in 1...3 {
    ///     try await app.wait(until: { clock.sleepers == 1 })
    ///     clock.advance(by: .seconds(1))
    ///     try await app.wait(for: "Ticks: \(tick)")
    /// }
    /// ```
    ///
    /// ``TestApp/advance(by:)`` does not have this to say: it draws every
    /// frame the app asks for on its way, at the instant each asked for.
    public func advance(by duration: Duration) {
        let due = state.withLock { state in
            state.reading = state.reading.advanced(by: duration)
            let now = state.reading
            let due = state.asleep.filter { $0.deadline <= now }
            state.asleep.removeAll { $0.deadline <= now }
            return due.sorted { $0.deadline < $1.deadline }
        }
        for sleeper in due { sleeper.continuation.resume() }
    }

    /// Wakes one sleeper, if it is still asleep.
    private func wake(_ id: Int, with result: Result<Void, any Error>) {
        let sleeper = state.withLock { state -> Sleeper? in
            guard let index = state.asleep.firstIndex(where: { $0.id == id }) else { return nil }
            return state.asleep.remove(at: index)
        }
        sleeper?.continuation.resume(with: result)
    }
}
