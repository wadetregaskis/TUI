//  🖥️ TUI — A Terminal UI framework for Swift
//  TimeDataSource.swift
//
//  `TimeDataSource`: a value that is a function of the clock — now, the span
//  since or until a date, the offset to one — for `Text(_:format:)` to show
//  and keep up to date.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

/// A source of time related data — mirrors SwiftUI's `TimeDataSource`.
///
/// Hand one to `Text(_:format:)` with a `DiscreteFormatStyle` and the text
/// shows the source's value at each frame,
/// asking the run loop for a frame only when the format's output changes:
///
/// ```swift
/// Text(.currentDate, format: .offset(to: startDate))
/// Text(.durationOffset(to: startDate), format: .time(pattern: .minuteSecond))
/// ```
public struct TimeDataSource<Value>: Sendable {
    /// Which source this is: what equality compares.
    enum Kind: Hashable, Sendable {
        case currentDate
        case dateRangeEnding(at: Date)
        case dateRangeStarting(at: Date)
        case durationOffset(to: Date)
    }

    let kind: Kind

    /// The value at an instant.
    let read: @Sendable (Date) -> Value

    /// The instant at which the source reads `value` — how a format's next
    /// input becomes the next instant to draw.
    let instant: @Sendable (Value) -> Date

    /// Whether the value grows as time passes (so the format's next input is
    /// the one `after` the current one) or shrinks.
    let risesWithTime: Bool
}

extension TimeDataSource where Value == Date {
    /// The time now, read afresh each time the source is read.
    public static var currentDate: TimeDataSource<Date> {
        TimeDataSource(kind: .currentDate, read: { $0 }, instant: { $0 }, risesWithTime: true)
    }
}

extension TimeDataSource where Value == Range<Date> {
    /// The time left until `date`: the range from now, or from `date` once it
    /// has passed, up to `date` — `min(date, Date.now)..<date`.
    ///
    /// - Parameter date: The end of the range.
    public static func dateRange(endingAt date: Date) -> TimeDataSource<Range<Date>> {
        TimeDataSource(
            kind: .dateRangeEnding(at: date),
            read: { now in
                let end = date.orIfNoNumber(now)
                return min(end, now)..<end
            },
            instant: { date.addingTimeInterval(-$0.upperBound.timeIntervalSince($0.lowerBound)) },
            risesWithTime: false)
    }

    /// The time gone since `date`: the range from `date` up to now, or empty
    /// while `date` is still ahead — `date..<max(date, Date.now)`.
    ///
    /// - Parameter date: The start of the range.
    public static func dateRange(startingAt date: Date) -> TimeDataSource<Range<Date>> {
        TimeDataSource(
            kind: .dateRangeStarting(at: date),
            read: { now in
                let start = date.orIfNoNumber(now)
                return start..<max(start, now)
            },
            instant: { date.addingTimeInterval($0.upperBound.timeIntervalSince($0.lowerBound)) },
            risesWithTime: true)
    }
}

extension TimeDataSource where Value == Duration {
    /// A time data source that produces the offset between `Date.now` and the
    /// given `date` as a `Duration`: positive once `date` has passed.
    ///
    /// - Parameter date: The date the offset is measured from.
    public static func durationOffset(to date: Date) -> TimeDataSource<Duration> {
        TimeDataSource(
            kind: .durationOffset(to: date), read: { Self.duration($0.timeIntervalSince(date)) },
            instant: { offset in
                let parts = offset.components
                return date.addingTimeInterval(Double(parts.seconds) + Double(parts.attoseconds) / 1e18)
            },
            risesWithTime: true)
    }

    /// `seconds` as a `Duration`, held to what one can carry and a format can
    /// spell: an estimate of `remaining / rate` with a rate of 0 is a date at
    /// an infinity, or no number at all, and `Duration` traps on either. No
    /// number is no time.
    private static func duration(_ seconds: TimeInterval) -> Duration {
        let longest = 9e15  // 285 million years, as long as `TimeSpan` spells.
        return .seconds(seconds.isNaN ? 0 : min(max(seconds, -longest), longest))
    }
}

extension Date {
    /// This date, or `now` where it is no number, which no range can end at.
    fileprivate func orIfNoNumber(_ now: Date) -> Date {
        timeIntervalSinceReferenceDate.isNaN ? now : self
    }
}
