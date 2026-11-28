//  🖥️ TUI — A Terminal UI framework for Swift
//  GraphicalDatePickerLocaleTests.swift
//
//  A `.graphical` date picker's calendar spelled its month and weekdays, and
//  started its weeks, in `\.calendar`'s own locale, so under
//  `.environment(\.locale, de_DE)` with the default calendar it still read
//  "October 2026" (CTRLS-7). SwiftUI's reads `\.locale`'s, whatever the
//  calendar's locale says, and keeps a first weekday set on the calendar
//  (`Tools/SwiftUIProbes/Calendar and clock locales (H-74)/calendar.out`).
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
import TUIPickers
@testable import TUITestSupport

@MainActor
@Suite("Graphical DatePicker under a locale")
struct GraphicalDatePickerLocaleTests {
    /// The calendar's header and weekday rows for 15 October 2026, drawn under
    /// `.environment(\.locale, locale)` and, where given, `\.calendar`.
    private func rows(locale: String, calendar: Calendar? = nil) -> (title: String, weekdays: String) {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let date = utc.date(from: DateComponents(year: 2026, month: 10, day: 15, hour: 12))!
        var picker = AnyView(
            DatePicker("", selection: .constant(date), displayedComponents: .date)
                .datePickerStyle(.graphical))
        if let calendar { picker = AnyView(picker.environment(\.calendar, calendar)) }
        let lines = InputChainHarness(width: 30, height: 10)
            .frame(
                picker.environment(\.timeZone, utc.timeZone).environment(\.locale, Locale(identifier: locale))
            )
            .lines.map(\.stripped)
        return (lines.first ?? "", lines.dropFirst().first ?? "")
    }

    /// A Gregorian calendar in UTC in `locale`.
    private func calendar(locale: String, firstWeekday: Int? = nil) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.locale = Locale(identifier: locale)
        if let firstWeekday { calendar.firstWeekday = firstWeekday }
        return calendar
    }

    @Test("The default calendar is spelled in `\\.locale`, from its first weekday")
    func defaultCalendar() {
        let (title, weekdays) = rows(locale: "de_DE")
        #expect(title.contains("Oktober 2026"), "\(title)")
        #expect(weekdays.hasPrefix(" Mo Di Mi"), "\(weekdays)")
    }

    @Test("`\\.locale` wins over a calendar localed otherwise, both ways")
    func localeOverCalendar() {
        let german = rows(locale: "de_DE", calendar: calendar(locale: "en_US"))
        #expect(german.title.contains("Oktober 2026"), "\(german.title)")
        #expect(german.weekdays.hasPrefix(" Mo Di Mi"), "\(german.weekdays)")
        let english = rows(locale: "en_US", calendar: calendar(locale: "de_DE"))
        #expect(english.title.contains("October 2026"), "\(english.title)")
        #expect(english.weekdays.hasPrefix(" Su Mo Tu"), "\(english.weekdays)")
    }

    @Test("A first weekday set on the calendar is kept")
    func explicitFirstWeekday() {
        let (_, weekdays) = rows(locale: "de_DE", calendar: calendar(locale: "en_US", firstWeekday: 4))
        #expect(weekdays.hasPrefix(" Mi Do Fr"), "\(weekdays)")
    }
}
