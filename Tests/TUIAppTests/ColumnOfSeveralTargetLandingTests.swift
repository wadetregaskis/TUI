//  🖥️ TUI — A Terminal UI framework for Swift
//  ColumnOfSeveralTargetLandingTests.swift
//
//  H-71g: a titled lazy stack marked `scrollTargetLayout()`, `LazyVStack {
//  Text(title); ForEach(rows) }`, is drawn as a column of its views
//  (`_ImplicitColumnOfSeveral`, O-14 (c)) whose loop, pulled, draws only a
//  band of its rows. A scroll target behaviour over it lands every move where
//  it lands over the same rows in an eager `VStack`, which draws them all: a
//  line, ten, sixty or two hundred up or down, from the top, the middle and
//  the end. Before, the column reported only the rows its loop drew, so a
//  move of more than a screen found no row past the band and stopped at the
//  band's last (60 lines up from the middle stopped 35 short of the top); so
//  such a stack was left drawn whole, and its top row unheld (H-71f).
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUIView

@MainActor
@Suite("H-71g: a behaviour over a titled lazy stack lands where it does over an eager one")
struct ColumnOfSeveralTargetLandingTests {
    private typealias Frames = ScrollTargetFrames

    /// Where the titles stand beside the loop.
    enum Titles: String, CaseIterable, Sendable {
        case above, below, aboveAndBelow
    }

    /// The behaviour the scroll view lands its steps under.
    enum Behavior: String, CaseIterable, Sendable {
        case viewAligned, paging
    }

    /// Where the moves start.
    enum Place: String, CaseIterable, Sendable {
        case top, middle, end
    }

    /// The stack, lazy or the eager reference, its rows one line tall or, when
    /// `uneven`, every third two.
    @ViewBuilder private static func stack(
        _ titles: Titles, lazy: Bool, count: Int, spacing: Int, uneven: Bool
    ) -> some View {
        let rows = ForEach(0..<count, id: \.self) { index in
            Text(verbatim: uneven && index.isMultiple(of: 3) ? "row \(index)\n  more" : "row \(index)")
        }
        switch (titles, lazy) {
        case (.above, true):
            LazyVStack(alignment: .leading, spacing: spacing) {
                Text("title above")
                rows
            }
        case (.above, false):
            VStack(alignment: .leading, spacing: spacing) {
                Text("title above")
                rows
            }
        case (.below, true):
            LazyVStack(alignment: .leading, spacing: spacing) {
                rows
                Text("title below")
            }
        case (.below, false):
            VStack(alignment: .leading, spacing: spacing) {
                rows
                Text("title below")
            }
        case (.aboveAndBelow, true):
            LazyVStack(alignment: .leading, spacing: spacing) {
                Text("title above")
                rows
                Text("title below")
            }
        case (.aboveAndBelow, false):
            VStack(alignment: .leading, spacing: spacing) {
                Text("title above")
                rows
                Text("title below")
            }
        }
    }

    @ViewBuilder private static func view(
        _ titles: Titles, lazy: Bool, count: Int, spacing: Int, uneven: Bool, behavior: Behavior
    ) -> some View {
        let scroll = ScrollView {
            stack(titles, lazy: lazy, count: count, spacing: spacing, uneven: uneven).scrollTargetLayout()
        }
        switch behavior {
        case .viewAligned: scroll.scrollTargetBehavior(.viewAligned)
        case .paging: scroll.scrollTargetBehavior(.paging)
        }
    }

    /// Each move from `place`, made afresh: where it landed, and the line at
    /// the top of the frame.
    private static func landings(
        _ titles: Titles, lazy: Bool, count: Int, spacing: Int, uneven: Bool, behavior: Behavior, place: Place
    ) -> [String] {
        var log: [String] = []
        for move in [1, 10, 60, 200, -1, -10, -60, -200] {
            let frames = Frames(width: 30, height: 10)
            let view = view(titles, lazy: lazy, count: count, spacing: spacing, uneven: uneven, behavior: behavior)
            frames.render(view)
            frames.render(view)
            switch place {
            case .top: break
            case .middle: frames.scrollView?.scrollToOffset((frames.scrollView?.contentHeight ?? 0) / 2)
            case .end: _ = frames.scrollView?.handleKeyEvent(KeyEvent(key: .end))
            }
            frames.render(view)
            frames.render(view)
            let start = frames.scrollView?.scrollOffset ?? -1
            frames.scrollView?.userScrollFine(by: move)
            frames.render(view)
            frames.render(view)
            let top = frames.last.lines.first?.stripped.trimmingCharacters(in: .whitespaces) ?? ""
            log.append("\(move) from \(start): offset \(frames.scrollView?.scrollOffset ?? -1) top \(top)")
        }
        return log
    }

    @Test(
        "A move of a line, ten, sixty or two hundred lands where it does over the eager stack",
        arguments: Titles.allCases, Behavior.allCases)
    func landsAsTheEagerStack(_ titles: Titles, _ behavior: Behavior) {
        for count in [50, 250] {
            for spacing in [0, 1] {
                for uneven in [false, true] {
                    for place in Place.allCases {
                        let lazy = Self.landings(
                            titles, lazy: true, count: count, spacing: spacing, uneven: uneven, behavior: behavior,
                            place: place)
                        let eager = Self.landings(
                            titles, lazy: false, count: count, spacing: spacing, uneven: uneven, behavior: behavior,
                            place: place)
                        let label = "\(titles) \(behavior), \(count) rows, spacing \(spacing), uneven \(uneven), "
                            + "from the \(place)"
                        for (got, want) in zip(lazy, eager) where got != want {
                            Issue.record("\(label):\n  lazy  \(got)\n  eager \(want)")
                        }
                    }
                }
            }
        }
    }
}
