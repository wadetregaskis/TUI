//  🖥️ TUI — A Terminal UI framework for Swift
//  LazyGridTests.swift
//
//  ``LazyVGrid`` / ``LazyHGrid`` — the grids that flow, as opposed to ``Grid``,
//  where the rows are written out by hand.
//
//  Two layers, because they fail differently: the track arithmetic is where
//  every interesting decision is made (how many columns `.adaptive` fits, who
//  gets the remainder), and the rendering is where a correct set of tracks can
//  still be placed wrongly.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing
import TUICore

@testable import TUIFoundation
@testable import TUIGrid
@testable import TUITestSupport

@MainActor
@Suite("Flowing grids")
struct LazyGridTests {

    private func lines(_ view: some View, width: Int = 30, height: Int = 12) -> [String] {
        renderToBuffer(view, context: makeBareRenderContext(width: width, height: height))
            .lines
            .map {
                $0.stripped.replacingOccurrences(
                    of: " +$", with: "", options: .regularExpression)
            }
    }

    /// The rows that actually have something on them.
    private func painted(_ view: some View, width: Int = 30, height: Int = 12) -> [String] {
        lines(view, width: width, height: height).filter { !$0.isEmpty }
    }

    // MARK: - No Tracks

    // Measured in SwiftUI on macOS 15.8.5: `LazyVGrid(columns: [])` and `LazyHGrid(rows: [])` are 0 × 0, and never
    // make their views. A layout that places nothing has its views drawn past it, and a grid is a layout.
    @Test("a grid with no tracks draws none of its views, inside its frame or past it")
    func noTracksDrawsNothing() {
        for grid in [
            AnyView(LazyVGrid(columns: []) { Text("xx") }), AnyView(LazyHGrid(rows: []) { Text("xx") }),
        ] {
            let buffer = renderToBuffer(grid, context: makeBareRenderContext(width: 8, height: 2))
            #expect(buffer.width == 0)
            #expect(!buffer.lines.contains { $0.stripped.contains("x") })
            #expect(buffer.overlays.isEmpty)
        }
    }

    // MARK: - Track Resolution

    nonisolated struct AdaptiveCase: Sendable, CustomTestStringConvertible {
        let minimum: Int
        let available: Int
        let expectedCount: Int
        let fillsAvailable: Bool
        var testDescription: String { "min \(minimum) in \(available)" }
    }

    @Test("flexible tracks split what is left after the gaps, distributing remainders evenly")
    func flexibleTracksSplitAndDistribute() {
        let even = GridItem.resolve(Array(repeating: GridItem(.flexible()), count: 3), available: 32)
        #expect(even.map(\.extent) == [10, 10, 10] as [Int])

        // Verify exact gap+extent conservation and <=1 remainder spread across widths.
        for available in [10, 20, 32, 33, 47] {
            let tracks = GridItem.resolve(Array(repeating: GridItem(.flexible()), count: 3), available: available)
            let total = tracks.map(\.extent).reduce(0, +)
            #expect(total == available - 2, "available \(available): \(tracks.map(\.extent))")
            #expect(tracks.map(\.extent).max()! - tracks.map(\.extent).min()! <= 1)
        }
    }

    @Test("fixed tracks keep their size and flexible tracks stop at their maximum")
    func fixedAndMaximumBounds() {
        let fixed = GridItem.resolve([GridItem(.fixed(4)), GridItem(.fixed(6))], available: 40)
        #expect(fixed.map(\.extent) == [4, 6])

        let capped = GridItem.resolve(
            [GridItem(.flexible(minimum: 2, maximum: 5)), GridItem(.flexible())], available: 40)
        #expect(capped[0].extent == 5, "capped")
        #expect(capped[1].extent == 34, "and the other takes everything else")
    }

    /// Adaptive fits as many tracks as it can (counting gaps only between tracks),
    /// shares leftover space, and falls back to one track when nothing fits.
    @Test(
        "adaptive resolves exact track counts and stays within available width",
        arguments: [
            AdaptiveCase(minimum: 4, available: 23, expectedCount: 4, fillsAvailable: true),
            AdaptiveCase(minimum: 4, available: 24, expectedCount: 5, fillsAvailable: true),
            AdaptiveCase(minimum: 4, available: 28, expectedCount: 5, fillsAvailable: true),
            AdaptiveCase(minimum: 4, available: 29, expectedCount: 6, fillsAvailable: true),
            AdaptiveCase(minimum: 5, available: 12, expectedCount: 2, fillsAvailable: true),
            AdaptiveCase(minimum: 5, available: 24, expectedCount: 4, fillsAvailable: true),
            AdaptiveCase(minimum: 5, available: 60, expectedCount: 10, fillsAvailable: true),
            AdaptiveCase(minimum: 20, available: 4, expectedCount: 1, fillsAvailable: false),
        ])
    func adaptiveResolution(_ testCase: AdaptiveCase) {
        let tracks = GridItem.resolve([GridItem(.adaptive(minimum: testCase.minimum))], available: testCase.available)
        #expect(tracks.count == testCase.expectedCount)
        if testCase.fillsAvailable {
            let used = tracks.reduce(0) { $0 + $1.extent } + (tracks.count - 1)
            #expect(used == testCase.available, "\(tracks.map(\.extent))")
        }
    }

    @Test("adaptive track counts are monotonic with available width")
    func adaptiveMonotonicity() {
        let item = [GridItem(.adaptive(minimum: 4))]
        var previous = 0
        for available in 1...40 {
            let count = GridItem.resolve(item, available: available).count
            #expect(count >= previous, "width \(available) shrank count from \(previous) to \(count)")
            previous = count
        }
    }

    @Test("no width means no tracks, and a track's own spacing overrides the grid's")
    func emptyAndPerTrackSpacing() {
        #expect(GridItem.resolve([GridItem(.flexible())], available: 0).isEmpty)
        #expect(GridItem.resolve([], available: 40).isEmpty)

        let tracks = GridItem.resolve([GridItem(.fixed(3), spacing: 4), GridItem(.fixed(3))], available: 40)
        #expect(tracks[0].spacing == 4)
        #expect(tracks[1].spacing == GridItem.defaultSpacing(wrapping: .vertical))
    }

    // MARK: - LazyVGrid

    @Test("content wraps onto a new row when the columns fill up")
    func verticalWraps() throws {
        let drawn = painted(
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(2)), count: 3), alignment: .leading)
            {
                ForEach(["a", "b", "c", "d", "e"], id: \.self) { Text(verbatim: $0) }
            })
        try #require(drawn.count == 2, "five items over three columns is two rows: \(drawn)")
        #expect(drawn[0].hasPrefix("a  b  c"), "\(drawn)")
        #expect(drawn[1].hasPrefix("d  e"), "the last row is short, not wrapped: \(drawn)")
    }

    @Test("row spacing leaves blank rows between the rows")
    func verticalSpacing() {
        let drawn = lines(
            LazyVGrid(
                columns: Array(repeating: GridItem(.fixed(2)), count: 2),
                alignment: .leading, spacing: 1
            ) {
                ForEach(["a", "b", "c", "d"], id: \.self) { Text(verbatim: $0) }
            })
        #expect(drawn[0].hasPrefix("a  b"), "\(drawn)")
        #expect(drawn[1].isEmpty, "one blank row between: \(drawn)")
        #expect(drawn[2].hasPrefix("c  d"), "\(drawn)")
    }

    /// The default, and the reason a cell is a region rather than a position.
    @Test("cells centre their content by default")
    func verticalCentres() {
        let drawn = painted(
            LazyVGrid(columns: [GridItem(.fixed(5)), GridItem(.fixed(5))]) {
                Text(verbatim: "x")
                Text(verbatim: "y")
            })
        // Five cells wide, one-cell content: two spaces of lead in each.
        #expect(drawn[0].hasPrefix("  x"), "\(drawn)")
    }

    @Test("a column's own alignment beats the grid's")
    func perTrackAlignment() {
        let drawn = painted(
            LazyVGrid(
                columns: [GridItem(.fixed(5), alignment: .leading), GridItem(.fixed(5))],
                alignment: .center
            ) {
                Text(verbatim: "x")
                Text(verbatim: "y")
            })
        #expect(drawn[0].hasPrefix("x"), "the first column overrode centring: \(drawn)")
    }

    /// The whole reason to prefer `.adaptive` in a terminal.
    @Test("the same grid reflows when the terminal is narrower")
    func reflowsWithWidth() {
        let grid = LazyVGrid(columns: [GridItem(.adaptive(minimum: 3))], alignment: .leading) {
            ForEach(["a", "b", "c", "d", "e", "f"], id: \.self) { Text(verbatim: $0) }
        }
        let wide = painted(grid, width: 30)
        let narrow = painted(grid, width: 8)
        #expect(wide.count < narrow.count, "wide: \(wide) narrow: \(narrow)")
        #expect(narrow.allSatisfy { !$0.isEmpty })
    }

    // MARK: - LazyHGrid

    @Test("A LazyHGrid leaves a blank column between its columns and no blank row between its rows")
    func horizontalGaps() {
        // The deviations sweep's likely bug 18 (semantic audit 51): the gaps
        // were the other way round — columns run together ("onethree") and a
        // blank row between the rows. SwiftUI separates the columns, and a
        // terminal's rows need no blank line, as a VStack's do not.
        let drawn = lines(
            LazyHGrid(rows: [GridItem(.fixed(1)), GridItem(.fixed(1))], alignment: .top) {
                Text(verbatim: "one")
                Text(verbatim: "two")
                Text(verbatim: "three")
                Text(verbatim: "four")
            }, width: 30, height: 4)
        #expect(Array(drawn.prefix(2)) == ["one three", "two four"] as [String], "\(drawn)")
        // A stated spacing still wins on either axis.
        let spaced = lines(
            LazyHGrid(rows: [GridItem(.fixed(1), spacing: 1), GridItem(.fixed(1))], alignment: .top, spacing: 3) {
                Text(verbatim: "one")
                Text(verbatim: "two")
                Text(verbatim: "three")
            }, width: 30, height: 4)
        #expect(Array(spaced.prefix(3)) == ["one   three", "", "two"] as [String], "\(spaced)")
    }

    @Test("content wraps into a new column when the rows fill up")
    func horizontalWraps() throws {
        let drawn = painted(
            LazyHGrid(rows: Array(repeating: GridItem(.fixed(1)), count: 2), alignment: .top) {
                ForEach(["a", "b", "c", "d", "e"], id: \.self) { Text(verbatim: $0) }
            })
        try #require(drawn.count == 2, "two rows of tracks: \(drawn)")
        // a c e down the first row of the grid, b d down the second.
        #expect(drawn[0].replacingOccurrences(of: " ", with: "") == "ace", "\(drawn)")
        #expect(drawn[1].replacingOccurrences(of: " ", with: "") == "bd", "\(drawn)")
    }

    // MARK: - Measure/render parity

    /// The bug that shipped: a stack probes a child with an UNCONSTRAINED
    /// proposal, and a reflowing grid has no honest answer to "how tall are you
    /// at no particular width". It used to answer with its single-column
    /// minimum — twelve items became twelve ROWS — and the stack budgeted for
    /// that and pushed every later sibling off the screen.
    ///
    /// Live-only until the fix: a bare render context always proposes a width,
    /// so none of the tests above could reach it. `_LayoutCore` now grounds an
    /// unconstrained proposal in the context, so the measure answers the same
    /// question the render does.
    @Test("an unconstrained measure matches the height actually rendered")
    func unconstrainedMeasureMatchesRender() {
        let grid = LazyVGrid(columns: [GridItem(.adaptive(minimum: 6))], alignment: .leading) {
            ForEach(1...12, id: \.self) { n in Text(verbatim: "c\(n)") }
        }
        let context = makeBareRenderContext(width: 60, height: 20)
        let unconstrained = measureChild(
            grid, proposal: ProposedViewSize(width: nil, height: nil), context: context)
        let drawn = renderToBuffer(grid, context: context)

        #expect(
            unconstrained.height == drawn.height,
            "measured \(unconstrained.height) rows, drew \(drawn.height)")
        #expect(drawn.height == 2, "twelve 6-cell items over 60 cells is two rows")
    }

    /// A grid whose tracks reflow FILLS the extent it is offered; only an
    /// all-`.fixed` grid is rigid. A stack reads this to decide whether to
    /// offer the full width or size the grid to its own report.
    @Test("reflowing tracks report themselves as flexible")
    func flexibilityIsDeclared() {
        let context = makeBareRenderContext(width: 40, height: 10)
        func measure(_ view: some View) -> ViewSize {
            measureChild(view, proposal: ProposedViewSize(width: 40, height: 10), context: context)
        }
        let adaptive = measure(
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 4))]) { Text(verbatim: "a") })
        let flexible = measure(
            LazyVGrid(columns: [GridItem(.flexible())]) { Text(verbatim: "a") })
        let fixed = measure(
            LazyVGrid(columns: [GridItem(.fixed(4))]) { Text(verbatim: "a") })
        #expect(adaptive.isWidthFlexible, "adaptive fills the width")
        #expect(flexible.isWidthFlexible, "so does flexible")
        #expect(!fixed.isWidthFlexible, "fixed does not")

        // The horizontal grid's fill axis is the other one.
        let hgrid = measure(
            LazyHGrid(rows: [GridItem(.flexible())]) { Text(verbatim: "a") })
        #expect(hgrid.isHeightFlexible, "a row track fills the height")
        #expect(!hgrid.isWidthFlexible, "it grows along its width by content")
    }

    @Test("an empty grid renders nothing rather than crashing")
    func empty() {
        let drawn = painted(
            LazyVGrid(columns: [GridItem(.flexible())]) {
                EmptyView()
            })
        #expect(drawn.isEmpty)
    }

    /// A grid is a container like any other: what wraps it still reaches
    /// inside. The architecture rule every public control is held to.
    @Test("modifiers reach the content inside a grid")
    func modifiersPropagate() {
        func render(_ view: some View) -> String {
            renderToBuffer(view, context: makeBareRenderContext(width: 20, height: 4))
                .lines.joined()
        }
        let plain = render(LazyVGrid(columns: [GridItem(.fixed(3))]) { Text(verbatim: "x") })
        let styled = render(
            LazyVGrid(columns: [GridItem(.fixed(3))]) { Text(verbatim: "x") }
                .foregroundStyle(.red))
        #expect(styled != plain, "the colour reached the cell")
        #expect(styled.contains("\u{1B}["), "…as an SGR run: \(styled.debugDescription)")
    }

    // MARK: - Measured and placed alike

    /// The placement shared the measure's reported width out again: 43 cells
    /// gave the first track 21 where the measure, at 60, gave it 30, so a
    /// summary of 22 to 30 cells wrapped and the last rows fell off.
    @Test("A capped flexible track after an uncapped one is placed at the widths it was measured at")
    func cappedTrackPlacedAsMeasured() {
        let columns = [
            GridItem(.flexible(), alignment: .leading), GridItem(.flexible(maximum: 12), alignment: .leading),
        ]
        #expect(GridItem.resolve(columns, available: 60).map(\.extent) == [30, 12])
        let summary = String(repeating: "s", count: 28)
        let grid = LazyVGrid(columns: columns) {
            ForEach(0..<3, id: \.self) { row in
                Text(summary)
                Text("time\(row)")
            }
        }
        let context = makeBareRenderContext(width: 60, height: 12)
        let measured = measureChild(grid, proposal: ProposedViewSize(width: 60, height: nil), context: context)
        let drawn = painted(grid, width: 60)
        #expect(drawn == (0..<3).map { summary + "   time\($0)" }, "\(drawn)")
        #expect(measured.height == drawn.count)
    }
}
