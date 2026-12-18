//  🖥️ TUI — A Terminal UI framework for Swift
//  GraphicalDatePickerStyle+MonthTitle.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Synchronization
import TUICore
import TUIFoundation
import TUIView

// Profiled 2026-10-26: `-[NSDateFormatter setLocalizedDateFormatFromTemplate:]`
// 5.3% and `_regenerateFormatter` 5.1% of a frame of the Stress `pickers`
// scenario. The locale, calendar and date combinations were measured on
// 2026-10-26.
/// A month's name and year as the graphical date picker's header spells it —
/// `October 2026` — in the locale it is given (`\.locale`, which the picker's
/// calendar is given too), the calendar's time zone and its era: the
/// `MMMMyyyy` template through a `DateFormatter`.
///
/// Memoised, because configuring that formatter is the dear part, and a picker
/// on screen asked for it every frame, for one string that changes when the
/// month does. Not `Date.FormatStyle`, which caches its own formatter: it
/// spells a different string for 12,002 of 15,510 locale, calendar and date
/// combinations measured — an era before a Japanese, Buddhist,
/// Islamic or Hebrew year, among others.
///
/// A static, and not a singleton in the sense of the project's "No Singletons"
/// rule: a private, bounded memo of a pure function, keyed by everything the
/// function reads — the month, and the identifiers of the calendar, its time
/// zone and the locale it is spelled in — so nothing outside it can tell a hit
/// from a miss. Identifiers, not the values: an autoupdating calendar, zone or
/// locale compares equal to itself after the system's setting has changed.
/// Rebuilt from them, the formatter spells what the caller's own calendar and
/// locale spell: identical for all 18,648 locale, calendar and date
/// combinations measured. The ASCII palette's search index is the precedent
/// (`ASCIIPalette+SearchIndex.swift`).
enum CalendarMonthTitle {
    static func title(of month: Date, calendar: Calendar, locale: Locale) -> String {
        store.title(
            Key(
                month: month, calendar: calendar.identifier, timeZone: calendar.timeZone.identifier,
                locale: locale.identifier))
    }

    private struct Key: Hashable {
        let month: Date
        let calendar: Calendar.Identifier
        let timeZone: String
        let locale: String
    }

    private static let store = Store()

    private final class Store: Sendable {
        private struct State {
            var titles: [Key: String] = [:]
            var order: [Key] = []
        }

        private let state = Mutex(State())
        private let capacity = 16

        func title(_ key: Key) -> String {
            state.withLock { state in
                if let title = state.titles[key] { return title }
                let formatter = DateFormatter()
                var calendar = Calendar(identifier: key.calendar)
                calendar.timeZone = TimeZone(identifier: key.timeZone) ?? calendar.timeZone
                formatter.calendar = calendar
                formatter.timeZone = calendar.timeZone
                formatter.locale = Locale(identifier: key.locale)
                formatter.setLocalizedDateFormatFromTemplate("MMMMyyyy")
                let title = formatter.string(from: key.month)
                state.titles[key] = title
                state.order.append(key)
                if state.order.count > capacity {
                    state.titles.removeValue(forKey: state.order.removeFirst())
                }
                return title
            }
        }
    }
}

/// Memoised per-month calendar grid layout: the 42 day cells, their day
/// numbers and start-of-day instants, the 7 weekend flags, and the formatted
/// weekday header text. Bounded 32-entry `Mutex` cache keyed by every input
/// that affects the pure layout computation.
enum CalendarMonthLayout {
    struct Entry: Sendable {
        let days: [Date?]
        let dayNumbers: [Int]
        let dayStarts: [Date?]
        let weekendColumns: [Bool]
        let weekdayText: String
    }

    static func layout(of month: Date, calendar: Calendar, spelling: TextSpelling) -> Entry {
        let key = Key(
            month: month, calendar: calendar.identifier, timeZone: calendar.timeZone.identifier,
            locale: (calendar.locale ?? .current).identifier, firstWeekday: calendar.firstWeekday,
            spelling: spelling)
        return store.layout(for: key, calendar: calendar)
    }

    private struct Key: Hashable {
        let month: Date
        let calendar: Calendar.Identifier
        let timeZone: String
        let locale: String
        let firstWeekday: Int
        let spelling: TextSpelling
    }

    private static let store = Store()

    private final class Store: Sendable {
        private struct State {
            var entries: [Key: Entry] = [:]
            var order: [Key] = []
        }

        private let state = Mutex(State())
        private let capacity = 32

        func layout(for key: Key, calendar: Calendar) -> Entry {
            if let hit = state.withLock({ $0.entries[key] }) { return hit }
            let computed = Self.compute(month: key.month, calendar: calendar, spelling: key.spelling)
            state.withLock { state in
                if state.entries[key] != nil { return }
                state.entries[key] = computed
                state.order.append(key)
                if state.order.count > capacity {
                    state.entries.removeValue(forKey: state.order.removeFirst())
                }
            }
            return computed
        }

        private static func compute(month: Date, calendar: Calendar, spelling: TextSpelling) -> Entry {
            let weekday = calendar.component(.weekday, from: month)
            let leading = (weekday - calendar.firstWeekday + 7) % 7
            let count = calendar.range(of: .day, in: .month, for: month)?.count ?? 30

            var days = [Date?](repeating: nil, count: 42)
            var dayNumbers = [Int](repeating: 0, count: 42)
            var dayStarts = [Date?](repeating: nil, count: 42)
            for cell in 0..<42 {
                let offset = cell - leading
                guard offset >= 0, offset < count else { continue }
                if let date = calendar.date(byAdding: .day, value: offset, to: month) {
                    days[cell] = date
                    dayNumbers[cell] = calendar.component(.day, from: date)
                    dayStarts[cell] = calendar.startOfDay(for: date)
                }
            }

            let weekendColumns: [Bool] = (0..<7).map { column in
                let day = stride(from: column, to: days.count, by: 7).lazy.compactMap { days[$0] }.first
                return day.map(calendar.isDateInWeekend) ?? false
            }

            let veryShort = calendar.veryShortStandaloneWeekdaySymbols
            let symbols = veryShort.isEmpty ? calendar.shortWeekdaySymbols : calendar.shortStandaloneWeekdaySymbols
            let first = calendar.firstWeekday - 1
            let symbolCount = symbols.count
            func initials(_ names: [String]) -> [(initial: String, width: Int)] {
                (0..<7).map { offset in
                    let name = TextTransliteration.spelled(names[(first + offset) % names.count], as: spelling)
                    let (initial, width) = name.ansiAwarePrefixWithWidth(visibleCount: 2)
                    return (initial, width)
                }
            }
            var cut = initials(symbols)
            if Set(cut.map(\.initial)).count < cut.count, veryShort.count == symbolCount {
                cut = initials(veryShort)
            }
            let weekdayText = cut.map { " " + $0.initial + String.spaces(2 - $0.width) }.joined()

            return Entry(
                days: days, dayNumbers: dayNumbers, dayStarts: dayStarts,
                weekendColumns: weekendColumns, weekdayText: weekdayText)
        }
    }
}
