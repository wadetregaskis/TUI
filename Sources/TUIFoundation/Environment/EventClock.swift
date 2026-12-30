//  🖥️ TUI — A Terminal UI framework for Swift
//  EventClock.swift
//
//  The clock input arrives on, for an app that times the pause between two
//  events, as TUI's own type select does.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

// MARK: - Event Clock

/// The clock an app's input arrives on, for measuring the time between two
/// events: the pause that starts a typed name again, a second press soon after
/// a first.
///
/// Read it from the environment, and ask it for ``now`` as each event comes:
///
/// ```swift
/// @Environment(\.eventClock) private var eventClock
/// @State private var typed = ""
/// @State private var lastKey: EventClock.Instant?
///
/// var body: some View {
///     list
///         .focusable()
///         .onKeyPress(characters: .letters) { press in
///             let now = eventClock.now
///             if let lastKey, now - lastKey > .seconds(1) { typed = "" }
///             lastKey = now
///             typed += press.characters
///             return .handled
///         }
/// }
/// ```
///
/// In a running app it keeps the machine's time, and stops while the machine
/// sleeps. In a `TestApp` it moves only as the test moves it, with
/// `advance(by:)`: two keys pressed one after the other are no time apart
/// however busy the machine is. Timed with `ContinuousClock` or `Date`, a test
/// would see whatever time its machine took to draw between them.
///
/// It says how much time has passed, and not what time it is: for that, and for
/// what should change as time goes by, use a ``TimelineView``.
///
/// TUI-specific: SwiftUI has no such value.
public struct EventClock {
    /// A moment on an ``EventClock``.
    ///
    /// Only moments of one app's clock can be compared.
    public struct Instant: InstantProtocol, Sendable {
        /// On the clock events are timed on.
        fileprivate let nanoseconds: Int64

        /// Returns the instant `duration` after this one on the event clock.
        public func advanced(by duration: Duration) -> Self {
            let (seconds, attoseconds) = duration.components
            return Self(nanoseconds: nanoseconds &+ seconds &* 1_000_000_000 &+ attoseconds / 1_000_000_000)
        }

        /// Returns the signed duration from this instant to `other`.
        public func duration(to other: Self) -> Duration {
            .nanoseconds(other.nanoseconds - nanoseconds)
        }

        /// Returns whether `lhs` occurred before `rhs` on the same app's event clock.
        public static func < (lhs: Self, rhs: Self) -> Bool {
            lhs.nanoseconds < rhs.nanoseconds
        }

        // The arithmetic `ContinuousClock.Instant` has, which `InstantProtocol` gives nobody.
        /// The time from `rhs` to `lhs`.
        public static func - (lhs: Self, rhs: Self) -> Duration {
            rhs.duration(to: lhs)
        }

        /// The moment `rhs` after `lhs`.
        public static func + (lhs: Self, rhs: Duration) -> Self {
            lhs.advanced(by: rhs)
        }

        /// The moment `rhs` before `lhs`.
        public static func - (lhs: Self, rhs: Duration) -> Self {
            lhs.advanced(by: .zero - rhs)
        }
    }

    private let read: () -> UInt64

    /// The clock `read` tells in nanoseconds, or the machine's where there is none.
    package init(nanoseconds read: (() -> UInt64)?) {
        self.read = read ?? { MonotonicClock.nowNanoseconds }
    }

    /// The moment it is now.
    @MainActor public var now: Instant {
        Instant(nanoseconds: Int64(clamping: read()))
    }
}

// MARK: - Environment

extension EnvironmentValues {
    /// The clock this app's input arrives on, for measuring the time between
    /// two events. See ``EventClock``.
    ///
    /// Read-only: every view of an app reads the one clock.
    public var eventClock: EventClock {
        EventClock(nanoseconds: eventClockNanos)
    }
}
