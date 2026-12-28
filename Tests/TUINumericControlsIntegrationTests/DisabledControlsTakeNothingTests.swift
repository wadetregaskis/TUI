//  🖥️ TUI — A Terminal UI framework for Swift
//  DisabledControlsTakeNothingTests.swift
//
//  `.disabled(true)` on a control stops what it does: it is no Tab stop,
//  Return and Space do nothing, and neither does a click on it. Swept here
//  for the controls no other suite had under the modifier: a navigation link
//  (alone and as a list's row), a colour picker, a disclosure group, a menu,
//  the edit and paste buttons, and a button in a control group.
//
//  Each control is tried enabled first: a press that does nothing to an
//  enabled control shows nothing when it does nothing to a disabled one.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

import TUIColorPicker
@testable import TUIFoundation
import TUILists
import TUIMenus
import TUINavigation
import TUITesting
@testable import TUITestSupport

/// A control the sweep tries, alone on the screen.
enum DisabledSweepControl: String, CaseIterable, CustomTestStringConvertible, Sendable {
    case navigationLink, navigationLinkInList, navigationLinkInSelectableList
    case colorPicker, disclosureGroup, menu, editButton, pasteButton, controlGroupButton

    var testDescription: String { rawValue }

    /// The words to click on: the control's own, or its label; for a colour
    /// picker the first of its steppers' arrows, since its label takes no
    /// click.
    var label: String {
        switch self {
        case .editButton: "Edit"
        case .pasteButton: "Paste"
        case .colorPicker: "◀"
        default: "Go"
        }
    }

    /// Whether the control is a row of a list. The list is not what is
    /// disabled: it keeps its Tab stop, and its row can still be the selected
    /// one, so for these only following the link counts as acting.
    var isAListRow: Bool { self == .navigationLinkInList || self == .navigationLinkInSelectableList }

    /// Whether the control is the screen's only Tab stop.
    var isTheOnlyStop: Bool { !isAListRow }

    /// Whether a press does something this test can see. A paste button's
    /// does only with something on the clipboard, which a `TestApp` has no way
    /// to put there: for it, only the Tab stop is checked.
    var showsItsPress: Bool { self != .pasteButton }
}

@MainActor
@Suite("A disabled control takes no focus, key or click", .rendersEnglishUI)
struct DisabledControlsTakeNothingTests {
    /// What a control did, where that is not on the screen.
    private final class Record {
        var runs = 0
        var colour = Color.red
        var mode = EditMode.inactive
        var row: Int?
    }

    private func app(_ control: DisabledSweepControl, disabled: Bool, _ record: Record) -> TestApp {
        switch control {
        case .navigationLink:
            TestApp(width: 40, height: 10) {
                NavigationStack { NavigationLink("Go") { Text("Destination") }.disabled(disabled) }
            }
        case .navigationLinkInList:
            TestApp(width: 40, height: 10) {
                NavigationStack {
                    List { NavigationLink("Go") { Text("Destination") }.disabled(disabled) }
                }
            }
        case .navigationLinkInSelectableList:
            TestApp(width: 40, height: 10) {
                NavigationStack {
                    List(selection: Binding(get: { record.row }, set: { record.row = $0 })) {
                        NavigationLink("Go") { Text("Destination") }.disabled(disabled).tag(1)
                    }
                }
            }
        case .colorPicker:
            TestApp(width: 60, height: 24) {
                ColorPicker("Go", selection: Binding(get: { record.colour }, set: { record.colour = $0 }))
                    .disabled(disabled)
            }
        case .disclosureGroup:
            TestApp(width: 40, height: 10) {
                DisclosureGroup("Go") { Text("Destination") }.disabled(disabled)
            }
        case .menu:
            TestApp(width: 40, height: 10) {
                Menu("Go") { Button("Destination") { record.runs += 1 } }.disabled(disabled)
            }
        case .editButton:
            TestApp(width: 40, height: 10) {
                EditButton()
                    .environment(\.editMode, Binding(get: { record.mode }, set: { record.mode = $0 }))
                    .disabled(disabled)
            }
        case .pasteButton:
            TestApp(width: 40, height: 10) {
                PasteButton(payloadType: String.self) { _ in record.runs += 1 }.disabled(disabled)
            }
        case .controlGroupButton:
            TestApp(width: 40, height: 10) {
                ControlGroup { Button("Go") { record.runs += 1 } }.disabled(disabled)
            }
        }
    }

    /// Whether anything came of what was done to `app`: its screen's words
    /// differ from `before`, or the record does from a new one. For a row of a
    /// list, whether the link was followed.
    private func acted(
        _ control: DisabledSweepControl, _ app: TestApp, _ record: Record, since before: String
    ) -> Bool {
        if control.isAListRow { return app.screen.text.contains("Destination") }
        return app.screen.text != before || record.runs > 0 || record.mode != .inactive
    }

    @Test("Enabled, the control takes the focus, Return and a click", arguments: DisabledSweepControl.allCases)
    func enabledActs(_ control: DisabledSweepControl) throws {
        let record = Record()
        let keyed = app(control, disabled: false, record)
        #expect(keyed.focusedID != nil, "the control is a Tab stop")
        guard control.showsItsPress else { return }
        let before = keyed.screen.text
        keyed.press(.enter)
        #expect(acted(control, keyed, record, since: before), "Return does something")

        let clickedRecord = Record()
        let clicked = app(control, disabled: false, clickedRecord)
        try clicked.click(control.label)
        #expect(acted(control, clicked, clickedRecord, since: before), "a click does something")
    }

    @Test("Disabled, it takes none of them", arguments: DisabledSweepControl.allCases)
    func disabledTakesNothing(_ control: DisabledSweepControl) throws {
        let record = Record()
        let app = app(control, disabled: true, record)
        let before = app.screen.text
        if control.isTheOnlyStop {
            #expect(app.focusedID == nil, "focused \(app.focusedID ?? "")")
            app.press(.tab)
            #expect(app.focusedID == nil, "Tab does not land on it: \(app.focusedID ?? "")")
        }
        app.press(.enter)
        #expect(!acted(control, app, record, since: before), "Return:\n\(app.screen.text)")
        app.press(.space)
        #expect(!acted(control, app, record, since: before), "Space:\n\(app.screen.text)")
        try app.click(control.label)
        #expect(!acted(control, app, record, since: before), "a click:\n\(app.screen.text)")
        try app.click(control.label)
        app.press(.enter)
        #expect(!acted(control, app, record, since: before), "Return after a click:\n\(app.screen.text)")
    }
}
