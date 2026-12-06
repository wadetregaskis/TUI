//  🖥️ TUI — A Terminal UI framework for Swift
//  RecheckByBuilderTests.swift
//
//  A `ForEach` row kept below a parent's write is a suspect, re-checked when
//  it is looked up: built again from its builder and compared with the row it
//  was drawn from, since the builder may have captured what the parent wrote.
//  A builder that captures nothing cannot have, and builds from the element
//  alone: a row kept under an equal element is served without being built or
//  compared (`PureRowBuilder`, CHAT-SHAPES-2). Unless what such a builder
//  reads is observed shared state, which may be what changed.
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

/// What the pages read: a count, written once a frame.
@Observable
private final class Ticker {
    var tick = 0
}

private struct Entry: Identifiable, Equatable {
    let id: Int
    let text: String
}

/// How many rows the builders built: global, so a builder that counts
/// captures nothing.
@MainActor private var rowsBuilt = 0

@MainActor
private func countedRow(_ entry: Entry) -> Text {
    rowsBuilt += 1
    return Text(verbatim: entry.text)
}

/// A line read from a ticker above a scroll view of rows, as a chat lays out
/// its bubbles: a tick writes the page, so every row is a suspect. Each row's
/// text is `textOf(entry, tick)`, the same every tick unless it says otherwise.
private struct Page: View {
    let ticker: Ticker
    let changing: Int?

    var body: some View {
        let tick = ticker.tick
        let entries = (0..<Self.rows).map { Entry(id: $0, text: $0 == changing ? "row \($0) @\(tick)" : "row \($0)") }
        return VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "tick \(tick)")
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(entries) { entry in countedRow(entry) }
                }
            }
        }
    }

    static let rows = 6
}

/// The same page with a builder that captures the page: its rows are built
/// and compared.
private struct CapturingPage: View {
    let ticker: Ticker

    var body: some View {
        let entries = (0..<Page.rows).map { Entry(id: $0, text: "row \($0)") }
        return VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "tick \(ticker.tick)")
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(entries) { entry in row(entry) }
                }
            }
        }
    }

    private func row(_ entry: Entry) -> Text { countedRow(entry) }
}

/// Which row is marked: shared, observed state no builder captures.
@Observable
private final class Mark {
    var current = 0
}

@MainActor private let sharedMark = Mark()

/// Rows whose builder captures nothing and reads the shared mark.
private struct MarkedRows: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach((0..<4).map { Entry(id: $0, text: "row \($0)") }) { entry in
                Text(verbatim: (sharedMark.current == entry.id ? ">" : "-") + entry.text)
            }
        }
    }
}

@MainActor
@Suite("A row whose builder captures nothing is re-checked by its builder and key")
struct RecheckByBuilderTests {
    /// Draws `frames` frames of `app`, each a tick of `ticker`, and what they
    /// built and re-checked.
    private func ticks(_ app: TestApp, _ ticker: Ticker, from first: Int, count: Int) -> [String] {
        (first..<(first + count)).map { tick in
            let before = (rowsBuilt, app.renderCache.revalidation.counts)
            ticker.tick = tick
            app.frame(atNanos: Int64(tick) * 16_666_667)
            let counts = app.renderCache.revalidation.counts
            return "built \(rowsBuilt - before.0) rechecked \(counts.rechecked - before.1.rechecked) "
                + "by builder \(counts.builtFromKey - before.1.builtFromKey)"
        }
    }

    @Test("Each row is served by its builder and key: none is built again to be compared")
    func servedByBuilderAndKey() {
        let ticker = Ticker()
        let app = TestApp(width: 30, height: 10) { Page(ticker: ticker, changing: nil) }
        _ = ticks(app, ticker, from: 0, count: 2)
        let deltas = ticks(app, ticker, from: 2, count: 3)
        #expect(app.screen.styledLines.map(\.stripped).joined().contains("tick 4"))
        // Each row's measure and its draw, each re-checked: twelve, all by
        // the builder, and nothing built.
        #expect(deltas == Array(repeating: "built 0 rechecked 12 by builder 12", count: 3))
    }

    @Test("A builder that captures the page builds its rows to compare them: the control")
    func capturingBuilderBuilds() {
        let ticker = Ticker()
        let app = TestApp(width: 30, height: 10) { CapturingPage(ticker: ticker) }
        _ = ticks(app, ticker, from: 0, count: 2)
        let deltas = ticks(app, ticker, from: 2, count: 3)
        #expect(deltas == Array(repeating: "built 6 rechecked 12 by builder 0", count: 3))
    }

    @Test("A row whose element changed is drawn anew, and the rest are served by their builder")
    func changedElementIsDrawn() {
        let ticker = Ticker()
        let app = TestApp(width: 30, height: 10) { Page(ticker: ticker, changing: 2) }
        _ = ticks(app, ticker, from: 0, count: 2)
        for tick in 2..<5 {
            let deltas = ticks(app, ticker, from: tick, count: 1)
            let screen = app.screen.styledLines.map(\.stripped)
            #expect(screen.contains { $0.hasPrefix("row 2 @\(tick)") }, "\(screen)")
            // The changed row re-checked by a rebuild, found unequal and drawn
            // (built again for that); the other five by their builder.
            #expect(deltas.count == 1 && deltas[0].hasSuffix(" rechecked 10 by builder 10"), "tick \(tick): \(deltas)")
            #expect(!deltas[0].hasPrefix("built 0 "), "tick \(tick): the changed row was not built")
        }
    }

    /// The builder captures nothing, yet what it builds changes: it reads
    /// observed state held in a global. Its build's scope fires at the row's
    /// parent, and the rows it marks suspect must be built again: served by
    /// their builder and key, the mark would stay where it was drawn.
    @Test("A builder that captures nothing but reads observed shared state is built again when it changes")
    func observedSharedStateIsBuiltAgain() {
        sharedMark.current = 0
        let app = TestApp(width: 20, height: 6) { MarkedRows() }
        app.frame(atNanos: 0)
        #expect(app.screen.contains(">row 0"))
        for (step, mark) in [2, 1, 3].enumerated() {
            sharedMark.current = mark
            #expect(app.takeFrameRequest(), "the write asked for no frame")
            app.frame(atNanos: Int64(step + 1) * 16_666_667)
            #expect(app.screen.contains(">row \(mark)"), "\(app.screen)")
            #expect(app.screen.contains("-row 0") || mark == 0)
        }
        #expect(app.renderCache.revalidation.counts.builtFromKey == 0)
    }
}
