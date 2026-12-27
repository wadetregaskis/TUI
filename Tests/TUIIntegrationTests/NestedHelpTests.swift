//  🖥️ TUI — A Terminal UI framework for Swift
//  NestedHelpTests.swift
//
//  Help on a view inside a view with help. Every hover observer whose region
//  holds the pointer hears it now (semantic audit item 31), so both help
//  views do, and the innermost is the candidate, as AppKit shows the tooltip
//  of the deepest view under the pointer. Until then only the outermost help
//  heard the pointer, and the inner help never showed.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Observation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
import TUITesting
@testable import TUITestSupport

/// Whether the column's extra row is in: a model, so that a test can add it as
/// the app's own work would, rather than by a key, which sends the pointer's
/// help away (`InputHandler.silencePointerTooltip(for:)`).
@MainActor
@Observable
final class NestedHelpRow {
    var extra = false
}

/// A row with help inside a column with help, at the top-left corner; the
/// test adds a row to the column, which changes its rectangle under a resting
/// pointer.
struct NestedHelpApp: App {
    let row: NestedHelpRow

    init() { row = NestedHelpRow() }

    init(row: NestedHelpRow) { self.row = row }

    var body: some Scene {
        WindowGroup {
            NestedHelpPage(row: row)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .tooltipDelay(0.1)
        }
        .mouseSupport(.full)
    }
}

struct NestedHelpPage: View {
    let row: NestedHelpRow

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("inner row").help("INNER-HELP")
            Text("outer row")
            if row.extra { Text("added row, wider than the rest") }
        }
        .help("OUTER-HELP")
    }
}

@MainActor
@Suite("Help inside help")
struct NestedHelpTests {
    @MainActor
    final class Driver {
        let row = NestedHelpRow()
        lazy var app = TestApp(NestedHelpApp(row: row), width: 50, height: 14)
        private(set) var now: Int64 = 0

        init() { step() }

        func step() {
            now += 16_666_667
            app.frame(atNanos: now)
        }

        func run(forSeconds seconds: Double) {
            let end = now + Int64(seconds * 1_000_000_000)
            while now < end { step() }
        }

        func shows(_ text: String) -> Bool { app.screen.lines.contains { $0.contains(text) } }

        func position(of text: String) -> (x: Int, y: Int)? {
            for (row, line) in app.screen.lines.enumerated() {
                if let range = line.range(of: text) {
                    return (line.distance(from: line.startIndex, to: range.lowerBound), row)
                }
            }
            return nil
        }

        func move(to point: (x: Int, y: Int)) {
            app.send(MouseEvent(button: .none, phase: .moved, x: point.x, y: point.y))
        }
    }

    @Test("Of two of one size, the inner's help shows, at every frame")
    func sameSizeShowsTheInner() throws {
        let app = TestApp(width: 40, height: 8) {
            VStack(spacing: 0) { Text("same size").help("INNER-HELP") }.help("OUTER-HELP")
        }
        app.advance(by: .milliseconds(16))
        let line = try #require(app.screen.lines.firstIndex { $0.contains("same size") })
        let x = app.screen.lines[line].prefix { $0 == " " }.count + 1
        app.send(MouseEvent(button: .none, phase: .moved, x: x, y: line))
        app.advance(by: .seconds(3))
        for frame in 0..<4 {
            #expect(app.screen.contains("INNER-HELP"), "frame \(frame): \(app.screen.lines)")
            #expect(!app.screen.contains("OUTER-HELP"))
            app.advance(by: .milliseconds(16))
        }
    }

    @Test("A hovered view of the same size taken away is the one that hears the pointer leave")
    func sameSizeInnerRemoved() throws {
        let row = NestedHelpRow()
        var heard: [String] = []
        let app = TestApp(width: 40, height: 8) {
            Group {
                if row.extra {
                    Text("same size")
                } else {
                    Text("same size").onHover { heard.append("inner \($0)") }
                }
            }
            .onHover { heard.append("outer \($0)") }
        }
        app.advance(by: .milliseconds(16))
        let line = try #require(app.screen.lines.firstIndex { $0.contains("same size") })
        let x = app.screen.lines[line].prefix { $0 == " " }.count + 1
        app.send(MouseEvent(button: .none, phase: .moved, x: x, y: line))
        app.advance(by: .milliseconds(16))
        #expect(heard.sorted() == ["inner true", "outer true"], "precondition: \(heard)")
        heard = []
        row.extra = true
        for _ in 0..<3 { app.advance(by: .milliseconds(16)) }
        #expect(!heard.contains("outer false"), "\(heard)")
        #expect(heard == ["inner false"])
    }

    @Test("Over the inner view its help shows; over the rest of the outer, the outer's")
    func innermostHelpShows() throws {
        let driver = Driver()
        let inner = try #require(driver.position(of: "inner row"))
        let outer = try #require(driver.position(of: "outer row"))
        driver.move(to: (inner.x + 1, inner.y))
        driver.run(forSeconds: 0.5)
        #expect(driver.shows("INNER-HELP"), "the inner view's help: \(driver.app.screen.lines)")
        #expect(!driver.shows("OUTER-HELP"))
        driver.move(to: (outer.x + 1, outer.y))
        driver.run(forSeconds: 0.5)
        #expect(driver.shows("OUTER-HELP"), "the outer view's help once the pointer leaves the inner")
        #expect(!driver.shows("INNER-HELP"))
    }

    /// The outer view's rectangle changes under a pointer resting on the
    /// inner one, so the reshape exits it and enters it again: entered last,
    /// it would be the candidate, though the pointer is still on the inner
    /// view.
    @Test("A reshape that re-enters the outer view leaves the inner view's help showing")
    func reshapeKeepsTheInnermost() throws {
        let driver = Driver()
        let inner = try #require(driver.position(of: "inner row"))
        driver.move(to: (inner.x + 1, inner.y))
        driver.run(forSeconds: 0.5)
        #expect(driver.shows("INNER-HELP"), "precondition")
        driver.row.extra = true
        driver.run(forSeconds: 0.5)
        #expect(driver.shows("than the rest"), "precondition: the column grew")
        #expect(driver.shows("INNER-HELP"), "the inner view's help: \(driver.app.screen.lines)")
        #expect(!driver.shows("OUTER-HELP"))
    }

    /// A child whose help reads as its container's is a candidate of its own,
    /// found by its identity rather than its text: matched on the text first,
    /// it took over the container's candidate as the pointer entered it, and
    /// leaving it for the container's padding took the container's away, so
    /// no tooltip showed until the pointer left the container and came back.
    @Test("Help nested in the same help is told apart by its owner")
    func sameTextIsToldApartByOwner() {
        let tooltips = TooltipState()
        tooltips.hovering("X", owner: "a", handlerID: nil, nowNanos: 0)
        tooltips.hovering("X", owner: "a/b", handlerID: nil, nowNanos: 1)
        #expect(tooltips.hovered?.owner == "a/b", "the child is the candidate: \(String(describing: tooltips.hovered?.owner))")
        tooltips.leaving("X", owner: "a/b")
        #expect(tooltips.hovered?.owner == "a", "the container's again: \(String(describing: tooltips.hovered?.owner))")
        #expect(tooltips.hovered?.sinceNanos == 0, "its delay already served")
    }

    /// The text still finds a candidate published with no owner, as the focus
    /// slot is.
    @Test("A candidate with no owner is still found by its text")
    func noOwnerFallsBackToText() {
        let tooltips = TooltipState()
        tooltips.hovering("X", handlerID: nil, nowNanos: 0)
        tooltips.leaving("X", owner: "a")
        #expect(tooltips.hovered == nil, "found by the text and gone")
    }

    /// The arriving view asked for a frame only when its own tooltip was due,
    /// so the container's stayed up, over a view it does not describe, until
    /// the inner delay ended.
    @Test("The outer's tooltip goes as the pointer moves onto the inner view, before the inner's is due")
    func outerTooltipGoesOnEnteringTheInner() throws {
        let app = TestApp(width: 50, height: 10) {
            VStack(alignment: .leading, spacing: 0) {
                Text("inner row").help("INNER-HELP")
                Text("outer row")
            }
            .help("OUTER-HELP")
            .tooltipDelay(1)
        }
        app.advance(by: .milliseconds(16))
        func cell(_ text: String) throws -> (x: Int, y: Int) {
            let y = try #require(app.screen.lines.firstIndex { $0.contains(text) })
            return (app.screen.lines[y].prefix { $0 == " " }.count + 1, y)
        }
        let (outer, inner) = (try cell("outer row"), try cell("inner row"))
        app.send(MouseEvent(button: .none, phase: .moved, x: outer.x, y: outer.y))
        app.advance(by: .seconds(2))
        #expect(app.screen.contains("OUTER-HELP"), "precondition: \(app.screen.lines)")

        // The move itself asks for the frame: one drawn for another reason
        // took the tooltip down, and with none it stayed.
        _ = app.takeFrameRequest()
        let asked = app.send(MouseEvent(button: .none, phase: .moved, x: inner.x, y: inner.y))
        #expect(asked || app.takeFrameRequest(), "arriving on the inner view asks for a frame")
        app.advance(by: .milliseconds(16))
        #expect(!app.screen.contains("OUTER-HELP"), "\(app.screen.lines)")
        #expect(!app.screen.contains("INNER-HELP"), "not yet due: \(app.screen.lines)")
        app.advance(by: .seconds(2))
        #expect(app.screen.contains("INNER-HELP"), "\(app.screen.lines)")
    }
}
