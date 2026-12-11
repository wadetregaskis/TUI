//  🖥️ TUI — A Terminal UI framework for Swift
//  DatePickerPartialDigitResetTests.swift
//
//  Half-typed component digits and their pre-typing base date must clear when
//  the rendered component set, calendar, or bound date changes out from under them.
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import Testing

import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
import TUIPickers
@testable import TUITestSupport

@MainActor
@Suite("DatePicker partial digit reset")
struct DatePickerPartialDigitResetTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.firstWeekday = 2
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 14, _ minute: Int = 30) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private final class Selection: @unchecked Sendable {
        var date: Date
        init(_ date: Date) { self.date = date }
        var binding: Binding<Date> { Binding(get: { self.date }, set: { self.date = $0 }) }
    }

    private func clickField(_ harness: InputChainHarness) {
        harness.mouse(MouseEvent(button: .left, phase: .pressed, x: 0, y: 0))
        harness.mouse(MouseEvent(button: .left, phase: .released, x: 0, y: 0))
    }

    @Test("Changing displayedComponents at the same activeIndex clears half-typed digits")
    func changingDisplayedComponentsAtSameIndexClearsPartialDigits() {
        let selection = Selection(date(2026, 10, 3, 14, 30))
        var components: DatePickerComponents = .date
        let harness = InputChainHarness(width: 40, height: 3)
        let build = {
            DatePicker("", selection: selection.binding, displayedComponents: components)
                .datePickerStyle(.field)
                .environment(\.calendar, calendar)
                .environment(\.timeZone, calendar.timeZone)
                .environment(\.locale, Locale(identifier: "en_US"))
        }

        harness.frame(build())
        clickField(harness)
        harness.play([KeyEvent(key: .character("2"))], build)

        components = .hourAndMinute
        harness.frame(build())
        harness.play([KeyEvent(key: .character("0")), KeyEvent(key: .character("9"))], build)

        #expect(
            calendar.component(.hour, from: selection.date) == 9,
            "stale partial digit from year leaked into hour: \(selection.date)")
    }

    @Test("External selection change clears half-typed digits and stale typingBase")
    func externalSelectionChangeClearsPartialDigitsAndTypingBase() {
        let selection = Selection(date(2026, 10, 3, 14, 30))
        let harness = InputChainHarness(width: 40, height: 3)
        let build = {
            DatePicker("", selection: selection.binding, displayedComponents: .date)
                .datePickerStyle(.field)
                .environment(\.calendar, calendar)
                .environment(\.timeZone, calendar.timeZone)
                .environment(\.locale, Locale(identifier: "en_US"))
        }

        harness.frame(build())
        clickField(harness)
        harness.play([KeyEvent(key: .character("2"))], build)

        selection.date = date(2028, 5, 19, 14, 30)
        harness.frame(build())
        harness.play(
            [
                KeyEvent(key: .character("2")),
                KeyEvent(key: .character("0")),
                KeyEvent(key: .character("3")),
                KeyEvent(key: .character("0")),
            ],
            build)

        #expect(
            selection.date == date(2030, 5, 19, 14, 30),
            "stale typingBase overwrote externally updated month/day: \(selection.date)")
    }
}
