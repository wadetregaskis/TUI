//  🖥️ TUI — A Terminal UI framework for Swift
//  DateFieldModelCalendarTests.swift
//
//  The date field in calendars other than the Gregorian, and in zones that
//  change their clocks (CTRLS-6). Its month field assumed twelve months, so a
//  Hebrew year's thirteenth, Elul, could not be reached by keys, the wheel,
//  End or typing. And a step onto a value the calendar lacks that day (the
//  hour a daylight-saving change skips, the month a common Hebrew year has
//  not) was answered with the date it started from, so the field stuck. And
//  a month's days were counted without its era, in the calendar's current
//  one, so a Japanese Heisei 8 (1996) February had the 28 days of Reiwa 8's.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIFoundation
@testable import TUIPickers

@MainActor
@Suite("DateFieldModel in other calendars")
struct DateFieldModelCalendarTests {
    /// `identifier`'s calendar in `zone`, localed `en_US` so nothing here reads
    /// the machine's settings.
    private func calendar(_ identifier: Calendar.Identifier, zone: String = "UTC") -> Calendar {
        var calendar = Calendar(identifier: identifier)
        calendar.timeZone = TimeZone(identifier: zone)!
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }

    private func model(_ calendar: Calendar) -> DateFieldModel {
        DateFieldModel(calendar: calendar, components: [.date, .hourAndMinute], range: nil)
    }

    /// Hebrew 5786, a common year: Foundation numbers its months 1...13 with no
    /// 6 (Adar I), so Adar is 7 and Elul 13.
    private func hebrew(month: Int, day: Int = 10) -> (DateFieldModel, Date) {
        let calendar = calendar(.hebrew)
        return (model(calendar), calendar.date(from: DateComponents(year: 5786, month: month, day: day, hour: 12))!)
    }

    @Test("A Hebrew year's month field reaches its thirteenth month, and wraps after it")
    func hebrewThirteenthMonth() {
        let (model, av) = hebrew(month: 12)
        let elul = model.adjusted(date: av, kind: .month, by: 1)
        #expect(model.value(.month, of: elul) == 13)
        #expect(model.value(.month, of: model.adjusted(date: elul, kind: .month, by: 1)) == 1)
        #expect(model.fieldBounds(.month, of: av) == 1...13)
        #expect(model.value(.month, of: model.setting(date: av, kind: .month, to: 13)) == 13)
        #expect(model.value(.month, of: model.setting(date: av, kind: .month, to: 99)) == 13)
    }

    @Test("Down from a common Hebrew year's Adar steps past the absent Adar I, and Up steps back")
    func hebrewAbsentMonth() {
        let (model, adar) = hebrew(month: 7)
        let shevat = model.adjusted(date: adar, kind: .month, by: -1)
        #expect(model.value(.month, of: shevat) == 5)
        #expect(model.value(.month, of: model.adjusted(date: shevat, kind: .month, by: 1)) == 7)
    }

    @Test("Down from the hour after a daylight-saving gap steps past the hour it skipped")
    func hourThroughSpringForward() {
        // 8 March 2026 in Los Angeles: 02:00 to 02:59 do not happen.
        let calendar = calendar(.gregorian, zone: "America/Los_Angeles")
        let model = model(calendar)
        let after = calendar.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: 3, minute: 30))!
        let before = model.adjusted(date: after, kind: .hour, by: -1)
        #expect(model.value(.hour, of: before) == 1)
        #expect(model.value(.minute, of: before) == 30)
        #expect(model.value(.day, of: before) == 8)
        #expect(model.value(.hour, of: model.adjusted(date: before, kind: .hour, by: 1)) == 3)
    }

    @Test("A step the range stops is still clamped, not stepped past")
    func rangeStillClamps() {
        let calendar = calendar(.gregorian)
        let model = DateFieldModel(
            calendar: calendar, components: [.date, .hourAndMinute],
            range: calendar.date(from: DateComponents(year: 2026, month: 3, day: 9, hour: 9))!
                ... calendar.date(from: DateComponents(year: 2026, month: 3, day: 9, hour: 17))!)
        let five = calendar.date(from: DateComponents(year: 2026, month: 3, day: 9, hour: 17))!
        #expect(model.value(.hour, of: model.adjusted(date: five, kind: .hour, by: 1)) == 17)
    }

    @Test("29 February of Heisei 8 survives an edit: its days are counted in its own era")
    func japaneseEraDays() {
        let calendar = calendar(.japanese)
        let model = model(calendar)
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let leapDay = gregorian.date(from: DateComponents(year: 1996, month: 2, day: 29, hour: 12))!
        #expect(model.value(.year, of: leapDay) == 8, "Heisei 8")
        #expect(model.fieldBounds(.day, of: leapDay) == 1...29)
        for kind in [DateFieldModel.Kind.hour, .minute] {
            let edited = model.adjusted(date: leapDay, kind: kind, by: 1)
            #expect(model.value(.day, of: edited) == 29, "\(kind)")
            #expect(gregorian.component(.year, from: edited) == 1996, "\(kind)")
        }
        let twentyEighth = model.adjusted(date: leapDay, kind: .day, by: -1)
        #expect(model.value(.day, of: model.adjusted(date: twentyEighth, kind: .day, by: 1)) == 29)
    }

    @Test("A Gregorian year's month field still holds twelve months")
    func gregorianTwelveMonths() {
        let calendar = calendar(.gregorian)
        let model = model(calendar)
        let december = calendar.date(from: DateComponents(year: 2026, month: 12, day: 10))!
        #expect(model.fieldBounds(.month, of: december) == 1...12)
        #expect(model.value(.month, of: model.adjusted(date: december, kind: .month, by: 1)) == 1)
    }
}
