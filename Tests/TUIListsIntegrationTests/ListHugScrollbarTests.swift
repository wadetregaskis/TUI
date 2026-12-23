//  🖥️ TUI — A Terminal UI framework for Swift
//  ListHugScrollbarTests.swift
//
//  A list sized to fit its rows — a sidebar under
//  `.navigationSplitViewStyle(.sizeToFitFromLeft)`, or a list under
//  `.fixedSize(horizontal:)` — was made as wide as its widest row, with no
//  room for the scrollbar it draws once it has more rows than lines. The list
//  then kept a cell clear for the bar out of the rows' own width, so the
//  widest row wrapped, or lost the end of its title to "…".
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIApp
@testable import TUICore
@testable import TUIFoundation
import TUILists
import TUINavigation
import TUITesting
@testable import TUITestSupport

@MainActor
@Suite("A list sized to fit keeps room for the scrollbar it draws")
struct ListHugScrollbarTests {
    /// Twenty names, the widest second so that it is in sight.
    private static let names = ["Inbox", "Starred!!"] + (2..<20).map { "Box \($0)" }

    /// A split view eight lines tall whose sidebar is sized to fit `names`,
    /// its list holding the focus, drawn until it has settled.
    ///
    /// The two kinds of row are two lists, not one row with an `if` in it: a
    /// list reads a row's badge off the row's own view, and does not look
    /// for one inside a branch.
    private func sidebar(badged: Bool, placement: ScrollIndicatorPlacement) -> TestApp {
        badged
            ? sidebar(placement: placement) { Text($0).badge(3) }
            : sidebar(placement: placement) { Text($0) }
    }

    private func sidebar<Row: View>(
        placement: ScrollIndicatorPlacement, @ViewBuilder row: @escaping (String) -> Row
    ) -> TestApp {
        let app = TestApp(width: 60, height: 8) {
            NavigationSplitView {
                List(selection: .constant(String?.none)) {
                    ForEach(Self.names, id: \.self) { row($0) }
                }
                .scrollIndicatorPlacement(placement)
            } detail: {
                Text("DETAIL")
            }
            .navigationSplitViewStyle(.sizeToFitFromLeft)
            .inRegularSizeClasses()
        }
        app.press(.tab)
        app.advance(by: .milliseconds(50))
        app.advance(by: .milliseconds(50))
        return app
    }

    @Test(
        "A sidebar sized to fit shows its widest name whole beside its scrollbar",
        arguments: [false, true], [ScrollIndicatorPlacement.overContent, .besideContent])
    func sidebarKeepsItsWidestName(badged: Bool, placement: ScrollIndicatorPlacement) throws {
        let app = sidebar(badged: badged, placement: placement)
        try #require(!app.screen.contains("Box 19"), "the sidebar has more rows than lines: \(app.screen)")
        let line = try #require(app.screen.line(containing: "Starred"), "\(app.screen)")
        #expect(line.contains("Starred!!"), "the widest name is on one line, whole: \(app.screen)")
        #expect(!app.screen.contains("…"), "\(app.screen)")
        if badged { #expect(line.contains("3"), "and keeps its badge: \(app.screen)") }
    }

    @Test("A sidebar sized to fit is no wider for a scrollbar it does not draw")
    func noBarNoRoom() throws {
        func detailColumn(_ names: [String]) throws -> Int {
            let app = TestApp(width: 60, height: 12) {
                NavigationSplitView {
                    List(selection: .constant(String?.none)) {
                        ForEach(names, id: \.self) { Text($0) }
                    }
                } detail: {
                    Text("DETAIL")
                }
                .navigationSplitViewStyle(.sizeToFitFromLeft)
                .inRegularSizeClasses()
            }
            app.press(.tab)
            app.advance(by: .milliseconds(50))
            return try #require(app.screen.location(of: "DETAIL"), "\(app.screen)").x
        }
        // Three rows fit in twelve lines, twenty do not: the bar's cell is the
        // one cell between the two widths.
        let fitting = try detailColumn(Array(Self.names.prefix(3)))
        let overflowing = try detailColumn(Self.names)
        #expect(overflowing == fitting + 1, "fitting \(fitting), overflowing \(overflowing)")
    }

    @Test("A hugging list that overflows keeps a cell clear between its widest row and the bar", arguments: [false, true])
    func fixedSizeKeepsACellClear(badged: Bool) throws {
        func hugging<Row: View>(@ViewBuilder row: @escaping (String) -> Row) -> TestApp {
            TestApp(width: 60, height: 8) {
                List(selection: .constant(String?.none)) {
                    ForEach(Self.names, id: \.self) { row($0) }
                }
                .scrollIndicatorPlacement(.besideContent)
                .fixedSize(horizontal: true, vertical: false)
            }
        }
        let app = badged ? hugging { Text($0).badge(3) } : hugging { Text($0) }
        app.advance(by: .milliseconds(50))
        app.advance(by: .milliseconds(50))
        let line = try #require(app.screen.line(containing: "Starred"), "\(app.screen)")
        #expect(line.contains("Starred!!"), "\(app.screen)")
        #expect(!app.screen.contains("…"), "\(app.screen)")
        guard !badged else {
            #expect(line.contains("3"), "and keeps its badge: \(app.screen)")
            return
        }
        // The row's own text, then a cell, then the bar's cell and the border.
        let afterName = try #require(line.range(of: "Starred!!")).upperBound
        #expect(line[afterName...].hasPrefix(" "), "a cell is kept clear of the bar: '\(line)'")
    }
}
