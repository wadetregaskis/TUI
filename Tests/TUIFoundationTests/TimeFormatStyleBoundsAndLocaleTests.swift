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
        _ = face.text(for: 3_665, roundsUp: false, locale: enUS)
        _ = face.text(for: .nan, roundsUp: false, locale: enUS)
        _ = face.text(for: .infinity, roundsUp: false, locale: enUS)
        let subsecondFace = ClockFace(showsHours: false, maxFieldCount: 2, precision: .nanoseconds(1), padsLeading: true)
        _ = subsecondFace.text(for: 12.345, roundsUp: false, locale: enUS)
        let unitFace = ClockFace(showsHours: true, maxFieldCount: .max, precision: .seconds(120), padsLeading: false)
        _ = unitFace.text(for: 3_665, roundsUp: false, locale: enUS)

        let spelling = TimeSpanSpelling(units: [.hour, .minute, .second], maxFieldCount: .max)
        _ = spelling.counted(
            from: Date(timeIntervalSinceReferenceDate: 0),
            to: Date(timeIntervalSinceReferenceDate: 3_665),
            calendar: gregorian)
        _ = spelling.counted(
            from: Date(timeIntervalSinceReferenceDate: .infinity),
            to: Date(timeIntervalSinceReferenceDate: 0),
            calendar: gregorian)

        _ = TimeSpan.unitList(
            [TimeSpanField(unit: .day, value: Int.max)],
            width: .wide, locale: enUS, calendar: gregorian)
        _ = TimeSpan.tableUnitList(
            [TimeSpanField(unit: .day, value: Int.max)],
            width: .wide, locale: enUS)
        _ = TimeSpan.nextChange(
            counted: [TimeSpanField(unit: .second, value: .max)],
            from: Date(timeIntervalSinceReferenceDate: 0),
            now: Date(timeIntervalSinceReferenceDate: 10),
            calendar: gregorian, signFlips: false)

        let dateRef = SystemFormatStyle.DateReference(
            to: Date(timeIntervalSinceReferenceDate: 0), maxFieldCount: .max)
        _ = dateRef.absolute(Date(timeIntervalSinceReferenceDate: 100))

        let infRange = Date(timeIntervalSinceReferenceDate: 0)..<Date(timeIntervalSinceReferenceDate: .infinity)
        let timer = SystemFormatStyle.Timer(countingDownIn: infRange)
        let remaining = timer.value(at: Date(timeIntervalSinceReferenceDate: .infinity))
        #expect(!remaining.isNaN)
    }
}
