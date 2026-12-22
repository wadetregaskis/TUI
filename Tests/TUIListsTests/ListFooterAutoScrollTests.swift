//  🖥️ TUI — A Terminal UI framework for Swift
//  ListFooterAutoScrollTests.swift
//
//  A drag held on the last visible row of a list scrolls it, whatever stands
//  below the rows. The list told the auto-scroll zone that a footer is two
//  lines, a rule and one line of text: a footer of two lines, or three, put
//  the last row outside the lines that scroll, and the list scrolled only
//  once the pointer was over the footer, where no row can be.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUICore
@testable import TUIDragAndDrop
@testable import TUIFoundation
@testable import TUILists
@testable import TUITestSupport

@MainActor
@Suite("A drag held on a list's last row scrolls it, above a footer of any height")
struct ListFooterAutoScrollTests {
    private struct Track: Sendable {
        let name: String
    }

    /// A list with more rows than it shows, a drop destination, and a footer
    /// of `footerLines` lines.
    @MainActor
    private final class Fixture {
        let rows = "abcdefghijklmnopqrst".map(String.init)
        let footerLines: Int
        let separator: Bool
        let tui = TUIContext()
        var env = EnvironmentValues()

        init(footerLines: Int, separator: Bool = true) {
            self.footerLines = footerLines
            self.separator = separator
            env.focusManager = FocusManager()
            // A bar beside the rows, so no "more below" line stands between
            // the last row and what is under the rows.
            env.scrollIndicatorPlacement = .besideContent
            env.applyRuntimeServices(from: tui)
            tui.mouseEventDispatcher.setActiveSupport(.full)
            tui.dragAndDropSession.dispatcher = tui.mouseEventDispatcher
        }

        var dispatcher: MouseEventDispatcher { tui.mouseEventDispatcher }
        var session: DragAndDropSession { tui.dragAndDropSession }

        @discardableResult
        func render() -> FrameBuffer {
            dispatcher.beginRenderPass()
            session.beginFrame()
            let footerLines = footerLines
            let list = List(selection: .constant(String?.none)) {
                ForEach(rows, id: \.self) { Text($0) }
                    .dropDestination(for: Track.self) { _, _ in }
            } footer: {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(0..<footerLines, id: \.self) { Text(verbatim: "FOOT \($0)") }
                }
            }
            .listFooterSeparator(separator)
            .frame(width: 20, height: 14)
            var context = RenderContext(
                availableWidth: 20, availableHeight: 16, environment: env, tuiContext: tui)
            context.hasExplicitHeight = true
            let buffer = renderToBuffer(list, context: context)
            dispatcher.setRegions(buffer.hitTestRegions)
            return buffer
        }

        func label(_ buffer: FrameBuffer, onLine line: Int) -> String? {
            guard buffer.lines.indices.contains(line) else { return nil }
            let letters = String(buffer.lines[line].stripped.filter(\.isLetter))
            return rows.contains(letters) ? letters : nil
        }

        /// The last line that draws a row.
        func lastRowLine(_ buffer: FrameBuffer) -> Int? {
            buffer.lines.indices.last { label(buffer, onLine: $0) != nil }
        }

        /// The first row drawn.
        func firstRow(_ buffer: FrameBuffer) -> String? {
            buffer.lines.indices.lazy.compactMap { self.label(buffer, onLine: $0) }.first
        }

        /// Starts a drag from somewhere else and holds the pointer on `line`.
        func drag(toLine line: Int) {
            dispatcher.dispatch(MouseEvent(button: .left, phase: .pressed, x: 2, y: line))
            session.begin(payload: Track(name: "incoming"), preview: FrameBuffer(text: "x"))
            dispatcher.dispatch(MouseEvent(button: .left, phase: .dragged, x: 2, y: line))
            session.dragMoved()
        }

        /// Whether the rows scroll while the pointer is held where it is.
        func scrollsWhileHeld() -> Bool {
            var buffer = render()
            let before = firstRow(buffer)
            for tick in 0...8 {
                session.driveAutoScroll(nowNanos: UInt64(tick) &* 1_000_000_000)
                buffer = render()
            }
            return firstRow(buffer) != before
        }
    }

    @Test(
        "Held on the last visible row, the list scrolls",
        arguments: [(1, true), (2, true), (3, true), (2, false), (1, false)])
    func lastRowScrolls(footerLines: Int, separator: Bool) throws {
        let fixture = Fixture(footerLines: footerLines, separator: separator)
        let buffer = fixture.render()
        let footer = buffer.lines.filter { $0.stripped.contains("FOOT") }.count
        try #require(footer == footerLines, "\(buffer.lines.map(\.stripped))")
        let last = try #require(fixture.lastRowLine(buffer), "\(buffer.lines.map(\.stripped))")
        fixture.drag(toLine: last)
        #expect(fixture.scrollsWhileHeld(), "\(fixture.render().lines.map(\.stripped))")
    }

    @Test("Held on a footer of two lines, the list still scrolls")
    func footerStillScrolls() throws {
        let fixture = Fixture(footerLines: 2)
        let buffer = fixture.render()
        let footer = try #require(buffer.lines.firstIndex { $0.stripped.contains("FOOT 0") })
        fixture.drag(toLine: footer)
        #expect(fixture.scrollsWhileHeld(), "\(fixture.render().lines.map(\.stripped))")
    }

    @Test("Held four rows above the last, the list does not scroll")
    func middleDoesNotScroll() throws {
        let fixture = Fixture(footerLines: 2)
        let buffer = fixture.render()
        let last = try #require(fixture.lastRowLine(buffer))
        fixture.drag(toLine: last - 4)
        #expect(!fixture.scrollsWhileHeld(), "\(fixture.render().lines.map(\.stripped))")
    }
}
