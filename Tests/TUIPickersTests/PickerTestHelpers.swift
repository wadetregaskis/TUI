//  🖥️ TUI — A Terminal UI framework for Swift
//  PickerTestHelpers.swift
//
//  Shared test helpers for TUIPickersTests.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

@testable import TUIFoundation
@testable import TUIPickers
@testable import TUITestSupport

/// A fixed Gregorian/UTC calendar so DatePicker tests are deterministic
/// regardless of the host machine's locale and time zone.
func utcGregorianCalendar(mondayFirst: Bool = false) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    if mondayFirst {
        calendar.firstWeekday = 2
        calendar.locale = Locale(identifier: "en_US")
    }
    return calendar
}

/// Builds a UTC date in `calendar` from calendar components.
func utcDate(
    _ year: Int,
    _ month: Int,
    _ day: Int,
    hour: Int = 0,
    minute: Int = 0,
    calendar: Calendar = utcGregorianCalendar()
) -> Date {
    calendar.date(
        from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
}

/// Dispatches each character in `digits` as a key event to `handler`.
@MainActor
func typeDigits(_ digits: String, into handler: DatePickerHandler) {
    for digit in digits {
        _ = handler.handleKeyEvent(KeyEvent(key: .character(digit)))
    }
}

/// Each visible cell of `line` paired with the ``SGRState`` active on it.
func sgrCells(_ line: String) -> [(character: Character, state: SGRState)] {
    var state = SGRState()
    var result: [(character: Character, state: SGRState)] = []
    for segment in line.ansiSegments() {
        switch segment {
        case .ansi(let sequence, true): state.apply(sequence)
        case .ansi: continue
        case .visible(let character): result.append((character, state))
        }
    }
    return result
}
