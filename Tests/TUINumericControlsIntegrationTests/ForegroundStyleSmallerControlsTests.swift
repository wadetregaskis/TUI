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

    /// A tab view's tabs, which keep the palette's colours.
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

    // Probe: `Tools/SwiftUIProbes/Foreground style on controls (FGSWEEP)/fgsweep.out`, "TabView labels" and
    // "DatePicker labelsHidden". The owner agreed that TUI does the same, 2026-12-29.
    /// As in SwiftUI on the Mac, a tab view's tabs and the date in a date
    /// picker are the control's own and not text the style is for.
    @Test("A tab view's tabs keep the palette's colours")
    func tabs() throws { try Self.expectUnstyled(.tabs) }

    @Test("A date picker's date keeps the palette's colours, though its label takes the style")
    func datePickerValue() throws {
        // Mid 1970 in every time zone.
        let date = Date(timeIntervalSince1970: 200 * 86_400)
        try Self.expectUnstyled(
            ForegroundStyleProbe("DatePicker's date", ["70"]) {
                DatePicker("Hello", selection: .constant(date), displayedComponents: .date)
            })
    }

    /// Each of the probe's words is drawn in the ink it has with no style
    /// stated, which is not the style's.
    private static func expectUnstyled(_ probe: ForegroundStyleProbe) throws {
        typealias Sweep = ForegroundStyleReachesContentTests
        let styled = Sweep.rows(probe.make())
        let plain = Sweep.rows(probe.make(), style: nil)
        for word in probe.words {
            let found = try #require(Sweep.cells(of: word, in: styled), "\(word) is not on screen")
            let bare = try #require(Sweep.cells(of: word, in: plain), "\(word) is not on screen, unstyled")
            #expect(found.map(\.ink) == bare.map(\.ink), "\(probe): \(word) is not in the palette's colours")
            #expect(!found.contains { $0.ink == Sweep.ink(Sweep.stated) }, "\(probe): \(word) is in the style")
        }
    }
}
