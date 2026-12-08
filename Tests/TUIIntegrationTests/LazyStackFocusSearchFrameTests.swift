//  🖥️ TUI — A Terminal UI framework for Swift
//  LazyStackFocusSearchFrameTests.swift
//
//  What a frame costs the rows on screen while an app's lazy stack searches
//  its rows for the one a `@FocusState` value binds: no more than a frame
//  with no search. The search asks for each next frame with nothing the
//  render cache keeps dropped; dropping the column's entries instead dropped
//  its size and the scroll view's, and each row on screen was measured and
//  drawn twice a frame for as long as the search ran. And a
//  value that is no row's `ForEach` id reads the rows' keys to say so once,
//  as the search begins, not on each of its frames.
//
//  Created by Wade Tregaskis
//  License: MIT

import Observation
import Testing

@testable import TUI
@testable import TUIApp
@testable import TUIFoundation
import TUITesting
@testable import TUIView

/// How often each row was measured and drawn, by its index.
@MainActor
private final class PassLog {
    var measures: [Int: Int] = [:]
    var draws: [Int: Int] = [:]
}

/// A row that counts its measures and its draws.
private struct PassRow: View, Renderable, Layoutable {
    let log: PassLog
    let index: Int

    var body: Never { fatalError("PassRow renders via Renderable") }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        MainActor.assumeIsolated { log.draws[index, default: 0] += 1 }
        return FrameBuffer(lines: ["r\(index)"], width: 8)
    }

    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        MainActor.assumeIsolated { log.measures[index, default: 0] += 1 }
        return ViewSize.fixed(8, 1)
    }
}

/// The row the test writes the focus to, observed.
@Observable
@MainActor
private final class PassTarget {
    var row: Int?
}

/// 10,000 buttons in a lazy stack, each bound by a value that is not its
/// data id, so a write is found by the search.
private struct PassPage: View {
    let log: PassLog
    let target: PassTarget
    @FocusState private var focus: String?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(0..<10_000, id: \.self) { index in
                    Button { } label: { PassRow(log: log, index: index) }
                        .focusID("b\(index)").focused($focus, equals: "v\(index)")
                }
            }
        }
        .frame(height: 10)
        .onChange(of: target.row) { _, new in focus = new.map { "v\($0)" } }
    }
}

/// How many times the rows' ids were read.
@MainActor
private final class KeyLog {
    var reads = 0
}

/// A row's element, whose id counts its reads.
private struct KeyedRow {
    let index: Int
    let log: KeyLog

    var key: String {
        MainActor.assumeIsolated { log.reads += 1 }
        return "k\(index)"
    }
}

/// The value the test writes the focus to, observed.
@Observable
@MainActor
private final class KeyTarget {
    var value: String?
}

/// A button for each of `rows` in a lazy stack, identified by its counted
/// key and bound by "b" and its index, which is no row's key.
private struct KeyedPage: View {
    let rows: [KeyedRow]
    let target: KeyTarget
    @FocusState private var focus: String?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(rows, id: \.key) { row in
                    Button { } label: { Text(verbatim: "r\(row.index)") }.focused($focus, equals: "b\(row.index)")
                }
            }
        }
        .frame(height: 10)
        .onChange(of: target.value) { _, new in focus = new }
    }
}

@MainActor
@Suite("Lazy stack focus search frames")
struct LazyStackFocusSearchFrameTests {
    @Test("A frame of a search measures and draws the rows on screen as often as a frame with none")
    func searchFrameCostsTheRowsOnScreenNothing() {
        let log = PassLog()
        let target = PassTarget()
        let app = TestApp(width: 40, height: 14) { PassPage(log: log, target: target) }
        app.advance(by: .milliseconds(30))
        _ = app.screen
        let onScreen = 0..<10
        func read() -> (frames: Int, measures: [Int], draws: [Int], looked: Int) {
            log.measures = [:]
            log.draws = [:]
            let frames = app.headless.framesDrawn
            app.advance(by: .milliseconds(17))
            _ = app.screen
            return (
                app.headless.framesDrawn - frames, onScreen.map { log.measures[$0] ?? 0 },
                onScreen.map { log.draws[$0] ?? 0 }, log.measures.count)
        }
        let idle = read()
        #expect(idle.frames == 1, "a read with nothing sought draws one frame: \(idle.frames)")
        target.row = 9_000
        _ = read()
        // A read wholly inside the search, which looks at 256 rows a frame.
        let searching = read()
        #expect(searching.looked > 1_000, "the search went on: \(searching.looked) rows measured")
        #expect(
            searching.measures == idle.measures.map { $0 * searching.frames },
            "measures over \(searching.frames) frames: \(searching.measures), a frame with none: \(idle.measures)")
        #expect(
            searching.draws == idle.draws.map { $0 * searching.frames },
            "draws over \(searching.frames) frames: \(searching.draws), a frame with none: \(idle.draws)")
    }

    @Test("A search for a value that is no row's id reads the rows' keys for it as it begins, not on every frame")
    func missReadAsTheSearchBegins() {
        let log = KeyLog()
        let target = KeyTarget()
        let rows = (0..<10_000).map { KeyedRow(index: $0, log: log) }
        let app = TestApp(width: 40, height: 14) { KeyedPage(rows: rows, target: target) }
        app.advance(by: .milliseconds(30))
        _ = app.screen
        target.value = "none"
        let reads = (0..<6).map { _ in
            let start = log.reads
            app.advance(by: .milliseconds(17))
            _ = app.screen
            return log.reads - start
        }
        // The first read reads every key, to find none is "none"; the reads
        // after it, several frames each, read the keys of the rows the search
        // draws, and not all 10,000 again on any frame.
        #expect(reads[0] >= 10_000, "\(reads) keys read")
        #expect(reads.dropFirst().allSatisfy { $0 < 10_000 }, "\(reads) keys read")
    }
}
