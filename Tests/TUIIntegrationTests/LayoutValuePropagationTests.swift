//  🖥️ TUI — A Terminal UI framework for Swift
//  LayoutValuePropagationTests.swift
//
//  Created by LAYERED.work
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUIGrid
import TUITesting
@testable import TUITestSupport
@testable import TUIView

private struct SpanLayoutKey: LayoutValueKey {
    static let defaultValue = 1
}

private struct ReadingLayout: Layout {
    let onRead: @MainActor ([Int]) -> Void

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> ViewSize {
        let values = subviews.map { $0[SpanLayoutKey.self] }
        MainActor.assumeIsolated { onRead(values) }
        return ViewSize(width: 10, height: 1)
    }

    func placeSubviews(in bounds: CellRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
            subview.place(at: bounds.origin, proposal: .unspecified)
        }
    }
}

private struct PriorityItem: Identifiable, Equatable {
    let id: Int
    let label: String
    let priority: Double
}

@MainActor
@Suite("LayoutValueKey and layoutPriority propagate through non-layout wrappers and ForEach memos")
struct LayoutValuePropagationTests {

    @Test("ForEach rows wrapped in _MemoizedRow keep layoutPriority inside HStack")
    func forEachMemoizedRowKeepsLayoutPriority() {
        let items = [
            PriorityItem(id: 0, label: "LOWPRIORITYTEXT", priority: 0),
            PriorityItem(id: 1, label: "IMPORTANT", priority: 1),
        ]
        let app = TestApp(width: 14, height: 2) {
            HStack(spacing: 1) {
                ForEach(items) { item in
                    Text(verbatim: item.label)
                        .layoutPriority(item.priority)
                        .foregroundStyle(.red)
                }
            }
        }
        #expect(app.screen.contains("IMPORTANT"), "priority-1 ForEach row should stay whole:\n\(app.screen)")
    }

    @Test("Custom Layout reads layoutValue through foregroundStyle, equatable, and ForEach, but not padding")
    func customLayoutReadsThroughNonLayoutWrappers() {
        var readValues: [Int] = []
        let items = [10, 20]
        let layout = ReadingLayout(onRead: { readValues = $0 })
        let app = TestApp(width: 20, height: 4) {
            layout {
                Text(verbatim: "a").layoutValue(key: SpanLayoutKey.self, value: 3).foregroundStyle(.red)
                ForEach(items, id: \.self) { value in
                    Text(verbatim: "\(value)").layoutValue(key: SpanLayoutKey.self, value: value).foregroundStyle(.blue)
                }
                Text(verbatim: "c").layoutValue(key: SpanLayoutKey.self, value: 9).padding(1)
            }
        }
        _ = app.screen
        #expect(readValues == [3, 10, 20, 1])
    }

    @Test("Grid reads gridCellColumns and gridColumnAlignment through non-layout wrappers")
    func gridReadsTraitsThroughForegroundStyle() {
        let app = TestApp(width: 20, height: 4) {
            Grid(alignment: .leading, horizontalSpacing: 1, verticalSpacing: 0) {
                GridRow {
                    Text(verbatim: "WIDE-SPAN")
                        .gridCellColumns(2)
                        .foregroundStyle(.blue)
                }
                GridRow {
                    Text(verbatim: "L")
                    Text(verbatim: "R")
                        .gridColumnAlignment(.trailing)
                        .foregroundStyle(.green)
                }
            }
        }
        let lines = app.screen.lines
        #expect(lines.count >= 2)
        // If gridCellColumns(2) was dropped by .foregroundStyle(.blue), column 0 would widen to 9
        // and "R" would start at column 10 instead of staying within the 9-cell span.
        let rColumn = lines[1].firstIndex(of: "R").map { lines[1].distance(from: lines[1].startIndex, to: $0) }
        #expect(rColumn != nil && rColumn! < 9, "expected R inside the 2-column span, got lines:\n\(app.screen)")
    }
}
