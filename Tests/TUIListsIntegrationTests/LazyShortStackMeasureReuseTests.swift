//  🖥️ TUI — A Terminal UI framework for Swift
//  LazyShortStackMeasureReuseTests.swift
//
//  A LazyVStack of <= 256 rows inside a ScrollView measures its slots in
//  `renderViewportWindow` at the same natural-extent height budget that
//  `ScrollView.contentExtents` used, so rows hit the measure memo instead of
//  re-running their bodies when `extents.height` differs from the ladder rung.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUITestSupport

@MainActor
@Suite("Lazy short stack reuses measure memos across contentExtents and renderViewportWindow")
struct LazyShortStackMeasureReuseTests {
    @MainActor
    private final class Counter {
        var perRow: [Int: Int] = [:]
    }

    private struct CountingRow: View, @MainActor Equatable {
        let id: Int
        let counter: Counter

        nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.id == rhs.id && lhs.counter === rhs.counter
        }

        var body: some View {
            counter.perRow[id, default: 0] += 1
            return VStack(alignment: .leading, spacing: 0) {
                Text("Row \(id) line 1")
                Text("Row \(id) line 2")
            }
        }
    }

    @Test("Appending a row to a <=256-row LazyVStack does not re-run unchanged off-screen row bodies")
    func appendDoesNotRemeasureOffScreenRows() {
        let counter = Counter()
        let tui = TUIContext()
        let focus = FocusManager()

        func draw(count: Int) {
            var env = EnvironmentValues()
            env.focusManager = focus
            let context = RenderContext(
                availableWidth: 60, availableHeight: 16, environment: env, tuiContext: tui)
            tui.stateStorage.beginRenderPass()
            tui.renderCache.beginRenderPass()
            focus.beginRenderPass()
            let view = ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(0..<count, id: \.self) { index in
                        CountingRow(id: index, counter: counter)
                    }
                }
            }
            _ = renderToBuffer(view, context: context)
            focus.endRenderPass()
            tui.stateStorage.endRenderPass()
            tui.renderCache.removeInactive()
        }

        // Frame 1: settles scrollbar width and populates measure memos for all 64 rows.
        draw(count: 64)
        // Frame 2: steady state — off-screen row 50 should hit its measure memo (0 body runs).
        counter.perRow.removeAll()
        draw(count: 64)
        #expect(counter.perRow[50, default: 0] == 0, "steady frame re-ran off-screen row 50: \(counter.perRow[50, default: 0])")

        // Frame 3: append 1 row, growing `extents.height` by 2 lines.
        // Without the ladder-budget match in `renderViewportWindow`, `availableHeight`
        // changes from 128 to 130 and every off-screen row misses its measure memo.
        counter.perRow.removeAll()
        draw(count: 65)
        #expect(
            counter.perRow[50, default: 0] == 0,
            "appending a row re-ran unchanged off-screen row 50: \(counter.perRow[50, default: 0])")
    }
}
