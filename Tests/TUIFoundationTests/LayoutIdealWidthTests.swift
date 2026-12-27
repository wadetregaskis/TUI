//  🖥️ TUI — A Terminal UI framework for Swift
//  LayoutIdealWidthTests.swift
//
//  A custom `Layout` asked for its ideal width is offered no width, as
//  SwiftUI offers it an unspecified one: by `ViewThatFits`, which then
//  compares the answer with the room there is, and by `fixedSize()`, which
//  draws at it. Offered the probe's budget as its width, a layout written
//  `proposal.width ?? ideal` answered the budget.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIFoundation
@testable import TUITestSupport

/// Its subviews side by side, a cell apart, across what it is offered, or
/// across their ideal widths when it is offered none.
private struct Columns: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> ViewSize {
        ViewSize(width: proposal.width ?? ideal(subviews), height: 1)
    }

    func placeSubviews(in bounds: CellRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.x
        for subview in subviews {
            subview.place(at: CellPoint(x: x, y: bounds.y), proposal: .unspecified)
            x += subview.sizeThatFits(.unspecified).width + 1
        }
    }

    private func ideal(_ subviews: Subviews) -> Int {
        subviews.map { $0.sizeThatFits(.unspecified).width }.reduce(0, +) + max(0, subviews.count - 1)
    }
}

/// Ten by ten unless told otherwise, as a layout that answers
/// `proposal.replacingUnspecifiedDimensions()` is.
private struct TenSquare: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> ViewSize {
        ViewSize(width: proposal.width ?? 10, height: 1)
    }

    func placeSubviews(in bounds: CellRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews { subview.place(at: CellPoint(x: bounds.x, y: bounds.y), proposal: .unspecified) }
    }
}

@MainActor
@Suite("A Layout's ideal width")
struct LayoutIdealWidthTests {
    private func drawn(_ view: some View, width: Int) -> [String] {
        renderToBuffer(view, context: makeRenderContext(width: width, height: 4)).lines.map {
            $0.stripped.trimmingCharacters(in: .whitespaces)
        }
    }

    private var choice: some View {
        ViewThatFits(in: .horizontal) {
            Columns {
                Text("Name")
                Text("Size")
                Text("Modified")
            }
            Text("…")
        }
    }

    @Test("ViewThatFits takes a layout whose ideal width fits, and passes one whose does not")
    func viewThatFitsAsksTheIdeal() {
        #expect(drawn(choice, width: 80).first == "Name Size Modified")
        #expect(drawn(choice, width: 18).first == "Name Size Modified")
        #expect(drawn(choice, width: 10).first == "…")
    }

    @Test("A layout with a fixed ideal fits a ViewThatFits")
    func fixedIdealFits() {
        let view = ViewThatFits(in: .horizontal) {
            TenSquare { Text("x") }
            Text("…")
        }
        #expect(drawn(view, width: 40).first == "x")
        #expect(drawn(view, width: 6).first == "…")
    }

    @Test("fixedSize() draws a layout at its ideal width")
    func fixedSizeIsTheIdeal() {
        let fixed = Columns {
            Text("Name")
            Text("Size")
            Text("Modified")
        }
        .fixedSize()
        let context = makeRenderContext(width: 80, height: 4)
        #expect(measureChild(fixed, proposal: ProposedViewSize(width: 80, height: 4), context: context).width == 18)
        #expect(renderToBuffer(fixed, context: context).width == 18)
    }

    @Test("Offered a width, a layout is still told it")
    func offeredWidthIsPassedOn() {
        let columns = Columns { Text("Name") }
        let context = makeRenderContext(width: 30, height: 4)
        #expect(measureChild(columns, proposal: ProposedViewSize(width: 30, height: 4), context: context).width == 30)
        #expect(measureChild(columns, proposal: ProposedViewSize(width: nil, height: 4), context: context).width == 30)
    }
}
