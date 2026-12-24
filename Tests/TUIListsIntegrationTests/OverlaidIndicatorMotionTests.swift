//  🖥️ TUI — A Terminal UI framework for Swift
//  OverlaidIndicatorMotionTests.swift
//
//  A scrolling view placed `.overContent` draws its indicators
//  for the pointer, and so watches the pointer, which a terminal reports only
//  when asked for motion. It asks only while it has an indicator to show:
//  content that fits shows none, so a page of short lists and tables leaves
//  motion off; one that comes to overflow asks from that frame, and stops
//  asking once it fits again.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Observation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIFoundation
import TUITables
import TUITesting
import TUITextInput

@MainActor
@Suite("Overlaid indicators ask for motion only with something to show")
struct OverlaidIndicatorMotionTests {
    @MainActor @Observable
    final class Lines {
        var count = 3
    }

    private struct Row: Identifiable {
        let id: Int
        var name: String { "row \(id)" }
    }

    enum Kind: String, CaseIterable, CustomTestStringConvertible {
        case scrollView, list, table, textEditor
        var testDescription: String { rawValue }
    }

    private struct Page: View {
        let kind: Kind
        let lines: Lines
        var body: some View {
            let count = lines.count
            switch kind {
            case .scrollView:
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(0..<count, id: \.self) { Text("row \($0)") }
                    }
                }
                .frame(width: 20, height: 8)
            case .list:
                List(0..<count, id: \.self) { Text("row \($0)") }
                    .frame(width: 20, height: 8)
            case .table:
                Table((0..<count).map(Row.init(id:))) { TableColumn("Name", value: \Row.name) }
                    .frame(width: 20, height: 10)
            case .textEditor:
                TextEditor(text: .constant((0..<count).map { "line \($0)" }.joined(separator: "\n")))
                    .frame(width: 20, height: 8)
            }
        }
    }

    @Test("Motion is asked for while the content overflows, and not while it fits", arguments: Kind.allCases)
    func motionFollowsTheOverflow(_ kind: Kind) {
        let lines = Lines()
        let app = TestApp(width: 30, height: 12) { Page(kind: kind, lines: lines).scrollIndicatorPlacement(.overContent) }
        var now: Int64 = 0
        func frames() -> Bool {
            for _ in 0..<2 {
                now += 16_666_667
                app.frame(atNanos: now)
            }
            return app.services.mouseEventDispatcher.effectiveSupport(baseConfig: .disabled).motion
        }
        #expect(!frames(), "\(kind) fits, and asks for motion: \(app.screen.lines)")
        lines.count = 40
        #expect(frames(), "\(kind) overflows, and does not ask for motion: \(app.screen.lines)")
        lines.count = 3
        #expect(!frames(), "\(kind) fits again, and still asks for motion: \(app.screen.lines)")
    }

    // The dispatcher asks for a frame only where a handler says it changed something.
    @Test("The pointer coming over the content and leaving it each ask for a frame, and moving inside does not",
        arguments: Kind.allCases)
    func crossingsAskForAFrame(_ kind: Kind) {
        let lines = Lines()
        lines.count = 40
        let app = TestApp(width: 30, height: 12) { Page(kind: kind, lines: lines).scrollIndicatorPlacement(.overContent) }
        for frame in 1...2 { app.frame(atNanos: Int64(frame) * 16_666_667) }
        let dispatcher = app.services.mouseEventDispatcher
        func move(x: Int, y: Int) -> Bool {
            dispatcher.dispatch(MouseEvent(button: .none, phase: .moved, x: x, y: y))
        }
        // The content is in the top-left corner, and ends short of the bottom right.
        _ = move(x: 29, y: 11)
        #expect(move(x: 5, y: 4), "came over the \(kind)")
        #expect(!move(x: 6, y: 4), "moved within the \(kind)")
        #expect(move(x: 29, y: 11), "left the \(kind)")
    }

    /// A page whose focus is elsewhere, so that `kind` has its indicators for
    /// the pointer alone; scrolling both ways where it can.
    private struct Unfocused: View {
        let kind: Kind
        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                Button("Elsewhere") {}
                switch kind {
                case .scrollView:
                    ScrollView([.horizontal, .vertical]) {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(0..<40, id: \.self) { Text(verbatim: "row \($0) and a good deal more of it") }
                        }
                    }
                    .frame(width: 20, height: 8)
                case .list:
                    List(0..<40, id: \.self) { Text(verbatim: "row \($0)") }.frame(width: 20, height: 8)
                case .table:
                    Table((0..<40).map(Row.init(id:))) {
                        TableColumn("Name", value: \Row.name).width(min: 12, ideal: 12)
                        TableColumn("Again", value: \Row.name).width(min: 12, ideal: 12)
                        TableColumn("And again", value: \Row.name).width(min: 12, ideal: 12)
                    }
                    .frame(width: 20, height: 10)
                case .textEditor:
                    TextEditor(text: .constant((0..<40).map { "line \($0)" }.joined(separator: "\n")))
                        .frame(width: 20, height: 8)
                }
            }
        }
    }

    /// The bar is what the pointer came for: it stays under the pointer, at
    /// every cell of it.
    @Test("The indicators stay while the pointer is over the bar they drew", arguments: Kind.allCases)
    func staysUnderThePointer(_ kind: Kind) {
        // A terminal wide enough that a table shows more than its first column.
        let app = TestApp(width: 100, height: 30) { Unfocused(kind: kind).scrollIndicatorPlacement(.overContent) }
        var now: Int64 = 0
        func frame() -> [[Character]] {
            now += 16_666_667
            app.frame(atNanos: now)
            return app.screen.lines.map { Array($0.padding(toLength: 30, withPad: " ", startingAt: 0)) }
        }
        func move(_ x: Int, _ y: Int) {
            _ = app.services.mouseEventDispatcher.dispatch(MouseEvent(button: .none, phase: .moved, x: x, y: y))
        }
        func screen(_ x: Int, _ y: Int) -> [[Character]] {
            move(x, y)
            _ = frame()
            return frame()
        }
        /// Whether every one of the frames after the pointer moves shows `expected`: a bar that hid as the
        /// pointer reached it was back a frame later, the pointer being over the rows again.
        func stays(at x: Int, _ y: Int, as expected: [[Character]]) -> Bool {
            move(x, y)
            return (0..<3).allSatisfy { _ in frame() == expected }
        }
        let away = screen(29, 13)
        let over = screen(5, 5)
        // Each cell of the indicators, and the empty track between a bar's ends.
        let drawn = away.indices.flatMap { y in (0..<30).filter { over[y][$0] != away[y][$0] }.map { (x: $0, y: y) } }
        #expect(!drawn.isEmpty, "precondition: the indicators show for the pointer")
        if kind == .table || kind == .scrollView {
            #expect(Set(drawn.map(\.y)).contains { row in drawn.count { $0.y == row } > 2 }, "and one is horizontal")
        }
        for cell in drawn {
            #expect(stays(at: cell.x, cell.y, as: over), "\(kind) at \(cell): \(app.screen)")
        }
        if let column = drawn.map(\.x).max(), let first = drawn.map(\.y).min(), let last = drawn.map(\.y).max() {
            for y in first...last { #expect(stays(at: column, y, as: over), "\(kind) on the track, row \(y): \(app.screen)") }
        }
        #expect(screen(29, 13) == away)
    }
}
