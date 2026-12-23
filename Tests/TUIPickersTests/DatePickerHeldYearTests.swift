//  🖥️ TUI — A Terminal UI framework for Swift
//  DatePickerHeldYearTests.swift
//
//  A year typed into a `DatePicker` was written to the date with each digit,
//  so "2" made it year 2 and "20" year 20, and leaving the field there kept
//  it. A year is now held until all its digits are in.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIAppTestSupport
@testable import TUIFoundation
@testable import TUIPickers
@testable import TUITestSupport
@testable import TUIView

@MainActor
@Suite("A DatePicker's year is held until it is whole")
struct DatePickerHeldYearTests {
    private final class Sink {
        var writes = 0
        var value: Date { didSet { writes += 1 } }
        init(_ value: Date) { self.value = value }
        var binding: Binding<Date> { Binding(get: { self.value }, set: { self.value = $0 }) }
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func date(_ year: Int, _ month: Int = 7, _ day: Int = 20) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    private func handler(_ sink: Sink, calendar: Calendar? = nil) -> DatePickerHandler {
        let model = DateFieldModel(calendar: calendar ?? self.calendar, components: .date, range: nil)
        let handler = DatePickerHandler(focusID: "d", selection: sink.binding, model: model)
        handler.activeIndex = 0
        return handler
    }

    private func type(_ digits: String, into handler: DatePickerHandler) {
        for digit in digits { _ = handler.handleKeyEvent(KeyEvent(key: .character(digit))) }
    }

    @Test("Leaving the field with a year half typed leaves the date as it was")
    func leavingKeepsTheDate() {
        let sink = Sink(date(2026))
        let handler = handler(sink)
        type("20", into: handler)
        handler.onFocusLost()
        #expect(sink.value == date(2026), "\(sink.value)")
        #expect(sink.writes == 0, "a half-typed year was written")
    }

    @Test("So does moving to the month")
    func movingOnKeepsTheDate() {
        let sink = Sink(date(2026))
        let handler = handler(sink)
        type("20", into: handler)
        _ = handler.handleKeyEvent(KeyEvent(key: .right))
        #expect(sink.value == date(2026), "\(sink.value)")
    }

    @Test("A whole year is written once")
    func wholeYearIsWrittenOnce() {
        let sink = Sink(date(2026))
        let handler = handler(sink)
        type("2027", into: handler)
        #expect(sink.value == date(2027), "\(sink.value)")
        #expect(sink.writes == 1, "\(sink.writes) writes for one year")
        #expect(handler.activeIndex == 1, "a whole year moves on to the month")
    }

    @Test("An arrow after half a year steps the year the date has")
    func arrowAfterHalfAYear() {
        let sink = Sink(date(2026))
        let handler = handler(sink)
        type("20", into: handler)
        _ = handler.handleKeyEvent(KeyEvent(key: .up))
        #expect(sink.value == date(2027), "\(sink.value)")
    }

    @Test("A year of fewer digits, as in the Japanese calendar, is still typed short")
    func shortYears() {
        var japanese = Calendar(identifier: .japanese)
        japanese.timeZone = TimeZone(identifier: "UTC")!
        let sink = Sink(date(2026))
        let handler = handler(sink, calendar: japanese)
        type("9", into: handler)
        handler.onFocusLost()
        #expect(sink.value == date(2027), "Reiwa 9 is 2027: \(sink.value)")
    }

    @Test("The digits show as they are typed, and the date's year is back once the field moves on")
    func heldDigitsAreDrawn() {
        let sink = Sink(date(2026))
        let harness = InputChainHarness(width: 40, height: 3)
        let build = {
            DatePicker("", selection: sink.binding, displayedComponents: .date)
                .datePickerStyle(.field)
                .environment(\.calendar, calendar)
                .environment(\.timeZone, calendar.timeZone)
        }
        harness.play([KeyEvent(key: .character("2")), KeyEvent(key: .character("0"))], build)
        let held = harness.frame(build()).lines.map(\.stripped).joined()
        #expect(held.contains("0020-07-20"), "\(held)")
        harness.press(KeyEvent(key: .right))
        let left = harness.frame(build()).lines.map(\.stripped).joined()
        #expect(left.contains("2026-07-20"), "\(left)")
    }
}
