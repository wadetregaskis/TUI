//  🖥️ TUI — A Terminal UI framework for Swift
//  ScrollWindowRowRecheckTests.swift
//
//  The rows of an eager column in a scroll view's content are re-checked
//  across frames whose scroll window moved (WINDOW-KEY). The column handed
//  its own context, window and all, to every row, though a row among several
//  is never at the origin the window names and so never reads it; and the
//  window changes with every line scrolled, and every line a bottom-anchored
//  view's content gains or loses. So every such row compared equal after a
//  write above it and was refused by its environment: about 1,350 rows a
//  frame of `app-shapes/chat-eager`. An eager row, a `ZStack` and an app's
//  `Layout` handed their children the window the same way (WINDOW-KEY-2).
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
@testable import TUIView

/// What the reader's page reads: how many lines stand above its scroll view.
@Observable
private final class Header {
    var lines = 1
}

/// What the feed reads: the first message of the dozen it shows.
@Observable
private final class Feed {
    var start = 0
}

/// A chat bubble's row: a bordered, padded label on one side or the other.
@ViewBuilder
private func bubble(_ text: String, mine: Bool) -> some View {
    HStack(spacing: 0) {
        if mine { Spacer() }
        Text(text).padding(.horizontal, 1).border()
        if !mine { Spacer() }
    }
}

/// A dozen bubbles of a conversation in an eager column, anchored at its end,
/// as `chat-eager` shows them: moving the dozen on by one drops the first and
/// adds a message of another height, so the content's height changes, and with
/// it the offset the anchor keeps, while the eleven bubbles shown before and
/// after are the same values.
///
/// The anchor moves the offset after the frame that drew the change, so it is
/// the NEXT write's frame whose rows are re-checked under a moved window: the
/// one `chat-eager` makes every frame.
private struct FeedPage: View {
    let feed: Feed

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(feed.start..<(feed.start + 12), id: \.self) { index in
                    // Five more words for each step of `index % 5`, wrapped:
                    // message 12 is two lines taller than message 0.
                    bubble(
                        "row\(index)" + String(repeating: " word", count: (index % 5) * 5),
                        mine: index.isMultiple(of: 2))
                }
            }
        }
        .defaultScrollAnchor(.bottom)
    }
}

/// Draws the scroll window's offset, as its environment holds it, on each of
/// its lines: a view that reads the window.
private struct WindowOffsetProbe: View, Renderable {
    let lines: Int

    var body: Never { fatalError("WindowOffsetProbe renders via Renderable") }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        let text = context.environment.scrollContentWindow.map { "offset \($0.offset)" } ?? "no window"
        return FrameBuffer(lines: Array(repeating: text, count: lines))
    }
}

/// The probe as a row a re-check can serve: `Equatable`, and the same value
/// whatever the window says.
private struct OffsetRow: View, Equatable {
    let lines: Int

    var body: some View { WindowOffsetProbe(lines: lines) }
}

/// The probe the only row of an eager column, so at the scroll content's
/// origin, below header lines that take the viewport's: a line more of header
/// moves the window a line, and leaves the row's value as it was.
private struct ReaderPage: View {
    let header: Header

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<header.lines, id: \.self) { Text("head \($0)") }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) { OffsetRow(lines: 40) }
            }
            .defaultScrollAnchor(.bottom)
        }
    }
}

/// The other eager containers that draw every child they hold (WINDOW-KEY-2).
private enum Container: CaseIterable, Sendable {
    case row
    case layers
    case layout
}

/// A column written as a `Layout`: each subview as tall as it asks to be,
/// one under the other.
private struct ColumnLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> ViewSize {
        let width = proposal.width ?? 30
        let heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
        return ViewSize(width: width, height: heights.reduce(0, +))
    }

    func placeSubviews(in bounds: CellRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.y
        for subview in subviews {
            let height = subview.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil)).height
            subview.place(
                at: CellPoint(x: bounds.x, y: y), proposal: ProposedViewSize(width: bounds.width, height: height))
            y += height
        }
    }
}

/// `content` in `container`.
private struct Contained<Content: View>: View {
    let container: Container
    @ViewBuilder let content: Content

    var body: some View {
        switch container {
        case .row: HStack(alignment: .bottom, spacing: 1) { content }
        case .layers: ZStack(alignment: .bottomLeading) { content }
        case .layout: ColumnLayout { content }
        }
    }
}

/// Three bubbles beside a block a line taller at each step, in `container`,
/// anchored at its end: the block moves the content's height, and with it the
/// offset the anchor keeps, while the bubbles are the same values.
private struct GrowingPage: View {
    let feed: Feed
    let container: Container

    var body: some View {
        ScrollView {
            Contained(container: container) {
                ForEach(0..<3, id: \.self) { index in bubble("row\(index)", mine: false) }
                Text((0..<(20 + feed.start)).map { "line \($0)" }.joined(separator: "\n"))
            }
        }
        .defaultScrollAnchor(.bottom)
    }
}

/// Three bubbles of wrapped words beside a block of lines, in an eager row
/// too narrow for their words on one line, the scroll content's only view,
/// anchored at its end, as `chat-hstack` lays its bubbles out (WINDOW-KEY-2).
/// The row squeezes the bubbles below their natural widths, so a layout of
/// them made at one height does not hold at another, and its draw lays the
/// row out again (`drawnRow(context:)`), measuring the bubbles itself. A line
/// more of padding above the row at each step moves the content's height,
/// and with it the offset the anchor keeps, while the row is the same value
/// at the same size.
private struct SqueezedRowPage: View {
    let feed: Feed

    var body: some View {
        ScrollView {
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(0..<3, id: \.self) { index in
                    bubble("row\(index)" + String(repeating: " word", count: 6), mine: false)
                }
                Text((0..<20).map { "line \($0)" }.joined(separator: "\n"))
            }
            .padding(.top, feed.start)
        }
        .defaultScrollAnchor(.bottom)
    }
}

/// The probe the only child of `container`, so at the scroll content's
/// origin, below header lines that take the viewport's.
private struct ContainedReaderPage: View {
    let header: Header
    let container: Container

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<header.lines, id: \.self) { Text("head \($0)") }
            ScrollView {
                Contained(container: container) { OffsetRow(lines: 40) }
            }
            .defaultScrollAnchor(.bottom)
        }
    }
}

@MainActor
@Suite("An eager column's rows are re-checked across a moved scroll window")
struct ScrollWindowRowRecheckTests {
    @MainActor
    private final class Driver {
        let app: TestApp
        private var now: Int64 = 0

        init<Content: View>(@ViewBuilder _ content: @escaping () -> Content) {
            app = TestApp(width: 30, height: 16, content: content)
            frames()
        }

        func frames() {
            frame()
            frame()
        }

        func frame() {
            now += 16_666_667
            app.frame(atNanos: now)
        }

        var counts: RevalidationState.Counts { app.renderCache.revalidation.counts }
        var screen: String { app.screen.styledLines.map(\.stripped).joined(separator: "\n") }
    }

    @Test("A row among several, which never reads the window, is served when only the window moved")
    func rowsAmongSeveralAreServed() {
        let feed = Feed()
        let driver = Driver { FeedPage(feed: feed) }
        #expect(driver.screen.contains("row11"), "\(driver.screen)")
        // Drawn at the offset before the change; the anchor moves it after.
        feed.start = 1
        driver.frame()
        // Re-checked under the moved window: rows 2 to 12, drawn under the last.
        let before = driver.counts
        feed.start = 2
        driver.frame()
        let after = driver.counts
        #expect(after.rechecked >= before.rechecked + 11, "the bubbles were drawn again: \(after)")
        #expect(after.unequalEnvironments == before.unequalEnvironments, "\(after)")
        driver.frames()
        #expect(driver.screen.contains("row13"), "the new message is shown: \(driver.screen)")
    }

    @Test("The rows' kept stamp is walked against the frame's once a frame, not once a row (WINDOW-KEY-2)")
    func keptStampWalkedOncePerFrame() {
        let feed = Feed()
        let driver = Driver { FeedPage(feed: feed) }
        let stamps = driver.app.renderCache.revalidation.stamps
        feed.start = 1
        driver.frame()
        // Some frames' anchor is new, and every row's re-check then compares
        // two stamps that are equal and not one object: 25 walks a frame for
        // 25 re-checks with the pairs not kept, 3 with them (the rows hold
        // three kept stamps among them).
        var walkedInAll = 0
        for start in 2...5 {
            let before = (driver.counts, stamps.counts.equivalentWalks)
            feed.start = start
            driver.frame()
            let rechecked = driver.counts.rechecked - before.0.rechecked
            let walked = stamps.counts.equivalentWalks - before.1
            walkedInAll += walked
            #expect(rechecked >= 11, "the bubbles were drawn again: \(driver.counts)")
            #expect(walked <= 3, "\(walked) walks for \(rechecked) re-checks")
        }
        #expect(walkedInAll > 0, "no frame compared stamps on two anchors: the case is not reached")
    }

    @Test("A row at the origin, which reads the window, is drawn again when it moves")
    func readerAtTheOriginIsRedrawn() throws {
        let header = Header()
        try expectRedrawnWhenTheWindowMoves(header: header, Driver { ReaderPage(header: header) })
    }

    @Test(
        "A child among several of an eager row, layers or layout is served when only the window moved (WINDOW-KEY-2)",
        arguments: Container.allCases)
    private func childrenAmongSeveralAreServed(in container: Container) {
        let feed = Feed()
        let driver = Driver { GrowingPage(feed: feed, container: container) }
        // Drawn at the offset before the change; the anchor moves it after.
        feed.start = 1
        driver.frame()
        let before = driver.counts
        feed.start = 2
        driver.frame()
        let after = driver.counts
        #expect(after.rechecked >= before.rechecked + 3, "the bubbles were drawn again: \(after)")
        #expect(after.unequalEnvironments == before.unequalEnvironments, "\(after)")
    }

    @Test("The bubbles of an eager row whose draw lays it out again are served when only the window moved")
    func childrenOfARowLaidOutAgainAreServed() {
        let feed = Feed()
        let driver = Driver { SqueezedRowPage(feed: feed) }
        #expect(driver.screen.contains("line 19"), "\(driver.screen)")
        // Each step moves the window a line. The bubbles' measures under the
        // draw's layout were refused on the window, 6 a frame, with the draw
        // laying the row out in the row's own context.
        for start in 1...4 {
            let before = driver.counts
            feed.start = start
            driver.frame()
            let after = driver.counts
            #expect(after.rechecked >= before.rechecked + 3, "the bubbles were drawn again: \(after)")
            #expect(after.unequalEnvironments == before.unequalEnvironments, "\(after)")
        }
    }

    @Test(
        "The only child of an eager row, layers or layout, at the origin, is drawn again when the window moves",
        arguments: Container.allCases)
    private func onlyChildAtTheOriginIsRedrawn(in container: Container) throws {
        let header = Header()
        try expectRedrawnWhenTheWindowMoves(
            header: header, Driver { ContainedReaderPage(header: header, container: container) })
    }

    /// That the probe on `driver`'s page draws the window's offset, and draws
    /// it moved by two lines when `header` gains two.
    private func expectRedrawnWhenTheWindowMoves(header: Header, _ driver: Driver) throws {
        let offset = { (screen: String) in
            screen.split(separator: "\n").lazy.compactMap { line -> Int? in
                guard let range = line.range(of: "offset ") else { return nil }
                return Int(line[range.upperBound...].prefix { $0.isNumber })
            }.first
        }
        let first = try #require(offset(driver.screen), "the probe drew no window: \(driver.screen)")
        header.lines = 3
        driver.frames()
        let moved = try #require(offset(driver.screen), "\(driver.screen)")
        #expect(moved == first + 2, "the probe was served with the window it was drawn under: \(driver.screen)")
    }
}
