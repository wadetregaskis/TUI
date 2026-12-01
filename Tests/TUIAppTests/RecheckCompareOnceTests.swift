//  🖥️ TUI — A Terminal UI framework for Swift
//  RecheckCompareOnceTests.swift
//
//  A row kept below a parent's write is re-checked by its measure and by its
//  draw, each comparing the rebuilt row with the value its own entry was
//  drawn from. The draw takes the row the measure built (REBUILD-ONCE), and
//  where the two entries were last given one row too, the two comparisons
//  have the same inputs: the draw takes the measure's verdict (COMPARE-ONCE).
//  An entry holding another value compares for itself.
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

/// What the page reads: a count, written once a frame.
@Observable
private final class Ticker {
    var tick = 0
}

/// How many times rows were compared.
private final class Comparisons {
    var count = 0
}

/// A row whose `==` counts itself.
private struct CountedRow: View {
    let text: String
    let comparisons: Comparisons

    var body: some View { Text(verbatim: text) }
}

extension CountedRow: @MainActor Equatable {
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.comparisons.count += 1
        return lhs.text == rhs.text
    }
}

/// A line read from a ticker above a scroll view of rows: a tick writes the
/// page, so every row is a suspect, re-checked by its measure and by its draw.
private struct Page: View {
    let ticker: Ticker
    let comparisons: Comparisons

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "tick \(ticker.tick)")
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(0..<Self.rows, id: \.self) { index in
                        CountedRow(text: "row \(index)", comparisons: comparisons)
                    }
                }
            }
        }
    }

    static let rows = 6
}

/// What builds `CountedRow`s for the unit test: any two build the same row.
private struct SameBuilder: _RebuildsRowsOnce {
    func buildsSameRow(as kept: Self) -> Bool { true }
}

@MainActor
@Suite("A row re-checked by its measure and its draw is compared once a walk")
struct RecheckCompareOnceTests {
    @Test("Each row is compared once a frame, not once for its measure and again for its draw")
    func comparedOncePerWalk() {
        let ticker = Ticker()
        let comparisons = Comparisons()
        let app = TestApp(width: 30, height: 12) { Page(ticker: ticker, comparisons: comparisons) }
        var now: Int64 = 0
        let frame = {
            now += 16_666_667
            app.frame(atNanos: now)
        }
        frame()
        frame()
        // The first re-check after a store compares for each entry: each holds
        // the row it built itself. From then on both hold the row last rebuilt.
        ticker.tick = 1
        frame()
        var deltas: [String] = []
        for tick in 2...4 {
            let before = (comparisons.count, app.renderCache.revalidation.counts.rechecked)
            ticker.tick = tick
            frame()
            deltas.append(
                "compared \(comparisons.count - before.0) "
                    + "rechecked \(app.renderCache.revalidation.counts.rechecked - before.1)")
        }
        #expect(app.screen.styledLines.map(\.stripped).joined().contains("tick 4"))
        #expect(deltas == Array(repeating: "compared \(Page.rows) rechecked \(2 * Page.rows)", count: 3))
    }

    /// Two entries of one row holding different values, re-checked in one walk
    /// against the one rebuilt row: the second may not take the first's
    /// verdict. Taken by the rebuilt row alone, an entry drawn from a value
    /// the row no longer has would be served.
    @Test("An entry drawn from another value compares for itself")
    func anotherSnapshotComparesAgain() throws {
        let cache = RenderCache()
        let revalidation = cache.revalidation
        revalidation.beginPass()
        let comparisons = Comparisons()
        let environment = EnvironmentValues()
        let stamp = try #require(revalidation.stamps.stamp(of: environment))
        let equal = try #require(revalidation.equality(ofRowsOf: CountedRow.self))
        let identity = ViewIdentity(rootType: Int.self).child(type: CountedRow.self, index: 0)
        let built = { CountedRow(text: "now", comparisons: comparisons) }
        let rebuild = { revalidation.rowBuiltOncePerWalk(by: SameBuilder(), at: identity, build: built) }
        func verdict(of record: RenderCache.Revalidation) -> RecheckVerdict {
            cache.recheckRow(
                record, rebuild: rebuild, of: Int.self, at: identity, environment: environment, depth: 0)
        }
        func record(_ text: String) -> RenderCache.Revalidation {
            RenderCache.Revalidation(
                snapshot: CountedRow(text: text, comparisons: comparisons), equal: equal, environment: stamp,
                depth: 0, snapshotID: revalidation.newSnapshotID())
        }
        // A walk gives both entries the row it rebuilt, so the next walk's
        // second re-check takes the first's verdict.
        let measured = record("now")
        let drawn = record("now")
        #expect(verdict(of: measured) == .unchanged)
        #expect(verdict(of: drawn) == .unchanged)
        revalidation.beginWalk()
        let before = comparisons.count
        #expect(verdict(of: measured) == .unchanged)
        #expect(verdict(of: drawn) == .unchanged)
        #expect(comparisons.count - before == 1)
        // An entry still holding what it was drawn from before the row changed.
        revalidation.beginWalk()
        let stale = record("before")
        #expect(verdict(of: measured) == .unchanged)
        #expect(verdict(of: stale) == .valueChanged)
        revalidation.endPass()
    }
}
