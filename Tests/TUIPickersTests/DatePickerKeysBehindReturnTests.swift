//  🖥️ TUI — A Terminal UI framework for Swift
//  DatePickerKeysBehindReturnTests.swift
//
//  Keys read right behind the Return that opens a compact date picker's
//  calendar are the calendar's. The calendar takes the keys where it is drawn,
//  and Return only changed its state, so a Down behind it went to the field
//  and changed the part of the date the field was on.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
import TUIPickers
@testable import TUITestSupport

@MainActor
@Suite("Keys read behind the Return that opens a date picker's calendar")
struct DatePickerKeysBehindReturnTests {
    @MainActor
    private final class Model {
        var date = Date(timeIntervalSince1970: 1_800_000_000)
    }

    private static let utc = TimeZone(identifier: "UTC")!

    private func picker(_ model: Model) -> some View {
        DatePicker(
            "Starts", selection: Binding(get: { model.date }, set: { model.date = $0 }),
            displayedComponents: .date
        )
        .datePickerStyle(.compact)
        .environment(\.timeZone, Self.utc)
    }

    /// The whole days from `start` to `model`'s date.
    private func days(from start: Date, to model: Model) -> Int? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Self.utc
        return calendar.dateComponents([.day], from: start, to: model.date).day
    }

    @Test("Return then Down in one read opens the calendar and moves a week on")
    func returnThenDown() {
        let model = Model()
        let start = model.date
        let harness = InputChainHarness(width: 40, height: 16)
        harness.frame(picker(model))
        harness.frame(picker(model))
        harness.batch([.key(KeyEvent(key: .enter)), .key(KeyEvent(key: .down))]) { picker(model) }
        harness.frame(picker(model))
        #expect(days(from: start, to: model) == 7, "the Down went to the field: \(model.date)")
    }

    @Test("Return, Down, Return in one read leaves the day a week on, and the next Down is the field's")
    func returnDownReturn() {
        let model = Model()
        let start = model.date
        let harness = InputChainHarness(width: 40, height: 16)
        harness.frame(picker(model))
        harness.frame(picker(model))
        harness.batch(
            [.key(KeyEvent(key: .enter)), .key(KeyEvent(key: .down)), .key(KeyEvent(key: .enter))]
        ) { picker(model) }
        harness.frame(picker(model))
        #expect(days(from: start, to: model) == 7, "\(model.date)")
        // The calendar has closed: a Down now changes a part of the date in
        // the field, which is never a week on.
        harness.batch([.key(KeyEvent(key: .down))]) { picker(model) }
        #expect(days(from: start, to: model) != 14, "the calendar was still open: \(model.date)")
    }
}
