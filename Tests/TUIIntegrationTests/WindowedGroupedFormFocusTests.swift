//  🖥️ TUI — A Terminal UI framework for Swift
//  WindowedGroupedFormFocusTests.swift
//
//  WINDOWED-FOCUS: the focus in a windowed grouped `Form` (past 256 rows in
//  its sections' loops, in scroll content) as in the same form drawn whole:
//  Tab and Shift-Tab bring the row they focus into view wherever the loop
//  stands in its section, after the wheel has scrolled the focus away.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIForms
import TUITesting

@MainActor
@Suite("Windowed grouped form focus")
struct WindowedGroupedFormFocusTests {
    /// Where the long loop of buttons stands in the form.
    enum Placement: String, CaseIterable, Sendable {
        /// Alone in its section.
        case alone
        /// Between a row above it and one below it in its section.
        case flanked
        /// Flanked so, in a section below a short one.
        case flankedSecond
    }

    private static func app(_ placement: Placement, whole: Bool) -> TestApp {
        let app = TestApp(width: 40, height: 12) {
            form(placement).environment(\.drawsContainerRowsWhole, whole)
        }
        app.advance(by: .milliseconds(30))
        return app
    }

    @ViewBuilder
    private static func form(_ placement: Placement) -> some View {
        switch placement {
        case .alone:
            Form { Section("F") { buttons } }.formStyle(.grouped)
        case .flanked:
            Form {
                Section("F") {
                    Text("first")
                    buttons
                    Text("last")
                }
            }
            .formStyle(.grouped)
        case .flankedSecond:
            Form {
                Section("A") { Text("a") }
                Section("F") {
                    Text("first")
                    buttons
                    Text("last")
                }
            }
            .formStyle(.grouped)
        }
    }

    private static var buttons: some View {
        ForEach(0..<400, id: \.self) { Button("b\($0)") {}.focusID("b\($0)") }
    }

    /// Whether the button `id` names is on screen: its label followed by the
    /// button's trailing chrome, so `b3` is not found in `b30`.
    private static func shows(_ app: TestApp, _ id: String?) -> Bool {
        guard let id else { return false }
        return app.screen.lines.contains { $0.contains("\(id) ") }
    }

    /// The row Tab focuses after the wheel took the focused row away, the row
    /// Shift-Tab goes back to, and each of the next thirty Tab stops, on
    /// screen as in the form drawn whole. With the loop between two rows of
    /// its section, Tab moved the focus but brought none of those rows into
    /// view: the scroll view stayed where the wheel left it. The section's
    /// rows were framed two cells wider than its box offered them
    /// (`_FormSection.groupedChromeWidth`), and the clamp that cut them back
    /// dropped the regions the section's lazy stack carries outside its
    /// lines for the focused row off screen, so the scroll view never saw
    /// where the row was.
    @Test("Tab and Shift-Tab bring the focused row into view after the wheel", arguments: Placement.allCases)
    func tabRevealsAfterWheel(placement: Placement) {
        for whole in [false, true] {
            let app = Self.app(placement, whole: whole)
            app.press(.tab)
            app.press(.tab)
            let first = app.focusedID
            for _ in 0..<10 { app.scroll(.down, by: 5, at: CellPoint(x: 5, y: 5)) }
            #expect(!Self.shows(app, first), "\(placement) whole \(whole): the wheel left \(first ?? "nil") on screen")
            app.press(.tab)
            #expect(Self.shows(app, app.focusedID), "\(placement) whole \(whole) tab:\n\(app.screen)")
            app.press(.tab, modifiers: .shift)
            app.press(.tab, modifiers: .shift)
            #expect(Self.shows(app, app.focusedID), "\(placement) whole \(whole) shift-tab:\n\(app.screen)")
            var unseen: [String] = []
            for _ in 0..<30 {
                app.press(.tab)
                if !Self.shows(app, app.focusedID) { unseen.append(app.focusedID ?? "nil") }
            }
            #expect(unseen.isEmpty, "\(placement) whole \(whole): \(unseen)")
        }
    }
}
