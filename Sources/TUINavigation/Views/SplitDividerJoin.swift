//  🖥️ TUI — A Terminal UI framework for Swift
//  SplitDividerJoin.swift
//
//  How a split view's divider meets the panes either side of it: a rule of its
//  own, or the edge of the box a pane draws, or the header row a pane below it
//  starts with, either of which costs no cell.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

/// How a divider meets the panes either side of it.
///
/// Where a pane draws a box (``DividerEdge/box``) against the divider, the box's
/// edge is the divider, and the divider takes no cell of its own: the pane
/// gets it. Where both panes draw one, their edges overlap in one line, as
/// a table's column rule is both columns' edge, and the panes have a cell
/// more between them. Where the pane below a divider starts with a header row
/// (``DividerEdge/headerRow``: a plain table's column titles), that row is the
/// divider.
enum SplitDividerJoin: Equatable {
    /// A rule of its own, a cell wide, between the panes.
    case rule
    /// The trailing edge of the box the pane before it draws (the right edge
    /// beside the next pane, or the bottom edge above it).
    case edgeBefore
    /// The leading edge of the box the pane after it draws.
    case edgeAfter
    /// Both panes' edges, overlapping in one line.
    case shared
    /// The header row the pane below it starts with, which is drawn as the
    /// pane draws it and takes a drag up or down as the divider's.
    case headerAfter

    /// The cells the divider adds to the panes' extents: a rule's one, an
    /// edge's none, and minus one where two edges overlap.
    var cells: Int {
        switch self {
        case .rule: 1
        case .edgeBefore, .edgeAfter, .headerAfter: 0
        case .shared: -1
        }
    }

    /// Whether the divider is drawn in the pane before it.
    var usesPaneBefore: Bool { self == .edgeBefore || self == .shared }

    /// Whether the divider is drawn in the pane after it.
    var usesPaneAfter: Bool { self == .edgeAfter || self == .shared }

    /// How each divider between panes that draw `edges` along theirs, first
    /// to last, laid out along `axis`, meets them: a box's edge where a pane
    /// draws one along the side facing the divider (the divider reads it
    /// back, ``SplitEdgeLine``, and draws its rule wherever the box's line is
    /// not); the header row a pane below it starts with, unless the divider
    /// is one of `arrows`, which hide an inspector at the split's end or open a
    /// collapsed pane, and whose arrow needs a cell of its own; else a rule.
    static func joins(of edges: [SplitPaneEdges], along axis: Axis, arrows: Set<Int>) -> [Self] {
        guard edges.count > 1 else { return [] }
        return (0..<(edges.count - 1)).map { index in
            switch (edges[index].trailing == .box, edges[index + 1].leading) {
            case (true, .box): .shared
            case (true, _): .edgeBefore
            case (false, .box): .edgeAfter
            case (false, .headerRow) where axis == .vertical && !arrows.contains(index): .headerAfter
            case (false, _): .rule
            }
        }
    }
}
