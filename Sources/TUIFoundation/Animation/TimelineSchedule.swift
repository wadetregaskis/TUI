//  🖥️ TUI — A Terminal UI framework for Swift
//  TimelineSchedule.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUICore

// MARK: - Mode

/// How often a ``TimelineSchedule`` is being asked to supply entries.
///
/// SwiftUI uses `.lowFrequency` for a display that is showing the view in a
/// reduced-power always-on state, where an animation rate would be wasted. A
/// terminal has no such state — the run loop is either running and rendering on
/// demand, or suspended (Ctrl-Z) and rendering nothing at all — so ``TimelineView``
/// always asks for ``normal``. The mode is still honoured by every schedule
/// here, because a schedule is a value anyone may query directly.
public enum TimelineScheduleMode: Sendable {
    /// The schedule's ordinary rate.
    case normal

    /// A reduced rate for a low-power display. Schedules that exist only to
    /// drive an animation (``AnimationTimelineSchedule``) supply no entries at
    /// all in this mode.
    case lowFrequency
}

// MARK: - Protocol

/// A sequence of dates at which a ``TimelineView`` updates.
///
/// Conform your own type to schedule updates on any rule you like; the built-in
/// schedules cover the common ones (``TimelineSchedule/everyMinute``,
/// ``TimelineSchedule/periodic(from:by:)``, ``TimelineSchedule/explicit(_:)``,
/// ``TimelineSchedule/animation``).
///
/// ## Writing a schedule
///
/// ``entries(from:mode:)`` returns the dates **at and after** the moment the
/// view is asking about, in ascending order. The first entry is the one the
/// view displays *now*, so a schedule normally starts it at or before
/// `startDate` — ``EveryMinuteTimelineSchedule`` starts at the top of the
/// minute containing `startDate`, which is the minute a clock should be showing.
/// Each later entry becomes the moment the view next re-renders.
///
/// The view asks for them once, when it appears, and again only when it is given
/// a schedule with another value; it then reads them one at a time as each comes
/// due. So the sequence may be infinite, and a schedule can count from
/// `startDate`:
///
/// ```swift
/// struct Countdown: TimelineSchedule {
///     func entries(from startDate: Date, mode: Mode) -> [Date] {
///         [0, 1, 3].map { startDate.addingTimeInterval($0) }
///     }
/// }
/// ```
public protocol TimelineSchedule {
    /// The sequence of dates this schedule produces.
    associatedtype Entries: Sequence where Entries.Element == Date

    /// A convenience so conformers can spell the mode as `Self.Mode`.
    typealias Mode = TimelineScheduleMode

    /// The dates at and after `startDate` at which a view following this
    /// schedule should update, in ascending order.
    func entries(from startDate: Date, mode: Self.Mode) -> Entries
}

// MARK: - Periodic

/// A schedule that fires at a fixed interval, on a lattice anchored at a date.
///
/// Create one with ``TimelineSchedule/periodic(from:by:)``.
public struct PeriodicTimelineSchedule: TimelineSchedule, Sendable {
    /// The dates of a ``PeriodicTimelineSchedule``: an unbounded arithmetic
    /// sequence of instants one `interval` apart — or, for an interval too
    /// small to move a `Date`, that one instant.
    public struct Entries: Sequence, IteratorProtocol, Sendable {
        private var upcoming: Date?
        private let interval: TimeInterval

        init(first: Date, interval: TimeInterval) {
            self.upcoming = first
            self.interval = interval
        }

        public mutating func next() -> Date? {
            guard let current = upcoming else { return nil }
            // A step that does not move the date — an interval of 1e-300 s,
            // absorbed by a `Date`'s precision, or none at all — would hand
            // out this entry forever, and a timeline looks for the first one
            // after now: the sequence ends instead. A NaN date is never later.
            let following = current.addingTimeInterval(interval)
            upcoming = following > current ? following : nil
            return current
        }
    }

    private let anchor: Date
    private let interval: TimeInterval

    // Until 2026-10-29 a non-positive interval was a `precondition`, kept
    // deliberately against the hang. It stopped the app instead, on an
    // interval an app may well compute from data, and it guarded neither of
    // the intervals that DID hang `TimelineView` (`.infinity`, whose
    // lattice's first date was NaN, and 1e-300 s). Open for the owner's
    // ruling, 2026-10-29.
    /// Creates a schedule that fires at `startDate` and every `interval`
    /// seconds either side of it.
    ///
    /// - Parameters:
    ///   - startDate: The instant the lattice is anchored to. The lattice
    ///     extends backwards from it too, so a schedule anchored in the past
    ///     still has an entry to show right now.
    ///   - interval: The seconds between entries. One that is not a positive,
    ///     finite number of seconds — zero, negative, NaN or infinite — has no
    ///     lattice to step along, and the schedule is the one entry
    ///     `startDate`.
    ///
    /// A schedule that never advances would be asked for its next entry
    /// forever, an unrecoverable hang in a terminal app. So an interval with
    /// no lattice is taken as one entry, and ``Entries`` ends where a step
    /// does not move the date — as with `.infinity`, or 1e-300 s, too small
    /// to move a `Date`. Nothing hangs, and nothing stops the app.
    public init(from startDate: Date, by interval: TimeInterval) {
        self.anchor = startDate
        self.interval = interval > 0 && interval.isFinite ? interval : 0
    }

    /// Returns the periodic entries starting at the lattice point at or before `startDate` (or below the anchor if it is in the future).
    public func entries(from startDate: Date, mode: TimelineScheduleMode) -> Entries {
        // The lattice point nearest `startDate` from below — or, when the anchor
        // is still in the future, the one below the anchor. That second case is
        // the truncation SwiftUI performs (measured), rather than a floor: with
        // an anchor 7 s away and a 5 s interval, the sequence starts 2 s away and
        // not 3 s ago.
        guard interval > 0 else { return Entries(first: anchor, interval: 0) }
        let steps = (startDate.timeIntervalSince(anchor) / interval).rounded(.towardZero)
        return Entries(first: anchor.addingTimeInterval(steps * interval), interval: interval)
    }
}

// MARK: - Every minute

/// A schedule that fires at the top of every minute.
///
/// Create one with ``TimelineSchedule/everyMinute``. The entry a view starts on
/// is the top of the minute it is *in*, so a clock renders the current minute
/// immediately rather than showing the previous one until the boundary.
public struct EveryMinuteTimelineSchedule: TimelineSchedule, Sendable {
    /// The dates of an ``EveryMinuteTimelineSchedule``: every minute boundary
    /// from the one containing the start date onwards.
    public typealias Entries = PeriodicTimelineSchedule.Entries

    private static let minute: TimeInterval = 60

    /// Creates the schedule.
    public init() {}

    /// Returns minute-boundary entries starting at the top of the minute containing `startDate`.
    public func entries(from startDate: Date, mode: TimelineScheduleMode) -> Entries {
        // Floored in reference-date seconds, whose zero is itself a minute
        // boundary — so this is the top of the wall-clock minute in any time
        // zone offset by a whole number of minutes.
        let seconds = startDate.timeIntervalSinceReferenceDate
        let floored = (seconds / Self.minute).rounded(.down) * Self.minute
        return Entries(
            first: Date(timeIntervalSinceReferenceDate: floored), interval: Self.minute)
    }
}

// MARK: - Explicit

/// A schedule of dates you supply.
///
/// Create one with ``TimelineSchedule/explicit(_:)``. The dates must be in
/// ascending order. They are handed to the view exactly as given, any that
/// have already passed included. The view updates as each date arrives, with
/// that date as its context's, and once the last one is behind it, the view
/// stops updating. A view that appears part-way through the dates starts on
/// the latest one that has passed; one that appears before them all, or after
/// them all, starts as SwiftUI's does: on the first date, or, of three or more
/// that have all passed, on the last but one.
public struct ExplicitTimelineSchedule<Entries: Sequence>: TimelineSchedule
where Entries.Element == Date {
    private let dates: Entries

    /// Creates a schedule from a sequence of dates in ascending order.
    public init(_ dates: Entries) {
        self.dates = dates
    }

    /// Returns the supplied sequence of dates verbatim, ignoring `startDate` and `mode`.
    public func entries(from startDate: Date, mode: TimelineScheduleMode) -> Entries {
        dates
    }
}

/// A schedule whose ``TimelineSchedule/entries(from:mode:)`` answers the same
/// dates wherever it is asked from, so its first is not the entry a view
/// should be showing: the view keeps its place among them itself.
protocol ListedTimelineSchedule {}

extension ExplicitTimelineSchedule: ListedTimelineSchedule {}

/// A schedule whose entries count from an anchor of its own, so its first is
/// the entry a view should be showing wherever it is asked from. An app's own
/// schedule promises no such thing (`HeldCustomEntries`).
protocol AnchoredTimelineSchedule {}

extension PeriodicTimelineSchedule: AnchoredTimelineSchedule {}
extension EveryMinuteTimelineSchedule: AnchoredTimelineSchedule {}

// MARK: - Animation

/// A schedule that fires as fast as the app draws, for driving an animation
/// from the current time.
///
/// Create one with ``TimelineSchedule/animation`` or
/// ``TimelineSchedule/animation(minimumInterval:paused:)``.
///
/// SwiftUI paces this from the display's refresh rate. A terminal has no
/// equivalent to ask, so the default here is 60 Hz — the default of
/// `App.maxFrameRate`, which is also the ceiling the run loop would coalesce a
/// faster request down to. Give `minimumInterval` explicitly to ask for less.
///
/// A ``TimelineView`` following this schedule is re-rendered at the instants its
/// frames of 1/60 s begin: every tick by default, or every so many ticks as the
/// minimum interval rounds up to. Those are the instants the framework's other
/// animations change at, so a timeline beside a spinner or a progress bar shares
/// their renders rather than adding its own between them. The dates the content
/// sees are unchanged: the first is the date of the render.
public struct AnimationTimelineSchedule: TimelineSchedule, Sendable {
    /// The dates of an ``AnimationTimelineSchedule``: instants one interval
    /// apart from the start date, or none at all when the schedule is paused or
    /// the display is running at a reduced rate.
    public struct Entries: Sequence, IteratorProtocol, Sendable {
        private var upcoming: Date?
        private let interval: TimeInterval

        init(first: Date?, interval: TimeInterval) {
            self.upcoming = first
            self.interval = interval
        }

        public mutating func next() -> Date? {
            guard let date = upcoming else { return nil }
            // Ends where a step does not move the date, as the periodic
            // schedule's entries do: an app iterating them by hand would
            // otherwise be handed this one forever.
            let following = date.addingTimeInterval(interval)
            upcoming = following > date ? following : nil
            return date
        }
    }

    /// The rate used when no `minimumInterval` is given: `App.maxFrameRate`'s
    /// default of 60 FPS.
    private static let defaultInterval: TimeInterval = 1.0 / 60.0

    private let minimumInterval: Double?
    private let paused: Bool

    /// Creates a schedule that fires at the app's frame rate, or no faster than
    /// `minimumInterval` when one is given.
    ///
    /// - Parameters:
    ///   - minimumInterval: The shortest interval between entries, in seconds.
    ///     `nil` (the default) and any non-positive value mean the app's frame
    ///     rate.
    ///   - paused: Whether the schedule is stopped. A paused schedule supplies
    ///     no entries, so a view following it renders once and then sits still
    ///     until something else changes.
    public init(minimumInterval: Double? = nil, paused: Bool = false) {
        self.minimumInterval = minimumInterval
        self.paused = paused
    }

    /// How many ticks of 1/60 s apart a view following this schedule is woken:
    /// the fewest whole ticks no shorter than the minimum interval, and 1 for the
    /// default rate. `nil` when paused, which is never woken.
    ///
    /// The run loop wakes the view where the next multiple of this many ticks
    /// begins, rather than an interval after each render, so its renders land
    /// on the lattice every other animation of whole ticks steps on. The entries
    /// the content sees still start at the render's date, as SwiftUI's do.
    /// Rounded up, less a billionth of a tick of slack for a `Double` like 0.1 s
    /// (6.000…1 ticks), so a view is never woken sooner than it asked; a duration
    /// too long for an `Int` of ticks is `Int32.max` of them.
    var frameTicks: Int? {
        guard !paused else { return nil }
        guard let interval = minimumInterval, interval > 0 else { return 1 }
        let ticks = (interval * Double(AnimationClock.ticksPerSecond) - 1e-9).rounded(.up)
        guard ticks < Double(Int32.max) else { return Int(Int32.max) }
        return max(1, Int(ticks))
    }

    /// Returns entries spaced by at least one 60 Hz frame tick from `startDate`, or an empty sequence when paused or in ``TimelineScheduleMode/lowFrequency``.
    public func entries(from startDate: Date, mode: TimelineScheduleMode) -> Entries {
        // At least one tick of 1/60 s, the shortest wait `frameTicks` paces the
        // view at anyway. An interval below a `Date`'s resolution today (about
        // 6e-8 s; `.animation(minimumInterval: 1e-9)`) handed out the start
        // date forever, and `TimelineView`, looking for the first entry after
        // now, never returned from its first render (hunt 11-20, FENV-3).
        let interval = max(
            AnimationClock.seconds(forTicks: 1),
            (minimumInterval.map { $0 > 0 ? $0 : Self.defaultInterval }) ?? Self.defaultInterval)
        // Paused, or a display too slow to be worth animating on: no entries at
        // all. The view still renders once, at the date it asked about.
        let stopped = paused || mode == .lowFrequency
        return Entries(first: stopped ? nil : startDate, interval: interval)
    }
}

// MARK: - Factories

extension TimelineSchedule where Self == PeriodicTimelineSchedule {
    /// A schedule that fires every `interval` seconds, on a lattice anchored at
    /// `startDate`.
    public static func periodic(
        from startDate: Date, by interval: TimeInterval
    ) -> PeriodicTimelineSchedule {
        PeriodicTimelineSchedule(from: startDate, by: interval)
    }
}

extension TimelineSchedule where Self == EveryMinuteTimelineSchedule {
    /// A schedule that fires at the top of every minute.
    public static var everyMinute: EveryMinuteTimelineSchedule {
        EveryMinuteTimelineSchedule()
    }
}

extension TimelineSchedule {
    /// A schedule of the dates you supply, in ascending order.
    public static func explicit<S>(_ dates: S) -> ExplicitTimelineSchedule<S>
    where Self == ExplicitTimelineSchedule<S>, S: Sequence, S.Element == Date {
        ExplicitTimelineSchedule(dates)
    }
}

extension TimelineSchedule where Self == AnimationTimelineSchedule {
    /// A schedule that fires at the app's frame rate.
    public static var animation: AnimationTimelineSchedule {
        AnimationTimelineSchedule()
    }

    /// A schedule that fires at the app's frame rate, no faster than
    /// `minimumInterval`, and not at all while `paused`.
    public static func animation(
        minimumInterval: Double? = nil, paused: Bool = false
    ) -> AnimationTimelineSchedule {
        AnimationTimelineSchedule(minimumInterval: minimumInterval, paused: paused)
    }
}
