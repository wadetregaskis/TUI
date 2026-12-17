//  🖥️ TUI — A Terminal UI framework for Swift
//  CompactDatePickerDisabledTests.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import Observation
import Testing

import TUIPickers
import TUITesting

@MainActor
@Observable
private final class CompactDateModel {
    var date = Date(timeIntervalSince1970: 1_790_000_000)
    var disabled = false
}

@MainActor
@Suite("Compact DatePicker respects View.disabled and closes its calendar when disabled")
struct CompactDatePickerDisabledTests {

    @Test("Disabling a compact DatePicker via environment closes its open calendar and keeps it closed on re-enable")
    func compactDatePickerClosesWhenDisabled() {
        let model = CompactDateModel()
        let app = TestApp(width: 40, height: 16) {
            VStack(alignment: .leading, spacing: 0) {
                DatePicker(
                    "Starts",
                    selection: Binding(get: { model.date }, set: { model.date = $0 }),
                    displayedComponents: .date
                )
                .datePickerStyle(.compact)
                .disabled(model.disabled)
                .environment(\.timeZone, TimeZone(identifier: "UTC")!)
            }
        }

        #expect(app.screen.contains("Starts"))
        // Open the calendar popover with Return.
        app.press(.enter)
        #expect(app.screen.contains("Su") || app.screen.contains("Mo"), "precondition: calendar popover opened:\n\(app.screen)")

        // Disabling via View.disabled(true) must close the popover.
        model.disabled = true
        #expect(!app.screen.contains("Su") && !app.screen.contains("Mo"), "calendar stayed open while disabled:\n\(app.screen)")

        // Re-enabling must not pop the calendar back open on its own.
        model.disabled = false
        #expect(!app.screen.contains("Su") && !app.screen.contains("Mo"), "calendar reopened on its own after re-enabling:\n\(app.screen)")
    }
}
