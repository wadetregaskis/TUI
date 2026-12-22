//  🖥️ TUI — A Terminal UI framework for Swift
//  DatePickerOutOfRangeTests.swift
//
//  A date picker shows a date outside its `in:` range at the range's nearest
//  end and writes nothing until it is edited. It used to write the held date
//  to its binding as it drew, and again when it took the focus. Under
//  `DatePicker("Due", selection: $due, in: Date()...)`, whose bound is later
//  at every evaluation, every frame wrote, every write asked for another
//  frame, and the app's date crept forward with the clock.
//
//  SwiftUI's picker, hosted in no window, wrote nothing:
//  `Tools/SwiftUIProbes/Date picker out of its range/pickerrange.swift`.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIFoundation
@testable import TUIPickers
@testable import TUITestSupport
@testable import TUIView

@MainActor
@Suite("A date picker leaves a date outside its range alone until it is edited")
struct DatePickerOutOfRangeTests {
    /// A date behind a binding that counts what is written to it.
    @MainActor
    private final class Sink {
        var value: Date
        private(set) var writes = 0
        init(_ value: Date) { self.value = value }

        var binding: Binding<Date> {
            Binding(
                get: { self.value },
                set: {
                    self.writes += 1
                    self.value = $0
                })
        }
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    /// A date-only picker limited to `earliest` onwards, in UTC.
    private func picker(_ sink: Sink, from earliest: Date) -> some View {
        DatePicker("Due", selection: sink.binding, in: earliest..., displayedComponents: .date)
            .environment(\.calendar, calendar)
            .environment(\.timeZone, calendar.timeZone)
    }

    private func handler(_ sink: Sink, from earliest: Date) -> DatePickerHandler {
        let model = DateFieldModel(
            calendar: calendar, components: .date, range: earliest...Date.distantFuture)
        return DatePickerHandler(focusID: "d", selection: sink.binding, model: model)
    }

    @Test("Drawing the picker writes nothing, and shows the range's nearest end")
    func drawingWritesNothing() {
        let stored = date(2026, 3, 5)
        let sink = Sink(stored)
        // The first focusable takes the focus under this context, so the
        // picker is drawn focused as well.
        let context = makeRenderContext(width: 40, height: 3)
        var text = ""
        for _ in 0..<3 {
            text = renderToBuffer(picker(sink, from: date(2026, 6, 10)), context: context)
                .lines.map(\.stripped).joined(separator: "\n")
        }
        #expect(sink.writes == 0, "the picker wrote \(sink.writes) times while it was only drawn")
        #expect(sink.value == stored)
        #expect(text.contains("2026-06-10"), "\(text)")
    }

    @Test("A bound that moves on at every frame, as Date()... does, leaves the date as it was")
    func movingBoundWritesNothing() {
        let stored = date(2026, 3, 5, 9, 0)
        let sink = Sink(stored)
        let context = makeRenderContext(width: 40, height: 3)
        for minute in 1...5 {
            _ = renderToBuffer(picker(sink, from: date(2026, 3, 5, 9, minute)), context: context)
        }
        #expect(sink.writes == 0, "the picker wrote \(sink.writes) times while it was only drawn")
        #expect(sink.value == stored)
    }

    @Test("Taking the focus writes nothing")
    func focusWritesNothing() {
        let sink = Sink(date(2026, 3, 5))
        handler(sink, from: date(2026, 6, 10)).onFocusReceived()
        #expect(sink.writes == 0)
    }

    @Test("An edit starts from the date shown, and stays within the range")
    func editsStartFromTheDateShown() {
        let earliest = date(2026, 6, 10)
        let up = Sink(date(2026, 3, 5))
        let rising = handler(up, from: earliest)
        rising.activeIndex = 2  // day
        _ = rising.handleKeyEvent(KeyEvent(key: .up))
        #expect(up.value == date(2026, 6, 11), "\(up.value)")

        let down = Sink(date(2026, 3, 5))
        let falling = handler(down, from: earliest)
        falling.activeIndex = 2  // day
        _ = falling.handleKeyEvent(KeyEvent(key: .down))
        #expect(down.value >= earliest, "\(down.value)")
    }
}
