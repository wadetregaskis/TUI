//  🖥️ TUI — A Terminal UI framework for Swift
//  GraphicalDatePickerCalendarChangeTests.swift
//
//  A `.graphical` date picker kept the first instant of the month it showed,
//  and read it in whatever calendar it was given next: from UTC to New York,
//  midnight on 1 December is 30 November, so the calendar turned back a month.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIAppTestSupport
@testable import TUIFoundation
import TUIPickers
@testable import TUITestSupport

@MainActor
@Suite("Graphical DatePicker under a new time zone or calendar")
struct GraphicalDatePickerCalendarChangeTests {
    /// The calendar for noon in UTC on 15 December 2026, drawn over and over.
    @MainActor
    private final class Page {
        let harness = InputChainHarness(width: 30, height: 10)
        var zone = "UTC"
        var identifier = Calendar.Identifier.gregorian

        func lines() -> [String] {
            var utc = Calendar(identifier: .gregorian)
            utc.timeZone = TimeZone(identifier: "UTC")!
            let date = utc.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 12))!
            return harness.frame(
                DatePicker("", selection: .constant(date), displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .environment(\.calendar, Calendar(identifier: identifier))
                    .environment(\.timeZone, TimeZone(identifier: zone)!)
                    .environment(\.locale, Locale(identifier: "en_US"))
            ).lines.map(\.stripped)
        }

        func click(x: Int, y: Int) {
            harness.mouse(MouseEvent(button: .left, phase: .pressed, x: x, y: y))
            harness.mouse(MouseEvent(button: .left, phase: .released, x: x, y: y))
        }
    }

    @Test("In a zone behind the first, it still shows the selection's month")
    func zoneBehind() {
        let page = Page()
        _ = page.lines()
        page.zone = "America/New_York"
        let lines = page.lines()
        #expect(lines.first?.contains("December 2026") == true, "\(lines)")
        #expect(lines.last { !$0.allSatisfy(\.isWhitespace) }?.contains("31") == true, "\(lines)")
    }

    @Test("A month turned to by hand stays the month shown")
    func turnedMonth() throws {
        let page = Page()
        let title = try #require(page.lines().first)
        let arrow = try #require(title.firstIndex(of: "▶"))
        page.click(x: title.distance(from: title.startIndex, to: arrow), y: 0)
        #expect(page.lines().first?.contains("January 2027") == true)
        page.zone = "America/New_York"
        #expect(page.lines().first?.contains("January 2027") == true, "\(page.lines())")
    }

    @Test("In another calendar, it shows that calendar's month of the selection")
    func anotherCalendar() {
        let page = Page()
        _ = page.lines()
        page.identifier = .hebrew
        let lines = page.lines()
        // 15 December 2026 is 5 Tevet 5787; 1 December is 21 Kislev.
        #expect(lines.first?.contains("Tevet") == true, "\(lines)")
    }
}
