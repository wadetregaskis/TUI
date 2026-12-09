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

    /// How each divider between `children` meets them, first to last.
    @MainActor
    static func joins(of children: [ChildView]) -> [Self] {
        guard children.count > 1 else { return [] }
        let boxes = children.map { drawsBox($0.wrappedView) }
        return (0..<(children.count - 1)).map { index in
            switch (boxes[index], boxes[index + 1]) {
            case (true, true): .shared
            case (true, false): .edgeBefore
            case (false, true): .edgeAfter
            case (false, false): .rule
            }
        }
    }

    /// Whether `view` draws a box: it, or the view inside the wrappers round
    /// it that hold one view (a frame, a padding, an environment modifier, a
    /// view builder's `if`), as a sheet finds a box in its content. A view of
    /// the app's own is not looked into: the box must be written at the pane.
    ///
    /// A promise about the usual case, not a guarantee — a box can be smaller
    /// than its pane, a padding can stand between them — so the divider reads
    /// the edge it is drawn over, and draws its own rule where that is not a
    /// box's line (``SplitEdgeLine``).
    @MainActor
    static func drawsBox(_ view: any View) -> Bool {
        var current = view
        while true {
            if current is any DrawsBox { return true }
            if let wrapper = current as? any SingleContentWrapper {
                current = wrapper.wrappedContent
            } else if let wrapper = current as? any PresentationTraitWrapper {
                current = wrapper.presentationTraitContent
            } else {
                return false
            }
        }
    }
}
