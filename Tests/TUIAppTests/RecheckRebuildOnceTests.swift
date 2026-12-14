//  🖥️ TUI — A Terminal UI framework for Swift
//  RecheckRebuildOnceTests.swift
//
//  A row kept below a parent's write is re-checked by its measure and by its
//  draw, each a lookup of its own, and each rebuilt the row from its builder
//  to compare it: the same builder, from the same source, twice a walk. On
//  `app-shapes/mail-client` the reading pane's paragraphs, each a sentence
//  synthesised by the row's builder, were built twice a frame for that. A
//  later re-check in the walk now takes the row an earlier one built, where
//  the same builder would build it from an equal source (REBUILD-ONCE).
//
//  Not where the environments match: a measure's and a draw's never do on
//  that page (a scroll view hands its content its window only to draw it).
//  A builder reads no environment but what its closure captured, so the
//  guard is the closure: a body run again under another environment makes
//  another, which builds the row again.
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

/// How many times the paragraphs' builder ran.
private final class Builds {
    var count = 0
}

/// A line read from a ticker above a scroll view of paragraphs, as the mail
/// client's reading pane is laid out: the column measures the scroll view,
/// which measures its paragraphs, and then draws them. A tick writes the
/// page, so every paragraph is a suspect, re-checked by its measure and by
/// its draw.
private struct Page: View {
    let ticker: Ticker
    let builds: Builds

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "tick \(ticker.tick)")
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(0..<Self.paragraphs, id: \.self) { index in paragraph(index) }
                }
            }
        }
    }

    static let paragraphs = 6

    private func paragraph(_ index: Int) -> Text {
        builds.count += 1
        return Text(verbatim: "paragraph \(index)")
    }
}

/// The page with `rows` paragraphs, whose builder captures the count, so
/// each is built again to be re-checked (``PureRowBuilder`` would serve it
/// unbuilt), and reads no observed state.
private struct SizedPage: View {
    let ticker: Ticker
    let rows: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "tick \(ticker.tick)")
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(0..<rows, id: \.self) { index in Text(verbatim: "paragraph \(index) of \(rows)") }
                }
            }
        }
    }
}

// MARK: - A builder whose captures differ between the measure and the draw

private struct ProbeKey: EnvironmentKey {
    static let defaultValue = 0
}

extension EnvironmentValues {
    fileprivate var rebuildProbe: Int {
        get { self[ProbeKey.self] }
        set { self[ProbeKey.self] = newValue }
    }
}

/// Measures its content under one value of the probe and draws it under
/// another, as the framework's containers hand a measure and a draw keys of
/// their own (a scroll view's window, a split view's column scopes).
/// `Renderable`, so its content is at its own identity in both.
private struct SplitProbe<Content: View>: View, Renderable, Layoutable {
    let measured: Int
    let drawn: Int
    let content: Content

    var body: Never { fatalError("SplitProbe renders via Renderable") }

    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: probing(measured, context))
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        TUIView.renderToBuffer(content, context: probing(drawn, context))
    }

    private func probing(_ value: Int, _ context: RenderContext) -> RenderContext {
        context.withEnvironment(context.environment.setting(\.rebuildProbe, to: value))
    }
}

/// Rows whose builder captures the probe its body read, under an environment
/// that sets the probe back, so the rows' own environments are one: only the
/// row's value can tell its measure's from its draw's.
private struct ProbeRows: View {
    @Environment(\.rebuildProbe) private var probe

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<3, id: \.self) { index in Text(verbatim: "v\(probe) row \(index)") }
        }
        .environment(\.rebuildProbe, -1)
    }
}

/// The probe measured at last frame's tick and drawn at this one's: the rows
/// a measure builds are the rows the last draw drew.
private struct LaggingPage: View {
    let ticker: Ticker

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "tick \(ticker.tick)")
            SplitProbe(measured: ticker.tick - 1, drawn: ticker.tick, content: ProbeRows())
        }
    }
}

@MainActor
@Suite("A row re-checked by its measure and its draw is rebuilt once a walk")
struct RecheckRebuildOnceTests {
    @Test("Each paragraph is rebuilt once a frame, not once for its measure and again for its draw")
    func rebuiltOncePerWalk() {
        let ticker = Ticker()
        let builds = Builds()
        let app = TestApp(width: 30, height: 12) { Page(ticker: ticker, builds: builds) }
        var now: Int64 = 0
        let frame = {
            now += 16_666_667
            app.frame(atNanos: now)
        }
        frame()
        frame()
        var deltas: [String] = []
        for tick in 1...3 {
            let before = (builds.count, app.renderCache.revalidation.counts.rechecked)
            ticker.tick = tick
            frame()
            deltas.append(
                "builds \(builds.count - before.0) rechecked \(app.renderCache.revalidation.counts.rechecked - before.1)")
        }
        #expect(app.screen.styledLines.map(\.stripped).joined().contains("tick 3"))
        #expect(deltas == Array(repeating: "builds 6 rechecked 12", count: 3))
    }

    /// A row whose type has never read observed state is rebuilt under a
    /// scope that reads no lease's sentinel, so a lease would guard nothing:
    /// none is opened for it, or held by what draws it. Held, every row's
    /// measure made a lease of its own, 10,000 a frame on `flow-10k`.
    @Test("A row whose type reads no observed state is rebuilt under no lease")
    func rebuiltUnderNoLease() {
        func bookkeeping(rows: Int) -> [String] {
            let ticker = Ticker()
            let app = TestApp(width: 30, height: 30) { SizedPage(ticker: ticker, rows: rows) }
            var now: Int64 = 0
            let frame = {
                now += 16_666_667
                app.frame(atNanos: now)
            }
            frame()
            frame()
            return (1...3).map { (tick: Int) -> String in
                let before = (app.renderCache.leases.counts, app.renderCache.revalidation.counts.rechecked)
                ticker.tick = tick
                frame()
                let after = app.renderCache.leases.counts
                #expect(app.renderCache.revalidation.counts.rechecked - before.1 == 2 * rows)
                return "leases \(after.leasesMade - before.0.leasesMade) uses \(after.uses - before.0.uses)"
            }
        }
        // As many leases as three rows' re-checks make, nine make: none a row.
        // (Not computations: each row still opens one elsewhere in the frame,
        // apart from its re-check, which opened another and opens none now.)
        #expect(bookkeeping(rows: 3) == bookkeeping(rows: 9))
    }

    /// A body above the rows that reads what differs between the measure and
    /// the draw runs for each, and makes a builder for each: the draw's row is
    /// built by the draw's builder. Taken from the measure's, it would compare
    /// equal to the row last drawn — the measure lags the draw by a tick — and
    /// the row would be served showing last frame's value.
    @Test("A row whose builder captured what the draw's environment differs in is built again for the draw")
    func differentBuilderBuildsAgain() {
        let ticker = Ticker()
        let app = TestApp(width: 30, height: 8) { LaggingPage(ticker: ticker) }
        var now: Int64 = 0
        let frame = {
            now += 16_666_667
            app.frame(atNanos: now)
        }
        frame()
        frame()
        for tick in 1...3 {
            ticker.tick = tick
            frame()
            let screen = app.screen.styledLines.map(\.stripped)
            #expect(screen.contains { $0.hasPrefix("v\(tick) row 0") }, "\(screen)")
        }
    }
}
