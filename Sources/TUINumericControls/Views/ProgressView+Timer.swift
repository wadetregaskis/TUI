//  🖥️ TUI — A Terminal UI framework for Swift
//  ProgressView+Timer.swift
//
//  SwiftUI's date-relative progress view: a bar that follows a timer interval
//  as the clock passes through it, and the default label that reads out the
//  time left (or gone).
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFoundation

/// What a ``ProgressView`` holds besides its fraction, in one byte.
struct ProgressFlags: OptionSet, Sendable {
    let rawValue: UInt8

    /// The fraction holds a value; without it the bar is indeterminate.
    static let determinate = Self(rawValue: 1 << 0)
    /// The bar follows a timer interval rather than a stored fraction.
    static let timer = Self(rawValue: 1 << 1)
    /// The timer counts down: the bar shows what is left of the interval.
    static let countsDown = Self(rawValue: 1 << 2)
}

/// One entry a second through a timer interval, then the interval's end, and
/// nothing after it.
///
/// A schedule starts its sequence at the entry a view should show (see
/// `TimelineView`): before the interval, its start; inside it, the last whole
/// second passed since the start; after it, its end — so a finished timer has
/// no entry after now and stops asking for frames.
struct TimerIntervalSchedule: TimelineSchedule, Sendable {
    /// The interval's bounds, as reference-date seconds.
    let start: Double
    let end: Double

    func entries(from startDate: Date, mode: Mode) -> Entries {
        let now = startDate.timeIntervalSinceReferenceDate
        var first = min(end, start + max(0, (now - start).rounded(.down)))
        // A start too far off for its whole seconds to land near now: from a
        // `Date` of -1.8e308, `start + (now - start)` came back hundreds of
        // millions of seconds short of now, and the timeline stepped a second
        // at a time up to it for thirteen minutes; from -infinity it is NaN.
        // Such an interval has no second boundaries to keep: count from now.
        if now >= start, !(abs(first - now) <= 1) { first = min(end, now) }
        return Entries(upcoming: first, end: end)
    }

    /// The whole seconds from the first entry, then the end.
    struct Entries: Sequence, IteratorProtocol, Sendable {
        var upcoming: Double?
        let end: Double

        mutating func next() -> Date? {
            guard let current = upcoming else { return nil }
            // Ends where a second does not move the date, as the periodic
            // schedule's entries do: past 2^53 s `current + 1` is `current`,
            // and a timeline looking for the first entry after now never
            // returned.
            let following = Swift.min(end, current + 1)
            upcoming = current < end && following > current ? following : nil
            return Date(timeIntervalSinceReferenceDate: current)
        }
    }
}

/// The default type of the current value label when used by a date-relative
/// progress view: the time left in the interval, or the time gone when the
/// view counts up — `0:42`, `12:05`, `1:02:03`.
nonisolated public struct DefaultDateProgressLabel: View {
    /// The interval's bounds, as reference-date seconds.
    let start: Double
    let end: Double

    /// Whether to show the time left rather than the time gone.
    let countsDown: Bool

    @MainActor public var body: some View {
        TimelineView(TimerIntervalSchedule(start: start, end: end)) { timeline in
            _LocalizedDateProgressText(seconds: seconds(at: timeline.date))
        }
    }

    /// The whole seconds left (counting down) or gone (counting up) at `date`.
    @MainActor private func seconds(at date: Date) -> Int {
        let now = min(end, max(start, date.timeIntervalSinceReferenceDate))
        // `Int(clamping:)`: an interval ending at +infinity reads infinitely
        // many seconds left, which `Int(_:)` trapped on (CONC-6).
        return Int(clamping: countsDown ? (end - now).rounded(.up) : (now - start).rounded(.down))
    }
}

private struct _LocalizedDateProgressText: View {
    let seconds: Int
    @Environment(\.locale) private var locale

    var body: some View {
        Text(verbatim: TimeSpan.clock(seconds: seconds, showsHours: true, locale: locale))
    }
}

// MARK: - Initialisers

extension ProgressView {
    /// A progress view following `timerInterval`, its other properties given.
    private init(
        timerInterval: ClosedRange<Date>, countsDown: Bool, label: Label?, currentValueLabel: CurrentValueLabel?
    ) {
        self.init(fractionCompleted: 0, style: .block, label: label, currentValueLabel: currentValueLabel)
        timerStart = timerInterval.lowerBound.timeIntervalSinceReferenceDate
        timerEnd = timerInterval.upperBound.timeIntervalSinceReferenceDate
        flags = countsDown ? [.determinate, .timer, .countsDown] : [.determinate, .timer]
    }

    /// Makes a progress view whose bar follows the clock from the start of
    /// `timerInterval` to its end, with a label and a current-value label of
    /// your own.
    ///
    /// The bar shows what is left of the interval when `countsDown`, and what
    /// has passed otherwise, moving once a second; it stops moving at the
    /// interval's end.
    ///
    /// - Parameters:
    ///   - timerInterval: When the bar starts and stops moving.
    ///   - countsDown: Whether the bar empties as time runs out (`true`, the
    ///     default) or fills as it passes (`false`).
    ///   - label: Says what the clock is timing.
    ///   - currentValueLabel: Shows how far along the interval is.
    public init(
        timerInterval: ClosedRange<Date>, countsDown: Bool = true, @ViewBuilder label: () -> Label,
        @ViewBuilder currentValueLabel: () -> CurrentValueLabel
    ) {
        self.init(
            timerInterval: timerInterval, countsDown: countsDown, label: label(),
            currentValueLabel: currentValueLabel())
    }
}

extension ProgressView where CurrentValueLabel == DefaultDateProgressLabel {
    /// Makes a progress view whose bar follows the clock across
    /// `timerInterval`, with a label of your own; the current-value label reads
    /// out the time left, or the time gone.
    ///
    /// - Parameters:
    ///   - timerInterval: When the bar starts and stops moving.
    ///   - countsDown: Whether the bar empties as time runs out (`true`, the
    ///     default) or fills as it passes (`false`).
    ///   - label: Says what the clock is timing.
    public init(timerInterval: ClosedRange<Date>, countsDown: Bool = true, @ViewBuilder label: () -> Label) {
        self.init(
            timerInterval: timerInterval, countsDown: countsDown, label: label(),
            currentValueLabel: DefaultDateProgressLabel(
                start: timerInterval.lowerBound.timeIntervalSinceReferenceDate,
                end: timerInterval.upperBound.timeIntervalSinceReferenceDate,
                countsDown: countsDown))
    }
}

extension ProgressView where Label == EmptyView, CurrentValueLabel == DefaultDateProgressLabel {
    /// Makes a progress view whose bar follows the clock across
    /// `timerInterval`; the current-value label reads out the time left, or the
    /// time gone.
    ///
    /// ```swift
    /// ProgressView(timerInterval: start...end)
    /// ```
    ///
    /// - Parameters:
    ///   - timerInterval: When the bar starts and stops moving.
    ///   - countsDown: Whether the bar empties as time runs out (`true`, the
    ///     default) or fills as it passes (`false`).
    public init(timerInterval: ClosedRange<Date>, countsDown: Bool = true) {
        self.init(
            timerInterval: timerInterval, countsDown: countsDown, label: nil,
            currentValueLabel: DefaultDateProgressLabel(
                start: timerInterval.lowerBound.timeIntervalSinceReferenceDate,
                end: timerInterval.upperBound.timeIntervalSinceReferenceDate,
                countsDown: countsDown))
    }
}
