//  🖥️ TUI — A Terminal UI framework for Swift
//  SplitDividerJoin.swift
//
//  How a split view's divider meets the panes either side of it: a rule of its
//  own, or the edge of the box a pane draws, which costs no cell.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

/// How a divider meets the panes either side of it.
///
/// Where a pane draws a box (``DrawsBox``) against the divider, the box's
/// edge is the divider, and the divider takes no cell of its own: the pane
/// gets it. Where both panes draw one, their edges overlap in one line, as
/// a table's column rule is both columns' edge, and the panes have a cell
/// more between them.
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

    /// The cells the divider adds to the panes' extents: a rule's one, an
    /// edge's none, and minus one where two edges overlap.
    var cells: Int {
        switch self {
        case .rule: 1
        case .edgeBefore, .edgeAfter: 0
        case .shared: -1
        }
    }

    /// Whether the divider is drawn in the pane before it.
    var usesPaneBefore: Bool { self == .edgeBefore || self == .shared }

    /// Whether the divider is drawn in the pane after it.
    var usesPaneAfter: Bool { self == .edgeAfter || self == .shared }

    /// How each divider between `children` meets them, first to last: a pane
    /// draws a box where ``drawsBox(_:throughSingleContentWrappers:)`` finds
    /// one in it, through the wrappers that hold one view round a pane (a
    /// frame, a padding, an environment modifier), as the divider reads its
    /// edge back (``SplitEdgeLine``) and draws its rule wherever the box's
    /// line is not.
    @MainActor
    static func joins(of children: [ChildView]) -> [Self] {
        guard children.count > 1 else { return [] }
        let boxes = children.map { drawsBox($0.wrappedView, throughSingleContentWrappers: true) }
        return (0..<(children.count - 1)).map { index in
            switch (boxes[index], boxes[index + 1]) {
            case (true, true): .shared
            case (true, false): .edgeBefore
            case (false, true): .edgeAfter
            case (false, false): .rule
            }
        }
    }
}
