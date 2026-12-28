//  🖥️ TUI — A Terminal UI framework for Swift
//  ForegroundStyleSmallerControlsTests.swift
//
//  The controls `ForegroundStyleReachesContentTests` did not have: a menu's
//  trigger, a tab view's tabs, a control group's buttons, the edit and paste
//  buttons, and a date picker's value. Rows of the same sweep, with its
//  helpers, in a file of their own for that one's length.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
import TUILists
import TUIMenus
import TUIPickers
import TUITabs
@testable import TUITestSupport

extension ForegroundStyleProbe {
    /// The smaller controls: each draws words of the app's, or its own, as a
    /// label, and a label takes the style.
    static let smaller: [Self] = [
        Self("Menu's trigger") { Menu("Hello") { Button("Item") {} } },
        Self("ControlGroup's buttons", ["Hello", "World"]) {
            ControlGroup {
                Button("Hello") {}
                Button("World") {}
            }
        },
        Self("EditButton", ["Edit"]) { EditButton().environment(\.editMode, .constant(.inactive)) },
        Self("PasteButton", ["Paste"]) { PasteButton(payloadType: String.self) { _ in } },
    ]

    /// A tab view's tabs, which do not take the style today.
    static let tabs = Self("TabView's tabs", ["Hello", "World"]) {
        TabView {
            Tab("Hello", systemImage: "a.circle") { Text("One") }
            Tab("World", systemImage: "b.circle") { Text("Two") }
        }
        .frame(height: 5)
    }
}

@MainActor
@Suite("A smaller control's .foregroundStyle reaches the text in it", .rendersEnglishUI)
struct ForegroundStyleSmallerControlsTests {
    @Test("Its label takes the style", arguments: ForegroundStyleProbe.smaller)
    func smaller(_ probe: ForegroundStyleProbe) throws {
        try ForegroundStyleReachesContentTests.expectStyled(probe)
    }

    /// The report with what is drawn in place of the style, for the two
    /// tests below. A known issue fails once it stops occurring, so the fix
    /// takes these two wrappers off.
    private static let report = "tui-quality-e-foreground-style-stops-at-tab-labels-and-date-value"

    @Test("A tab view's tabs take the style")
    func tabs() {
        withKnownIssue("\(Self.report)") {
            try ForegroundStyleReachesContentTests.expectStyled(.tabs)
        }
    }

    /// The label was all the sweep looked at; the date is the app's too.
    @Test("A date picker's value takes the style with its label")
    func datePickerValue() {
        withKnownIssue("\(Self.report)") { try Self.expectDateStyled() }
    }

    private static func expectDateStyled() throws {
        // Mid 1970 in every time zone.
        let date = Date(timeIntervalSince1970: 200 * 86_400)
        let rows = ForegroundStyleReachesContentTests.rows(
            DatePicker("Hello", selection: .constant(date), displayedComponents: .date))
        let screen = rows.map { String($0.map(\.glyph)) }.joined(separator: "\n")
        let year = try #require(
            ForegroundStyleReachesContentTests.cells(of: "1970", in: rows)
                ?? ForegroundStyleReachesContentTests.cells(of: "70", in: rows),
            "no year on screen:\n\(screen)")
        for cell in year {
            #expect(
                cell.ink == ForegroundStyleReachesContentTests.ink(ForegroundStyleReachesContentTests.stated),
                "'\(cell.glyph)' of the year is not in the style:\n\(screen)")
        }
    }
}
