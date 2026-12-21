//  🖥️ TUI — A Terminal UI framework for Swift
//  LazyGridWindowingTests.swift
//
//  A `LazyVGrid` of more than one row, in scroll content, is drawn as a lazy
//  stack of its rows (`LayoutLineWindowing.swift`): it draws only the rows on
//  screen, a few dozen items or many thousands, and past the lazy stack's
//  threshold builds only those, whatever its item count; it draws what the
//  same grid laid out whole draws, and still reaches every item — by paging,
//  by End, by Tab and the arrows, and by `scrollTo` — keeping each item's
//  `@State` while its row is scrolled away.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Observation
import Testing

@testable import TUIFoundation
import TUIGrid
import TUITesting

/// Counts item bodies built.
@MainActor private final class Builds {
    var count = 0
}

@MainActor
@Suite("A LazyVGrid in scroll content builds only the rows on screen")
struct LazyGridWindowingTests {
    enum Shape: String, CaseIterable, Sendable {
        case fixed, flexible, adaptive, spaced
        /// The grid as the scroll view's whole content, not under a title.
        case direct
        /// Two sections, their headers pinned: each section's views are made
        /// as the sections are taken apart, so only its drawing is windowed.
        case sectioned

        /// The shapes that build only the rows on screen.
        static let unsectioned = allCases.filter { $0 != .sectioned }

        var columns: [GridItem] {
            switch self {
            case .fixed: Array(repeating: GridItem(.fixed(6)), count: 4)
            case .flexible: Array(repeating: GridItem(.flexible()), count: 3)
            case .adaptive, .direct, .sectioned: [GridItem(.adaptive(minimum: 6))]
            case .spaced: [GridItem(.adaptive(minimum: 7), spacing: 2)]
            }
        }
    }

    /// An item's text: two lines every seventh item, so rows differ in height.
    private static func label(_ index: Int) -> String {
        index.isMultiple(of: 7) ? "a\(index)\nmore" : "a\(index)"
    }

    private static func items(_ range: Range<Int>, builds: Builds) -> some View {
        ForEach(range, id: \.self) { index in
            builds.count += 1
            return Text(label(index))
        }
    }

    @ViewBuilder
    private static func grid(_ shape: Shape, items count: Int, builds: Builds) -> some View {
        if shape == .sectioned {
            LazyVGrid(columns: shape.columns, pinnedViews: .sectionHeaders) {
                ForEach(0..<2, id: \.self) { section in
                    Section {
                        items(section * count / 2..<(section + 1) * count / 2, builds: builds)
                    } header: {
                        Text(verbatim: "section \(section)")
                    }
                }
            }
        } else {
            LazyVGrid(
                columns: shape.columns, alignment: shape == .spaced ? .leading : .center,
                spacing: shape == .spaced ? 1 : nil
            ) {
                items(0..<count, builds: builds)
            }
        }
    }

    /// The grid in scroll content under a title and over a footer — or, for
    /// `.direct`, alone; laid out `whole`, every item built, as before rows
    /// were windowed: the twin the windowed drawing must match.
    private static func app(_ shape: Shape, items count: Int, builds: Builds, whole: Bool = false) -> TestApp {
        TestApp(width: 30, height: 12) {
            ScrollView {
                if shape == .direct {
                    grid(shape, items: count, builds: builds)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("title")
                        grid(shape, items: count, builds: builds)
                        Text("footer")
                    }
                }
            }
            .environment(\.drawsContainerRowsWhole, whole)
        }
    }

    /// The screen but its scrollbar's column: the thumb reads the windowed
    /// grid's estimated height, the whole one's exact one.
    private static func content(_ app: TestApp) -> [String] {
        app.screen.lines.map { String(($0 + String(repeating: " ", count: 30)).prefix(29)) }
    }

    @Test("A windowed grid draws what the whole one draws, at the top, paged, wheeled and at the end",
          arguments: Shape.allCases, [40, 600])
    func drawsWhatTheWholeOneDraws(_ shape: Shape, items: Int) {
        let lazy = Self.app(shape, items: items, builds: Builds())
        let whole = Self.app(shape, items: items, builds: Builds(), whole: true)
        func check(_ step: String) {
            #expect(
                Self.content(lazy) == Self.content(whole), "\(shape) \(items) \(step):\n\(lazy.screen)\n---\n\(whole.screen)")
        }
        check("top")
        for page in 1...3 {
            _ = lazy.press(.pageDown)
            _ = whole.press(.pageDown)
            check("page \(page)")
        }
        for tick in 1...3 {
            lazy.scroll(.down, by: 1, at: CellPoint(x: 5, y: 5))
            whole.scroll(.down, by: 1, at: CellPoint(x: 5, y: 5))
            check("wheel \(tick)")
        }
        _ = lazy.press(.end)
        _ = whole.press(.end)
        check("end")
        for tick in 1...3 {
            lazy.scroll(.up, by: 1, at: CellPoint(x: 5, y: 5))
            whole.scroll(.up, by: 1, at: CellPoint(x: 5, y: 5))
            check("wheel back \(tick)")
        }
        _ = lazy.press(.home)
        _ = whole.press(.home)
        check("home")
    }

    /// The items built on the first frame and on each of five page-downs.
    private static func builtPerStep(_ shape: Shape, items: Int) -> [Int] {
        let builds = Builds()
        let app = app(shape, items: items, builds: builds)
        _ = app.screen
        var counts = [builds.count]
        for _ in 0..<5 {
            builds.count = 0
            _ = app.press(.pageDown)
            counts.append(builds.count)
        }
        return counts
    }

    /// The first frame builds a screen of rows and the lazy stack's samples of
    /// them; a page step, the rows it brings on. Both the same at 2,000 items
    /// and at 10,000. (Laid out whole, every item on every frame: 10,000 a
    /// step.)
    @Test("Around 10,000 items, the first frame and a page build a screen of rows, the same as around 2,000",
          arguments: Shape.unsectioned)
    func builtItemsIndependentOfItemCount(_ shape: Shape) {
        let tenThousand = Self.builtPerStep(shape, items: 10_000)
        let twoThousand = Self.builtPerStep(shape, items: 2_000)
        #expect(tenThousand == twoThousand, "\(shape): \(twoThousand) \(tenThousand)")
        #expect(tenThousand[0] < 400, "\(shape): \(tenThousand)")
        #expect(tenThousand.dropFirst().allSatisfy { $0 < 100 }, "\(shape): \(tenThousand)")
    }

    @Test("Around 10,000 items, End shows the last item and the footer; Home brings the title back",
          arguments: Shape.allCases)
    func endReachesTheLastItem(_ shape: Shape) {
        let app = Self.app(shape, items: 10_000, builds: Builds())
        _ = app.press(.end)
        #expect(app.screen.contains("a9999"), "\(shape): \(app.screen)")
        if shape != .direct { #expect(app.screen.contains("footer"), "\(shape): \(app.screen)") }
        _ = app.press(.home)
        #expect(app.screen.lines[0].contains(shape == .direct ? "a0" : "title"), "\(shape): \(app.screen)")
    }

    /// Not a sectioned grid: a page down leaves its row under the pinned
    /// header, laid out whole or not.
    @Test("Paging reaches every item, in order", arguments: Shape.unsectioned)
    func pagingReachesEveryItem(_ shape: Shape) {
        let app = Self.app(shape, items: 600, builds: Builds())
        var seen = Set<Int>()
        func collect() {
            for line in app.screen.lines {
                for match in line.matches(of: /a(\d+)/) { if let item = Int(match.1) { seen.insert(item) } }
            }
        }
        collect()
        for _ in 0..<200 {
            _ = app.press(.pageDown)
            collect()
        }
        let missing = (0..<600).filter { !seen.contains($0) }
        #expect(missing.isEmpty, "\(shape): \(missing.count) items never drawn: \(missing.prefix(10))")
    }

    /// At or below the lazy stack's threshold the stack measures every row,
    /// as a `LazyVStack` of so few does, so every item is built: what it
    /// leaves out is drawing them.
    @Test("Up to 256 items, every item is built")
    func smallGridBuildsEveryItem() {
        let builds = Builds()
        let app = Self.app(.adaptive, items: 256, builds: builds)
        _ = app.screen
        #expect(builds.count >= 256, "\(builds.count)")
    }
}

/// A clock the items of a grid read, as a launcher's previews read the one
/// that plays them.
@MainActor @Observable private final class GridClock {
    var tick = 0
}

/// A grid of a few dozen canvases, each drawn by a renderer that counts its
/// runs: a canvas's renderer runs when it is drawn, never to be measured. Each
/// reads `clock`, so a tick changes every one of them, on screen or not.
private struct CanvasGrid: View {
    let items: Int
    let draws: Builds
    let clock: GridClock

    var body: some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(6)), count: 4), spacing: 0) {
                ForEach(0..<items, id: \.self) { index in
                    let tick = clock.tick
                    Canvas { context, _ in
                        draws.count += 1
                        context.fill(Path(CGRect(x: (index + tick) % 6, y: 0, width: 1, height: 1)), with: .color(.red))
                    }
                    .frame(width: 6, height: 2)
                }
            }
        }
    }
}

@MainActor
@Suite("A short LazyVGrid in scroll content draws only the rows on screen")
struct ShortLazyGridWindowingTests {
    /// 40 canvases in rows of four, two lines each: 20 lines of grid on a
    /// screen of 8.
    private static let items = 40

    private static func app(draws: Builds, clock: GridClock, whole: Bool = false) -> TestApp {
        TestApp(width: 30, height: 8) {
            CanvasGrid(items: Self.items, draws: draws, clock: clock)
                .environment(\.drawsContainerRowsWhole, whole)
        }
    }

    @Test("The first frame draws the rows on screen, not every item")
    func firstFrameDrawsTheRowsOnScreen() {
        let draws = Builds()
        let app = Self.app(draws: draws, clock: GridClock())
        _ = app.screen
        // Four rows of four on screen, five when one is cut; laid out whole,
        // all 40, in each of the walks a first frame takes.
        let whole = Builds()
        _ = Self.app(draws: whole, clock: GridClock(), whole: true).screen
        #expect(whole.count >= Self.items, "the whole grid drew \(whole.count): the twin no longer draws every item")
        #expect(draws.count * 2 <= whole.count, "\(draws.count) canvases drawn, \(whole.count) laid out whole")
    }

    @Test("A change to every item redraws only the ones on screen")
    func aChangeRedrawsOnlyTheRowsOnScreen() {
        let draws = Builds()
        let clock = GridClock()
        let app = Self.app(draws: draws, clock: clock)
        _ = app.screen
        draws.count = 0
        for _ in 0..<5 {
            clock.tick += 1
            _ = app.screen
        }
        #expect(draws.count <= 5 * 5 * 4, "\(draws.count) canvases drawn over 5 changes")
        #expect(draws.count >= 5 * 4, "\(draws.count) canvases drawn over 5 changes: the change drew nothing")
    }

    @Test("Scrolled down, the grid draws the rows it brings on screen and still draws what the whole one does")
    func scrolledDrawsTheRowsOnScreen() {
        let draws = Builds()
        let app = Self.app(draws: draws, clock: GridClock())
        let whole = Self.app(draws: Builds(), clock: GridClock(), whole: true)
        _ = app.screen
        draws.count = 0
        _ = app.press(.pageDown)
        _ = whole.press(.pageDown)
        #expect(draws.count <= 5 * 4, "\(draws.count) canvases drawn by a page down")
        #expect(app.screen.lines == whole.screen.lines, "\(app.screen)\n---\n\(whole.screen)")
    }
}
