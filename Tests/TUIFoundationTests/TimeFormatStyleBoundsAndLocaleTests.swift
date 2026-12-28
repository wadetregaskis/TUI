//  🖥️ TUI — A Terminal UI framework for Swift
//  TimeFormatStyleBoundsAndLocaleTests.swift
//
//  Verifies SystemFormatStyle.DateOffset clock-face locale spelling and
//  overflow/non-finite guards across ClockFace, TimeSpan, DateReference and
//  Timer.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIStrings

@MainActor
@Suite("Time formatters locale spelling and bounds")
struct TimeFormatStyleBoundsAndLocaleTests {
    @Test("SystemFormatStyle.DateOffset uses ClockSpelling in clock-face mode for the configured locale")
    func dateOffsetClockFaceUsesLocale() {
        let base = Date(timeIntervalSinceReferenceDate: 1_000_000)
        let target = base.addingTimeInterval(125)
        let style = SystemFormatStyle.DateOffset(to: base, allowedFields: [.minute, .second])
        let finnish = String(style.locale(Locale(identifier: "fi")).format(target).characters)
        let expected = ClockSpelling.face(.minuteSecond, values: [2, 5], padsLeading: false, locale: Locale(identifier: "fi"))
        #expect(finnish == expected)
    }

    @Test("ClockFace, TimeSpan, DateReference, and Timer guard extreme maxFieldCount, Int.max fields, and non-finite inputs")
    func timeFormattersGuardOverflowAndNonFinite() {
        let gregorian = Calendar(identifier: .gregorian)
        let enUS = Locale(identifier: "en_US")

        let face = ClockFace(showsHours: true, maxFieldCount: .max, precision: .seconds(1), padsLeading: false)
        // What each says, not only that it says something: no formatter here
        // returns an empty string for any input.
        #expect(face.text(for: 3_665, roundsUp: false, locale: enUS) == "1:01:05")
        #expect(face.text(for: .nan, roundsUp: false, locale: enUS) == "0:00")
        #expect(face.text(for: .infinity, roundsUp: false, locale: enUS) == "2562047788015215:30:07")
        #expect(face.next(after: .nan, increasing: true, roundsUp: false, limit: .infinity) == nil)
        #expect(face.next(after: .infinity, increasing: true, roundsUp: false, limit: .infinity) == nil)
        #expect(face.next(after: 10, increasing: true, roundsUp: false, limit: .nan) == nil)
        let subsecondFace = ClockFace(showsHours: false, maxFieldCount: 2, precision: .nanoseconds(1), padsLeading: true)
        #expect(subsecondFace.text(for: 12.345, roundsUp: false, locale: enUS) == "00:12")
        let unitFace = ClockFace(showsHours: true, maxFieldCount: .max, precision: .seconds(120), padsLeading: false)
        #expect(unitFace.text(for: 3_665, roundsUp: false, locale: enUS) == "1 hour, 1 minute")

        let spelling = TimeSpanSpelling(units: [.hour, .minute, .second], maxFieldCount: .max)
        #expect(
            spelling.counted(
                from: Date(timeIntervalSinceReferenceDate: 0),
                to: Date(timeIntervalSinceReferenceDate: 3_665),
                calendar: gregorian
            ) == [
                TimeSpanField(unit: .hour, value: 1), TimeSpanField(unit: .minute, value: 1),
                TimeSpanField(unit: .second, value: 5),
            ])
        #expect(
            spelling.counted(
                from: Date(timeIntervalSinceReferenceDate: .infinity),
                to: Date(timeIntervalSinceReferenceDate: 0),
                calendar: gregorian
            ) == [TimeSpanField(unit: .second, value: 0)])

        #expect(
            TimeSpan.unitList(
                [TimeSpanField(unit: .day, value: Int.max)],
                width: .wide, locale: enUS, calendar: gregorian
            ) == "106,751,991,167 days")
        #expect(
            TimeSpan.tableUnitList(
                [TimeSpanField(unit: .day, value: Int.max)],
                width: .wide, locale: enUS
            ) == "106,751,991,167 days")
        let nextChange = TimeSpan.nextChange(
            counted: [TimeSpanField(unit: .second, value: .max)],
            from: Date(timeIntervalSinceReferenceDate: 0),
            now: Date(timeIntervalSinceReferenceDate: 10),
            calendar: gregorian, signFlips: false)
        #expect(nextChange.timeIntervalSinceReferenceDate.isFinite)

        let dateRef = SystemFormatStyle.DateReference(
            to: Date(timeIntervalSinceReferenceDate: 0), maxFieldCount: .max)
        #expect(dateRef.absolute(Date(timeIntervalSinceReferenceDate: 100)) == "0")

        let infRange = Date(timeIntervalSinceReferenceDate: 0)..<Date(timeIntervalSinceReferenceDate: .infinity)
        let timer = SystemFormatStyle.Timer(countingDownIn: infRange)
        let remaining = timer.value(at: Date(timeIntervalSinceReferenceDate: .infinity))
        #expect(!remaining.isNaN)
    }
}
