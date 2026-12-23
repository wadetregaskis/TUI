//  🖥️ TUI — A Terminal UI framework for Swift
//  DateFieldModel.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUICore
import TUIFoundation

// MARK: - Date Field Model

/// The pure calendar math behind ``DatePicker`` — no state, no rendering, fully
/// unit-testable.
///
/// It lays a `Date` out as an ordered list of editable components (year, month,
/// day, hour, minute) plus inert separators, and adjusts a single component with
/// in-field wrapping (no carry between fields — macOS spinner behaviour) followed
/// by a clamp to the optional allowed range.
///
/// A fixed zero-padded numeric format is used deliberately (not a locale
/// `DateFormatter`) so component column widths stay stable and typing is
/// deterministic — the caret model depends on it. So `\.locale` does NOT reach
/// the field: what it would change is the presentation, and the presentation is
/// pinned on purpose.
///
/// The `calendar` does reach it, and carries the zone: ``DatePicker`` builds
/// this from `\.calendar` with `\.timeZone` set on it, so the arithmetic below —
/// which months a year has, how long this one is, what instant a component edit
/// produces — happens in the subtree's calendar and zone rather than the
/// machine's.
struct DateFieldModel {
    /// An editable date/time component.
    enum Kind: Equatable {
        case year, month, day, hour, minute
    }

    /// One laid-out piece of the field: an editable component (`kind != nil`) or
    /// an inert separator, with its absolute column span.
    struct Cell: Equatable {
        let text: String
        let kind: Kind?
        let columns: Range<Int>
    }

    let calendar: Calendar
    let components: DatePickerComponents
    let range: ClosedRange<Date>?

    init(calendar: Calendar = .current, components: DatePickerComponents, range: ClosedRange<Date>?) {
        self.calendar = calendar
        self.components = components
        self.range = range
    }

    /// The editable components in display order. An empty component set falls
    /// back to the date components so the field is never empty.
    func orderedKinds() -> [Kind] {
        let resolved = components.isEmpty ? DatePickerComponents.date : components
        var kinds: [Kind] = []
        if resolved.contains(.date) { kinds += [.year, .month, .day] }
        if resolved.contains(.hourAndMinute) { kinds += [.hour, .minute] }
        return kinds.isEmpty ? [.year, .month, .day] : kinds
    }

    /// The number of digit columns a component occupies (year is 4, the rest 2).
    func width(_ kind: Kind) -> Int { kind == .year ? 4 : 2 }

    /// How far Page Up / Page Down moves a component — the coarse step to
    /// Up/Down's fine one.
    ///
    /// A quarter of the next larger unit, which is the step people already
    /// think in: a quarter-hour, a quarter-day, a quarter-year. The day is the
    /// exception, because a quarter-month is not a unit anyone uses and a week
    /// is; and the year has no larger unit to take a quarter of, so it moves by
    /// a decade.
    func pageStep(_ kind: Kind) -> Int {
        switch kind {
        case .year: return 10  // a decade
        case .month: return 3  // a quarter
        case .day: return 7  // a week
        case .hour: return 6  // a quarter of a day
        case .minute: return 15  // a quarter of an hour
        }
    }

    /// The values a component can hold, which is where Home and End send it.
    ///
    /// The day's upper bound depends on the month it is in, so this is asked of
    /// a *date*, not of a kind alone. These are the component's own limits; the
    /// resulting date is still clamped to any `in:` range, so a bounded picker's
    /// End lands on the range's edge rather than on 9999.
    func fieldBounds(_ kind: Kind, of date: Date) -> ClosedRange<Int> {
        switch kind {
        case .year: return 1...9999
        case .month: return monthBounds(of: date)
        case .day:
            let parts = calendar.dateComponents([.era, .year, .month], from: date)
            return 1...daysInMonth(of: parts)
        case .hour: return 0...23
        case .minute: return 0...59
        }
    }

    /// The integer value of a component within `date`.
    func value(_ kind: Kind, of date: Date) -> Int {
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        switch kind {
        case .year: return parts.year ?? 2000
        case .month: return parts.month ?? 1
        case .day: return parts.day ?? 1
        case .hour: return parts.hour ?? 0
        case .minute: return parts.minute ?? 0
        }
    }

    /// The zero-padded text of a component within `date`.
    func text(_ kind: Kind, of date: Date) -> String {
        value(kind, of: date).digits(width: kind == .year ? 4 : 2)
    }

    /// The laid-out cells of the field, with absolute column ranges.
    /// `heldYear` stands in the year's place while one is half typed
    /// (``DatePickerHandler/heldYear``).
    func cells(date: Date, activeIndex: Int, heldYear: String? = nil) -> [Cell] {
        let kinds = orderedKinds()
        var cells: [Cell] = []
        var column = 0
        for (index, kind) in kinds.enumerated() {
            let held = kind == .year ? heldYear : nil
            let text = held ?? text(kind, of: date)
            cells.append(Cell(text: text, kind: kind, columns: column..<(column + text.count)))
            column += text.count
            if index < kinds.count - 1 {
                let separator = self.separator(after: kind, before: kinds[index + 1])
                cells.append(Cell(text: separator, kind: nil, columns: column..<(column + separator.count)))
                column += separator.count
            }
        }
        return cells
    }

    private func separator(after kind: Kind, before next: Kind) -> String {
        switch (kind, next) {
        case (.year, .month), (.month, .day): return "-"
        case (.hour, .minute): return ":"
        default: return " "  // between the date group and the time group
        }
    }

    // MARK: - Editing

    /// Adjusts one component by `delta`, wrapping within the field (no carry),
    /// re-clamping the day to the resulting month, then clamping the whole date
    /// to the allowed range.
    ///
    /// A value the calendar does not have that day is stepped past, the same
    /// way, rather than given back: the hour a daylight-saving change skips
    /// (2:30 on 8 March 2026 in Los Angeles, which `Calendar.date(from:)`
    /// answers with 3:30) or the month 6 a common Hebrew year lacks (answered
    /// with 7). Given back, it stuck the field: every further Down asked for the
    /// same missing value and got the same date. At most a field's worth of
    /// values are tried; past them, the first answer stands. The year is not
    /// stepped past, having no wrap to bound the search.
    func adjusted(date: Date, kind: Kind, by delta: Int) -> Date {
        let parts = editableParts(of: date)
        let tries = kind == .year || delta == 0 ? 1 : fieldSize(kind, of: date, parts: parts)
        var first: Date?
        var step = delta
        for _ in 0..<tries {
            let (edited, asked) = stepped(parts, kind: kind, by: step, from: date)
            let result = rebuilt(edited) ?? date
            if value(kind, of: result) == asked { return clamp(result) }
            if first == nil { first = result }
            step += delta.signum()
        }
        return clamp(first ?? date)
    }

    /// `parts` with `kind` moved `delta` within its field, and the value asked
    /// of it.
    private func stepped(
        _ parts: DateComponents, kind: Kind, by delta: Int, from date: Date
    ) -> (parts: DateComponents, asked: Int) {
        var parts = parts
        let asked: Int
        switch kind {
        case .year:
            asked = min(9999, max(1, (parts.year ?? 2000) + delta))
            parts.year = asked
        case .month:
            let months = monthBounds(of: date)
            asked = wrap((parts.month ?? 1) + delta, months.lowerBound, months.upperBound)
            parts.month = asked
        case .day:
            let days = daysInMonth(of: parts)
            asked = wrap((parts.day ?? 1) + delta, 1, days)
            parts.day = asked
        case .hour:
            asked = wrap((parts.hour ?? 0) + delta, 0, 23)
            parts.hour = asked
        case .minute:
            asked = wrap((parts.minute ?? 0) + delta, 0, 59)
            parts.minute = asked
        }
        return (parts, asked)
    }

    /// How many values `kind`'s field holds around `date`: the most an edit
    /// steps past.
    private func fieldSize(_ kind: Kind, of date: Date, parts: DateComponents) -> Int {
        switch kind {
        case .year: 1
        case .month: monthBounds(of: date).count
        case .day: daysInMonth(of: parts)
        case .hour: 24
        case .minute: 60
        }
    }

    /// Sets one component to an explicit value (from typed digits), clamping the
    /// value into its field range and the date into the allowed range.
    func setting(date: Date, kind: Kind, to raw: Int) -> Date {
        var parts = editableParts(of: date)
        switch kind {
        case .year: parts.year = min(9999, max(1, raw))
        case .month:
            let months = monthBounds(of: date)
            parts.month = min(months.upperBound, max(months.lowerBound, raw))
        case .day:
            let days = daysInMonth(of: parts)
            parts.day = min(days, max(1, raw))
        case .hour: parts.hour = min(23, max(0, raw))
        case .minute: parts.minute = min(59, max(0, raw))
        }
        return rebuild(parts, fallback: date)
    }

    /// Clamps a date into the allowed range (a no-op when unbounded).
    func clamp(_ date: Date) -> Date {
        guard let range else { return date }
        return min(max(date, range.lowerBound), range.upperBound)
    }

    // MARK: - Helpers

    // Measured: `Tools/SwiftUIProbes/Bug-hunt parity items (1116B)/datefields.swift`.
    /// The date's components down to the nanosecond, with its era: an edit
    /// changes the field edited and keeps every component the field does not
    /// show, as SwiftUI's picker keeps the seconds and their fraction through
    /// an hour or a day step. Asked for to the minute, the rebuilt date lost
    /// its seconds on every edit.
    private func editableParts(of date: Date) -> DateComponents {
        calendar.dateComponents([.era, .year, .month, .day, .hour, .minute, .second, .nanosecond], from: date)
    }

    /// Re-derives the day for its (possibly changed) month, rebuilds the date,
    /// and clamps to the range.
    private func rebuild(_ parts: DateComponents, fallback: Date) -> Date {
        clamp(rebuilt(parts) ?? fallback)
    }

    /// Re-derives the day for its (possibly changed) month and rebuilds the
    /// date, unclamped: `adjusted` asks whether the edit landed before the
    /// range has moved it.
    private func rebuilt(_ parts: DateComponents) -> Date? {
        var parts = parts
        let days = daysInMonth(of: parts)
        parts.day = min(parts.day ?? 1, days)
        return calendar.date(from: parts)
    }

    /// The months the calendar's year of `date` numbers: 1...12 in the
    /// Gregorian, 1...13 in the Hebrew, the Ethiopic and the Coptic. Foundation
    /// numbers the Hebrew months 1...13 in every year, Adar I being 6 and Elul
    /// 13; a common year has no month 6.
    private func monthBounds(of date: Date) -> ClosedRange<Int> {
        guard let months = calendar.range(of: .month, in: .year, for: date), !months.isEmpty else { return 1...12 }
        return months.lowerBound...(months.upperBound - 1)
    }

    /// Wraps `value` into `low...high` inclusive.
    private func wrap(_ value: Int, _ low: Int, _ high: Int) -> Int {
        let span = high - low + 1
        return low + (((value - low) % span) + span) % span
    }

    /// The number of days in the month `date` names, by its era, year and
    /// month.
    ///
    /// The era counts: without it the calendar takes its current one, so in
    /// the Japanese calendar February of Heisei 8 (1996, a leap year) was
    /// measured as February of Reiwa 8 (2026, 28 days), and an edit of
    /// 29 February 1996 moved it to the 28th.
    private func daysInMonth(of date: DateComponents) -> Int {
        var parts = DateComponents()
        parts.era = date.era
        parts.year = date.year ?? 2000
        parts.month = date.month ?? 1
        parts.day = 1
        guard let date = calendar.date(from: parts),
            let range = calendar.range(of: .day, in: .month, for: date)
        else { return 31 }
        return range.count
    }
}
