//  🖥️ TUI — A Terminal UI framework for Swift
//  ClockSpellingTests.swift
//
//  Clock faces were spelled with ASCII digits, `:` and `.` in every locale
//  (RICH-13), where SwiftUI's are `Duration.TimeFormatStyle`'s in `\.locale`:
//  `1.02.05` in Finnish, `١:٠٢:٠٥` in Arabic, a stopwatch's `00:05,25` in
//  German (measured on macOS 15,
//  `Tools/SwiftUIProbes/Calendar and clock locales (H-74)/clocks.out`).
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIFoundation
@testable import TUIStrings

@Suite("Clock faces in a locale")
struct ClockSpellingTests {
    private let base = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func string<F: FormatStyle>(_ style: F, _ seconds: Double, _ locale: String) -> String
    where F.FormatInput == Date, F.FormatOutput == AttributedString {
        String(style.locale(Locale(identifier: locale)).format(base.addingTimeInterval(seconds)).characters)
    }

    /// SwiftUI's readings, from `clocks.out`.
    @Test(
        "A timer and a stopwatch read in the locale's digits and separators",
        arguments: [
            ("en_US", "1:02:05", "00:05.25"), ("de_DE", "1:02:05", "00:05,25"), ("fi_FI", "1.02.05", "00.05,25"),
            ("ar_SA", "١:٠٢:٠٥", "٠٠:٠٥٫٢٥"), ("hi_IN@numbers=deva", "१:०२:०५", "००:०५.२५"),
            ("fa_IR", "۱:۰۲:۰۵", "۰۰:۰۵٫۲۵"), ("af_ZA", "01:02:05", "00:05,25"),
        ])
    func measured(_ locale: String, _ timer: String, _ stopwatch: String) {
        let countdown = SystemFormatStyle.Timer(countingDownIn: base..<base.addingTimeInterval(3_725))
        #expect(string(countdown, 0, locale) == timer)
        #expect(string(SystemFormatStyle.Stopwatch(startingAt: base), 5.25, locale) == stopwatch)
    }

    @Test("A long face's leading field is never grouped", arguments: ["en_US", "de_DE"])
    func ungrouped(_ locale: String) {
        let countdown = SystemFormatStyle.Timer(countingDownIn: base..<base.addingTimeInterval(3_600_000))
        #expect(string(countdown, 0, locale) == "1000:00:00")
        let minutes = SystemFormatStyle.Timer(countingDownIn: base..<base.addingTimeInterval(86_399), showsHours: false)
        #expect(string(minutes, 0, locale) == "1439:59")
    }

    @Test("Text(timerInterval:) and Text(_:style: .timer) read in the locale")
    func liveTexts() {
        let arabic = LiveTextEnvironment(
            locale: Locale(identifier: "ar_SA"), calendar: Calendar(identifier: .gregorian),
            timeZone: TimeZone(identifier: "UTC")!)
        let interval = TimerIntervalSource(
            start: base, end: base.addingTimeInterval(3_725), pauseTime: nil, countsDown: true, showsHours: true)
        #expect(interval.text(at: base, in: arabic) == "١:٠٢:٠٥")
        let since = DateStyleSource(date: base.addingTimeInterval(-3_725), style: .timer)
        #expect(since.text(at: base, in: arabic) == "١:٠٢:٠٥")
    }

    /// The fast spelling, a locale's symbols put in an ASCII face, against the
    /// style itself, for every locale Foundation lists: they must agree
    /// wherever the fast one is used.
    @Test("Every locale's faces are what Duration.TimeFormatStyle writes")
    func everyLocale() {
        let faces: [(ClockSpelling.Fields, [Int], Bool, Int, Int)] = [
            (.hourMinuteSecond, [1, 2, 5], false, 0, 0), (.hourMinuteSecond, [1000, 0, 0], false, 0, 0),
            (.hourMinuteSecond, [1, 2, 5], true, 25, 2), (.minuteSecond, [62, 5], false, 0, 0),
            (.minuteSecond, [0, 5], true, 5, 1), (.minuteSecond, [9, 59], true, 7, 2), (.hourMinute, [1, 2], false, 0, 0),
        ]
        var mismatches: [String] = []
        for identifier in Locale.availableIdentifiers {
            let locale = Locale(identifier: identifier)
            for (fields, values, pads, fraction, digits) in faces {
                let spelled = ClockSpelling.face(
                    fields, values: values, padsLeading: pads, fraction: fraction, fractionDigits: digits, locale: locale)
                let truth = ClockSpelling.formatted(
                    fields, values: values, padsLeading: pads, fraction: fraction, digits: digits, locale: locale)
                if spelled != truth { mismatches.append("\(identifier) \(values): \(spelled) ≠ \(truth)") }
            }
        }
        #expect(mismatches.isEmpty, "\(mismatches.prefix(10))")
    }
}
