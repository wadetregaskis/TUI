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
//  frame of `app-shapes/chat-eager`.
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
        let driver = Driver { ReaderPage(header: header) }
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
