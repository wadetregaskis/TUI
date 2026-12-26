//  🖥️ TUI — A Terminal UI framework for Swift
//  SplitPaneDividerHandler.swift
//
//  A split view's divider as a focus stop: the keys and the moves that resize
//  the two panes either side of it.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUICore
import TUIFoundation
import TUIGestures

/// One divider: the focus stop and drag target between pane `index` and the
/// one after it.
final class _SplitPaneDividerHandler: PersistedFocusable {
    var focusID: String

    /// ``PersistedFocusable``: answers to `focusID` from now on.
    func repoint(focusID: String) { self.focusID = focusID }

    var canBeFocused = true

    /// The axis the divider moves along: set every render, as the split that
    /// owns it may lay its panes out along the other axis from one frame to
    /// the next (an inspector moved from the side to the bottom).
    var axis: Axis
    let index: Int
    let panes: SplitPaneSizes

    /// The pointer's gesture, from the sizes when it began.
    var drag = DividerDrag<[Int]>()

    /// Hides the pane at the split's end beside the divider — an inspector —
    /// or `nil` where the divider hides nothing. Rebuilt every render.
    var hide: (() -> Void)?

    /// The cell along the divider of its arrow, which a still click on hides
    /// the pane beside it; `nil` without one.
    var arrowCell: Int?

    /// Where along the divider the pointer pressed, and whether it has moved
    /// since: a press and release on the arrow with no movement between is a
    /// click on it.
    var press: (cell: Int, moved: Bool)?

    /// Where a drag on the header row the divider is drawn as was pressed, in
    /// the row's cells, and the sizes it moves from; `nil` when none is under
    /// way.
    var headerDrag: (start: CGPoint, sizes: [Int])?

    init(focusID: String, axis: Axis, index: Int, panes: SplitPaneSizes) {
        self.focusID = focusID
        self.axis = axis
        self.index = index
        self.panes = panes
    }

    func handleKeyEvent(_ event: KeyEvent) -> Bool {
        if let hide, event.key == .enter || event.key == .space {
            hide()
            return true
        }
        switch DividerKeyMove.of(event, along: axis) {
        case .by(let delta): move(by: delta)
        case .toStart: move(by: -DividerKeyMove.farthest)
        case .toEnd: move(by: DividerKeyMove.farthest)
        case nil: return false
        }
        return true
    }

    /// Follows a drag on the header row the divider is drawn as: moves the
    /// divider as far as the pointer has moved along the axis since the press,
    /// calling `began` on the drag's first report.
    func dragHeader(_ value: DragGesture.Value, began: () -> Void) {
        if headerDrag?.start != value.startLocation {
            headerDrag = (value.startLocation, panes.sizes)
            began()
        }
        let delta = axis == .vertical ? value.translation.height : value.translation.width
        move(by: Int(cells: Double(delta)), from: headerDrag?.sizes)
    }

    /// Moves the divider `delta` cells from where it is — or from where it was
    /// when `base` was taken — between its two panes, each kept at least a
    /// cell and inside its bounds; the panes elsewhere do not change. Where the
    /// two panes' bounds leave the divider nowhere to go, it stays.
    ///
    /// - Returns: `true` when the panes' sizes changed.
    @discardableResult
    func move(by delta: Int, from base: [Int]? = nil) -> Bool {
        var sizes = base ?? panes.sizes
        guard index + 1 < sizes.count else { return false }
        let pair = sizes[index] + sizes[index + 1]
        guard pair >= 2 else { return false }
        let bounds = panes.bounds.count == sizes.count ? panes.bounds : Array(repeating: .free, count: sizes.count)
        let (this, next) = (bounds[index], bounds[index + 1])
        let lowest = max(1, this.minimum, pair - next.maximum)
        let highest = min(pair - 1, this.maximum, pair - next.minimum)
        guard lowest <= highest else { return false }
        sizes[index] = min(max(lowest, sizes[index] + delta), highest)
        sizes[index + 1] = pair - sizes[index]
        guard sizes != panes.sizes else { return false }
        panes.sizes = sizes
        panes.choose(sizes)
        return true
    }
}
