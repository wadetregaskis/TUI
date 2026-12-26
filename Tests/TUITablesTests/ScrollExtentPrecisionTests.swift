//  🖥️ TUI — A Terminal UI framework for Swift
//  ScrollExtentPrecisionTests.swift
//
//  A List/Table whose rows span multiple lines meters its scrollbar in LINES,
//  which historically meant measuring every row — wrapping thousands of
//  off-screen cells per frame to place one thumb. `ScrollExtentPrecision`
//  makes that sampled by default, so these tests pin the two things an
//  estimate must not break: the ends of the travel (thumb flush at top and
//  bottom), and the cost (O(1) in the row count, not O(rows)).
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUILists
import TUITables
@testable import TUITestSupport
@testable import TUIView

private struct ExtentRow: Identifiable {
    let id: Int
    let name: String
    let detail: String
}

private struct TallRow: Identifiable, Equatable {
    let id: Int
    let name: String
    var detail = "detail"
}

@MainActor
@Suite("Scroll extent precision")
struct ScrollExtentPrecisionTests {

    /// A height oracle that records how many rows were actually asked about.
    private final class Heights {
        let values: [Int]
        private(set) var asked: Set<Int> = []
        init(_ values: [Int]) { self.values = values }
        func height(_ index: Int) -> Int {
            asked.insert(index)
            return values[index]
        }
        var total: Int { values.reduce(0, +) }
    }

    /// Row heights that repeat 1,2,3,4 — enough variety that a wrong estimate
    /// shows, without the mean being an integer coincidence.
    private func varyingHeights(_ count: Int) -> [Int] {
        (0..<count).map { $0 % 4 + 1 }
    }

    // MARK: - Exactness

    @Test("Exact precision sums every row, on screen or not")
    func exactSumsEverything() {
        let heights = Heights(varyingHeights(1000))
        let metrics = ScrollExtentEstimator.lineMetrics(
            visible: 400..<410, count: 1000, topClip: 0, precision: .exact,
            height: heights.height)

        #expect(metrics.extent == heights.total)
        let first400: Int = heights.values[0..<400].reduce(0, +)
        #expect(metrics.offset == first400)
        #expect(heights.asked.count == 1000, "exact must measure every row")
    }

    @Test("Small collections are measured exactly whatever the precision")
    func smallCollectionsAreAlwaysExact() {
        let count = ScrollExtentPrecision.exactRowLimit
        let heights = Heights(varyingHeights(count))
        let approximate = ScrollExtentEstimator.lineMetrics(
            visible: 10..<20, count: count, topClip: 0, precision: .approximate,
            height: heights.height)
        let exact = ScrollExtentEstimator.lineMetrics(
            visible: 10..<20, count: count, topClip: 0, precision: .exact,
            height: heights.height)

        // The ANSWER, not the whole tuple: the two modes agree on the extent and
        // the offset, which is what "identical below the limit" has always
        // meant, and differ in what they hand back to be KEPT. Below the limit
        // the approximate mode measures every row and stashes the prefix sums so
        // the next frame need not; `.exact` re-measures every frame by
        // definition and stashes nothing.
        #expect(approximate.extent == exact.extent)
        #expect(approximate.offset == exact.offset)
        #expect(approximate.extent == heights.total)
        if case .prefixSums(let sums) = approximate.profile {
            #expect(sums.count == count + 1)
            #expect(sums.last == heights.total)
        } else {
            Issue.record("the cheap-exact path did not hand back sums to keep")
        }
        #expect(exact.profile == nil, "`.exact` must not be cached")
    }

    @Test("Uniform rows estimate exactly — the sample cannot be wrong")
    func uniformRowsAreExactEitherWay() {
        let count = 5000
        let heights = Heights(Array(repeating: 3, count: count))
        let metrics = ScrollExtentEstimator.lineMetrics(
            visible: 100..<110, count: count, topClip: 0, precision: .approximate,
            height: heights.height)

        #expect(metrics.extent == count * 3)
        #expect(metrics.offset == 100 * 3)
    }

    // MARK: - Cost

    @Test("Approximate is O(1) in the row count")
    func approximateDoesNotWalkEveryRow() {
        let count = 20_000
        let heights = Heights(varyingHeights(count))
        _ = ScrollExtentEstimator.lineMetrics(
            visible: 9000..<9010, count: count, topClip: 0, precision: .approximate,
            height: heights.height)

        // The ten visible rows, plus the fixed sample. Nothing that grows with
        // `count` — this is the whole point of the change, and the assertion
        // that fails if someone reinstates a full walk.
        #expect(heights.asked.count <= 10 + ScrollExtentPrecision.sampleCount)
        #expect(heights.asked.count < count / 100)
    }

    @Test("A cached mean spares the sample: only visible rows are asked")
    func cachedMeanSkipsSampling() {
        let heights = Heights(varyingHeights(10_000))
        let first = ScrollExtentEstimator.lineMetrics(
            visible: 100..<110, count: 10_000, topClip: 0,
            precision: .approximate, height: heights.height)
        #expect(first.profile != nil, "the estimate path must hand its profile back")
        let askedAfterFirst = heights.asked.count

        // A different window, same collection: with the mean handed back, the
        // second frame may ask about its VISIBLE rows and nothing else.
        let second = ScrollExtentEstimator.lineMetrics(
            visible: 200..<210, count: 10_000, topClip: 0,
            precision: .approximate, cached: first.profile, height: heights.height)
        #expect(heights.asked.count == askedAfterFirst + 10,
            "off-screen rows were sampled despite the cached mean")
        #expect(second.profile == first.profile, "the mean is carried, not re-derived")

        // And it must not have bent the answer: a fresh estimate from the same
        // sample-stable collection reads the same extent.
        let fresh = ScrollExtentEstimator.lineMetrics(
            visible: 200..<210, count: 10_000, topClip: 0,
            precision: .approximate, height: heights.height)
        #expect(second.extent == fresh.extent && second.offset == fresh.offset)
    }

    @Test("The sample does not shift as the view scrolls")
    func estimateIsStableAcrossScrollPositions() {
        let count = 4000
        let values = varyingHeights(count)
        // A window of constant total height, slid along, must report a
        // constant extent: a thumb that resized mid-drag would be a defect.
        let extents = stride(from: 0, to: 3900, by: 100).map { start in
            ScrollExtentEstimator.lineMetrics(
                visible: start..<(start + 8), count: count, topClip: 0,
                precision: .approximate, height: { values[$0] }
            ).extent
        }
        let spread = (extents.max() ?? 0) - (extents.min() ?? 0)
        #expect(
            spread <= 4,
            "extent wandered by \(spread) lines as the window slid: \(extents)")
    }

    // MARK: - The ends of the travel

    @Test("Scrolled to the top the offset is zero", arguments: [ScrollExtentPrecision.approximate, .exact])
    func topOfTravelIsPinned(precision: ScrollExtentPrecision) {
        let values = varyingHeights(3000)
        let metrics = ScrollExtentEstimator.lineMetrics(
            visible: 0..<9, count: values.count, topClip: 0, precision: precision,
            height: { values[$0] })
        #expect(metrics.offset == 0)
    }

    @Test(
        "At the furthest scroll the thumb reaches the bottom",
        arguments: [ScrollExtentPrecision.approximate, .exact])
    func bottomOfTravelIsPinned(precision: ScrollExtentPrecision) {
        let values = varyingHeights(3000)
        let viewport = 20

        // Walk back from the last row until the window fills the viewport —
        // the furthest a scrollable can go.
        var start = values.count
        var used = 0
        while start > 0, used + values[start - 1] <= viewport {
            used += values[start - 1]
            start -= 1
        }
        let metrics = ScrollExtentEstimator.lineMetrics(
            visible: start..<values.count, count: values.count, topClip: 0,
            precision: precision, height: { values[$0] })

        #expect(
            metrics.offset + used == metrics.extent,
            """
            thumb short of the bottom: offset \(metrics.offset) + visible \(used) \
            != extent \(metrics.extent)
            """)
    }

    @Test("A line-granularity top clip counts toward the offset, not the extent")
    func topClipMovesTheThumbWithoutResizingIt() {
        let values = varyingHeights(3000)
        let unclipped = ScrollExtentEstimator.lineMetrics(
            visible: 500..<510, count: values.count, topClip: 0, precision: .approximate,
            height: { values[$0] })
        let clipped = ScrollExtentEstimator.lineMetrics(
            visible: 500..<510, count: values.count, topClip: 2, precision: .approximate,
            height: { values[$0] })

        #expect(clipped.offset == unclipped.offset + 2)
        #expect(clipped.extent == unclipped.extent, "clipped lines are hidden, not absent")
    }

    // MARK: - Through a real Table

    /// Rows whose `name` wraps to the SAME number of lines in the fixed column
    /// below — so the sampled mean is the true mean and the two precisions must
    /// agree cell for cell. Any drift in the estimator's arithmetic (a topClip
    /// counted twice, an off-by-one on the window bounds) shows up as a
    /// different bar even though the estimate itself is perfect.
    private func uniformRows(_ count: Int) -> [ExtentRow] {
        (0..<count).map { index in
            ExtentRow(id: index, name: "alpha beta gamma", detail: "detail \(index)")
        }
    }

    private func render(_ data: [ExtentRow], precision: ScrollExtentPrecision) -> FrameBuffer {
        let table = Table(data, selection: .constant(Int?.none)) {
            TableColumn("Name", value: \ExtentRow.name).lineLimit(4).width(7)
            TableColumn("Detail", value: \ExtentRow.detail)
        }
        .scrollIndicators(.visible)
        return renderToBuffer(
            table,
            context: makeRenderContext(width: 44, height: 18) { env, _ in
                env.scrollExtentPrecision = precision
            })
    }

    @Test("A multi-line Table draws the same bar under either precision")
    func tableBarMatchesWhenTheEstimateIsPerfect() {
        let data = uniformRows(600)
        #expect(render(data, precision: .approximate).lines == render(data, precision: .exact).lines)
    }

    /// Rows that can be compared, so the kept heights can be checked against them:
    /// row 0 and the rows from `tallFrom` wrap to four lines in a seven-wide column,
    /// the rest are one.
    private func comparableRows(_ count: Int, tallFrom: Int) -> [TallRow] {
        (0..<count).map { index in
            TallRow(id: index, name: index == 0 || index >= tallFrom ? "alpha beta gamma delta" : "a")
        }
    }

    /// Below the row limit every row's height is measured once and kept as prefix
    /// sums, under a signature of the count, the widths and the precision. Rows off
    /// screen that grow while the count stays put change none of those, so the kept
    /// sums placed the thumb for the rows as they were.
    @Test("A table's kept row heights follow off-screen rows that grew")
    func tableExtentFollowsOffScreenRows() {
        func table(_ rows: [TallRow]) -> some View {
            Table(rows, selection: .constant(Int?.none)) {
                TableColumn("Name", value: \TallRow.name).lineLimit(4).width(7)
                TableColumn("Detail", value: \TallRow.detail)
            }
            .scrollIndicators(.visible)
            // Beside the content: this reads the bar drawn at rest, which the default
            // (.overContent) draws only for the pointer or the focus.
            .scrollIndicatorPlacement(.besideContent)
        }
        let short = comparableRows(60, tallFrom: 60)
        let grown = comparableRows(60, tallFrom: 20)
        let warm = makeRenderContext(width: 44, height: 18)
        for _ in 0..<2 {
            warm.renderCache?.beginRenderPass()
            _ = renderToBuffer(table(short), context: warm)
        }
        warm.renderCache?.beginRenderPass()
        let served = renderToBuffer(table(grown), context: warm).lines
        let fresh = renderToBuffer(table(grown), context: makeRenderContext(width: 44, height: 18)).lines
        let before = renderToBuffer(table(short), context: makeRenderContext(width: 44, height: 18)).lines
        #expect(fresh != before, "the rows' growth must move the bar, or this proves nothing")
        #expect(served == fresh, "the bar was placed by the heights the rows had before they grew")
    }

    /// The `List` twin: its rows are materialised to be measured, and kept the same way.
    @Test("A list's kept row heights follow off-screen rows that grew")
    func listExtentFollowsOffScreenRows() {
        func list(_ rows: [TallRow]) -> some View {
            List {
                ForEach(rows) { Text(verbatim: $0.name) }
            }
            .scrollIndicators(.visible)
            // Beside the content: this reads the bar drawn at rest, which the default
            // (.overContent) draws only for the pointer or the focus.
            .scrollIndicatorPlacement(.besideContent)
        }
        let short = comparableRows(60, tallFrom: 60)
        let grown = comparableRows(60, tallFrom: 20)
        let warm = makeRenderContext(width: 12, height: 12)
        for _ in 0..<2 {
            warm.renderCache?.beginRenderPass()
            _ = renderToBuffer(list(short), context: warm)
        }
        warm.renderCache?.beginRenderPass()
        let served = renderToBuffer(list(grown), context: warm).lines
        let fresh = renderToBuffer(list(grown), context: makeRenderContext(width: 12, height: 12)).lines
        let before = renderToBuffer(list(short), context: makeRenderContext(width: 12, height: 12)).lines
        #expect(fresh != before, "the rows' growth must move the bar, or this proves nothing")
        #expect(served == fresh, "the bar was placed by the heights the rows had before they grew")
    }

    @Test("Precision changes nothing when every row is one line")
    func singleLineRowsAreUnaffected() {
        let data = uniformRows(600)
        let table = Table(data, selection: .constant(Int?.none)) {
            TableColumn("Detail", value: \ExtentRow.detail)
        }
        .scrollIndicators(.visible)

        let approximate = renderToBuffer(
            table,
            context: makeRenderContext(width: 44, height: 18) { env, _ in
                env.scrollExtentPrecision = .approximate
            })
        let exact = renderToBuffer(
            table,
            context: makeRenderContext(width: 44, height: 18) { env, _ in
                env.scrollExtentPrecision = .exact
            })
        #expect(approximate.lines == exact.lines)
    }

    @Test("Incremental prefix-sum update re-measures only visible rows (once each) and changed off-screen rows")
    func incrementalPrefixSumsMeasureOnlyChangedAndVisibleRows() {
        let count = 60
        let initialValues = varyingHeights(count)
        let firstOracle = Heights(initialValues)
        let first = ScrollExtentEstimator.lineMetrics(
            visible: 10..<15, count: count, topClip: 0, precision: .approximate,
            height: firstOracle.height)
        #expect(first.extent == firstOracle.total)
        #expect(firstOracle.asked.count == count)

        var updatedValues = initialValues
        updatedValues[3] = 9
        updatedValues[42] = 7
        var callCounts: [Int: Int] = [:]
        let oldBox = AnyEquatableBox(initialValues)
        let newBox = AnyEquatableBox(updatedValues)
        let eq = oldBox.elementEquality(with: newBox, count: count)
        #expect(eq != nil)

        let second = ScrollExtentEstimator.lineMetrics(
            visible: 10..<15, count: count, topClip: 0, precision: .approximate,
            cached: first.profile, unchangedRow: eq
        ) { index in
            callCounts[index, default: 0] += 1
            return updatedValues[index]
        }

        let expectedTotal = updatedValues.reduce(0, +)
        let expectedOffset = updatedValues[0..<10].reduce(0, +)
        #expect(second.extent == expectedTotal)
        #expect(second.offset == expectedOffset)
        #expect(Set(callCounts.keys) == Set([3, 10, 11, 12, 13, 14, 42]))
        #expect(callCounts.values.allSatisfy { $0 == 1 }, "visible rows must not be measured twice: \(callCounts)")

        // Mismatched element types or counts decline safely.
        #expect(AnyEquatableBox([1, 2, 3]).elementEquality(with: AnyEquatableBox(["1", "2", "3"]), count: 3) == nil)
        #expect(AnyEquatableBox([1, 2, 3]).elementEquality(with: AnyEquatableBox([1, 2]), count: 3) == nil)
    }
}
