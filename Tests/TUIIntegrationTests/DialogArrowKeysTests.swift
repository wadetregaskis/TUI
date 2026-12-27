//  🖥️ TUI — A Terminal UI framework for Swift
//  DialogArrowKeysTests.swift
//
//  ← and → in a dialog's row of buttons go to the button on that side. In a
//  confirmation dialog laid out in a row they went the other way: the buttons
//  were in the focus ring in the column's order, and drawn in another.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
import TUIPresentation
import TUITesting

private final class Presses: @unchecked Sendable {
    var log: [String] = []
}

@MainActor
@Suite("The arrow keys among a dialog's buttons")
struct DialogArrowKeysTests {
    private struct Page: View {
        let presses: Presses
        let isConfirmation: Bool
        @State private var shows = true
        var body: some View {
            if isConfirmation {
                Text("Page").confirmationDialog("Close the document?", isPresented: $shows) { buttons }
                    .dialogButtonAxis(.horizontal)
            } else {
                Text("Page").alert("Close the document?", isPresented: $shows) { buttons }
            }
        }
        @ViewBuilder private var buttons: some View {
            Button("Save") { presses.log.append("Save") }
            Button("Revert") { presses.log.append("Revert") }
            Button("Cancel", role: .cancel) { presses.log.append("Cancel") }
        }
    }

    /// The dialog's buttons as they stand on their row, and the one Return
    /// presses after `keys`.
    private func pressed(after keys: [Key], isConfirmation: Bool) throws -> (row: [String], pressed: String?) {
        let presses = Presses()
        let app = TestApp(width: 80, height: 16) { Page(presses: presses, isConfirmation: isConfirmation) }
        app.advance(by: .milliseconds(50))
        let line = try #require(app.screen.lines.first { $0.contains("Cancel") })
        let row = ["Save", "Revert", "Cancel"]
            .compactMap { name in line.range(of: name).map { (name, $0.lowerBound) } }
            .sorted { $0.1 < $1.1 }.map(\.0)
        for key in keys {
            app.press(key)
            app.advance(by: .milliseconds(20))
        }
        app.press(.enter)
        return (row, presses.log.last)
    }

    @Test("Left and Right go to the button on that side, and stop at the ends", arguments: [true, false])
    func arrowsFollowTheRow(isConfirmation: Bool) throws {
        let (row, first) = try pressed(after: [], isConfirmation: isConfirmation)
        #expect(row.count == 3)
        let opened = try #require(first)
        let start = try #require(row.firstIndex(of: opened))
        for steps in 1...3 {
            #expect(
                try pressed(after: Array(repeating: .left, count: steps), isConfirmation: isConfirmation).pressed
                    == row[max(0, start - steps)], "\(steps) to the left in \(row), from \(row[start])")
            #expect(
                try pressed(after: Array(repeating: .right, count: steps), isConfirmation: isConfirmation).pressed
                    == row[min(2, start + steps)], "\(steps) to the right in \(row), from \(row[start])")
        }
    }

    @Test("A confirmation opens on its first button, and Tab goes on through the others to Cancel")
    func tabKeepsItsOrder() throws {
        #expect(try pressed(after: [], isConfirmation: true).pressed == "Save")
        #expect(try pressed(after: [.tab], isConfirmation: true).pressed == "Revert")
        #expect(try pressed(after: [.tab, .tab], isConfirmation: true).pressed == "Cancel")
        #expect(try pressed(after: [.tab, .tab, .tab], isConfirmation: true).pressed == "Save")
    }

    /// A confirmation of three buttons: stacked in 30 columns, on one row in 80.
    private struct WidePage: View {
        let presses: Presses
        @State private var shows = true
        var body: some View {
            Text("Page").confirmationDialog("Close the document?", isPresented: $shows) {
                Button("Save changes") { presses.log.append("Save") }
                Button("Revert it") { presses.log.append("Revert") }
                Button("Cancel", role: .cancel) { presses.log.append("Cancel") }
            }
            .dialogButtonAxis(.horizontal)
        }
    }

    /// Whether the dialog's buttons stand on one row.
    private func isRow(_ app: TestApp) -> Bool {
        app.screen.lines.contains { $0.contains("Save changes") && $0.contains("Cancel") }
    }

    @Test(
        "A resize that takes the buttons between a column and a row leaves the focus on its button",
        arguments: [30, 80], [0, 1, 2])
    func resizeKeepsTheFocusedButton(width: Int, tabs: Int) {
        let presses = Presses()
        let app = TestApp(width: width, height: 20) { WidePage(presses: presses) }
        app.advance(by: .milliseconds(50))
        #expect(isRow(app) == (width == 80), "\(app.screen)")
        for _ in 0..<tabs {
            app.press(.tab)
            app.advance(by: .milliseconds(20))
        }
        app.resize(width: width == 30 ? 80 : 30, height: 20)
        app.advance(by: .milliseconds(50))
        #expect(isRow(app) == (width == 30), "the resize flips the layout: \(app.screen)")
        app.press(.enter)
        // Tab goes Save, Revert, Cancel either way.
        #expect(presses.log == [["Save", "Revert", "Cancel"][tabs]])
    }
}
