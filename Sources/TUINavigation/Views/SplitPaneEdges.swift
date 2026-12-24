//  🖥️ TUI — A Terminal UI framework for Swift
//  SplitPaneEdges.swift
//
//  What a split view's pane drew along its two edges that face dividers —
//  a box's edge, a header row — read back off the marks its drawing carries.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

/// What a pane drew along its leading and trailing edges, along the split's
/// axis, that the divider beside each can be (``DividerEdge``).
///
/// Read off the marks the pane's drawing carries
/// (``FrameBuffer/markDividerEdge(_:drawnIn:)``), wherever in the pane's views
/// the box or the table was drawn: a view of the app's own, a modifier, a
/// frame, leave a mark where it was, and the split sees it.
struct SplitPaneEdges: Equatable {
    /// What the pane drew along the edge facing the divider before it: the
    /// left edge, or the top.
    var leading: DividerEdge?

    /// What the pane drew along the edge facing the divider after it: the
    /// right edge, or the bottom. Only ever a box.
    var trailing: DividerEdge?

    init(leading: DividerEdge? = nil, trailing: DividerEdge? = nil) {
        self.leading = leading
        self.trailing = trailing
    }

    /// What `buffer`, a pane given a place `extent` cells along `axis` and
    /// `length` across it, drew along the edges `facing` a divider. An edge
    /// facing none — the first pane's leading, the last's trailing — is left
    /// out, so a table at the split's end that reaches its outer edge at one
    /// width and not the next walks no frame again.
    ///
    /// An edge is a box's where the mark of a box's edge lies along it, and
    /// nothing else is drawn there: the rest of the edge is blank, a frame's
    /// or a short box's, which the divider draws its rule over. A padding
    /// between the box and the edge, a view drawn beside the box along it, or
    /// a box cut off there, wider or taller than its place, leaves the
    /// divider a rule of its own. The leading edge of a vertical split's pane
    /// is a header row where a header row's mark spans the whole top row.
    static func of(
        _ buffer: FrameBuffer, along axis: Axis, extent: Int, length: Int, facing: (leading: Bool, trailing: Bool)
    ) -> Self {
        guard facing.leading || facing.trailing else { return Self() }
        let marks = buffer.hitTestRegions.filter(\.isDividerEdgeMark)
        guard !marks.isEmpty else { return Self() }
        var edges = Self()
        if facing.leading {
            if isBoxEdge(of: buffer, marks: marks, leading: true, along: axis, extent: extent, length: length) {
                edges.leading = .box
            } else if axis == .vertical,
                marks.contains(where: {
                    $0.handlerID == .headerRowMark && $0.offsetX == 0 && $0.offsetY == 0 && $0.width == length
                })
            {
                edges.leading = .headerRow
            }
        }
        if facing.trailing,
            isBoxEdge(of: buffer, marks: marks, leading: false, along: axis, extent: extent, length: length)
        {
            edges.trailing = .box
        }
        return edges
    }

    /// Whether `buffer`'s leading or trailing edge along `axis` is a box's: a
    /// box's mark among `marks` lies along it, and every cell of it that no
    /// such mark covers is blank.
    private static func isBoxEdge(
        of buffer: FrameBuffer, marks: [HitTestRegion], leading: Bool, along axis: Axis, extent: Int, length: Int
    ) -> Bool {
        let spans = boxSpans(in: marks, leading: leading, along: axis, extent: extent)
        guard !spans.isEmpty else { return false }
        // A box as long as its pane leaves nothing to read, and most are.
        let uncovered = (0..<max(0, length)).filter { index in !spans.contains { $0.contains(index) } }
        guard !uncovered.isEmpty else { return true }
        if axis == .horizontal {
            return uncovered.allSatisfy { row in
                let cell = SplitEdgeLine.edgeCell(of: buffer, row: row, leading: leading, extent: extent)
                return cell == nil || cell == " "
            }
        }
        let edge = SplitEdgeLine.edge(of: buffer, leading: leading, across: axis, extent: extent, length: length)
        return uncovered.allSatisfy { edge[$0] == nil || edge[$0] == " " }
    }

    /// For each of the `length` cells of `buffer`'s leading or trailing edge
    /// along `axis`, whether a box's mark covers it: the cells that are a
    /// box's edge, its line and whatever it writes into it (a panel's title),
    /// which the divider drawn into the edge keeps (``SplitEdgeLine``).
    static func boxCells(of buffer: FrameBuffer, leading: Bool, along axis: Axis, extent: Int, length: Int) -> [Bool] {
        var cells = [Bool](repeating: false, count: max(0, length))
        for span in boxSpans(in: buffer.hitTestRegions, leading: leading, along: axis, extent: extent) {
            for index in span where cells.indices.contains(index) { cells[index] = true }
        }
        return cells
    }

    /// The cells across `axis` that the boxes' marks among `marks` cover
    /// along the leading or trailing edge of a pane `extent` cells along it:
    /// the marks of their edges across it, a left or right edge's beside a
    /// horizontal split's divider, a top or bottom edge's beside a vertical
    /// one's. An edge a clip cut away left no mark, so a box cut off on the
    /// divider's side covers none of the pane's edge there.
    private static func boxSpans(in marks: [HitTestRegion], leading: Bool, along axis: Axis, extent: Int)
        -> [Range<Int>]
    {
        let edgeMark: HitTestRegion.HandlerID = axis == .horizontal ? .boxColumnMark : .boxRowMark
        var spans: [Range<Int>] = []
        for mark in marks where mark.handlerID == edgeMark {
            let (start, size, across, span) =
                axis == .horizontal
                ? (mark.offsetX, mark.width, mark.offsetY, mark.height)
                : (mark.offsetY, mark.height, mark.offsetX, mark.width)
            guard size > 0, span > 0, leading ? start == 0 : start + size == extent else { continue }
            spans.append(across..<(across + span))
        }
        return spans
    }
}
