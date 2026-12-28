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

    /// The pointer's gesture, from the split as it was when it began.
    var drag = DividerDrag<SplitPaneSizes.Moment>()

    /// What the divider's arrow, and Return and Space, do: open the collapsed
    /// pane beside it, or hide the pane at the split's end — an inspector — or
    /// `nil` where it has no arrow. Rebuilt every render.
    var activate: (() -> Void)?

    /// The cell along the divider of its arrow, which a still click on works
    /// (``activate``); `nil` without one.
    var arrowCell: Int?

    /// Where along the divider the pointer pressed, and whether it has moved
    /// since: a press and release on the arrow with no movement between is a
    /// click on it.
    var press: (cell: Int, moved: Bool)?

    /// Where a drag on the header row the divider is drawn as was pressed, in
    /// the row's cells, and the split it moves from; `nil` when none is under
    /// way.
    var headerDrag: (start: CGPoint, base: SplitPaneSizes.Moment)?

    /// What the drag under way last asked of the panes, and what came of it
    /// (``answer(to:standing:base:held:)``). A drag's every event is worked out
    /// from where it began, so one that asks the same changes nothing —
    /// whatever a render has made of the sizes since, an inspector's pane gone
    /// from them, say.
    var dragged: (asked: SplitPaneMove, made: SplitPaneMove)?

    init(focusID: String, axis: Axis, index: Int, panes: SplitPaneSizes) {
        self.focusID = focusID
        self.axis = axis
        self.index = index
        self.panes = panes
    }

    func handleKeyEvent(_ event: KeyEvent) -> Bool {
        if let activate, event.key == .enter || event.key == .space {
            activate()
            return true
        }
        let delta: Int
        switch DividerKeyMove.of(event, along: axis) {
        case .by(let cells): delta = cells
        case .toStart: delta = -DividerKeyMove.farthest
        case .toEnd: delta = DividerKeyMove.farthest
        case nil: return false
        }
        moveByKey(delta, isRepeat: event.phase == .repeat)
        return true
    }

    /// Follows a drag on the header row the divider is drawn as: moves the
    /// divider as far as the pointer has moved along the axis since the press,
    /// calling `began` on the drag's first report.
    func dragHeader(_ value: DragGesture.Value, began: () -> Void) {
        if headerDrag?.start != value.startLocation {
            headerDrag = (value.startLocation, beginDrag())
            began()
        }
        guard let base = headerDrag?.base else { return }
        let delta = axis == .vertical ? value.translation.height : value.translation.width
        move(by: Int(cells: Double(delta)), from: base)
    }

    /// The split as a drag of the divider that begins now moves it from.
    func beginDrag() -> SplitPaneSizes.Moment {
        panes.keyRun = nil
        dragged = nil
        return panes.moment
    }

    /// Moves the divider `delta` cells from where it was when a drag took
    /// `base`, between its two panes, each kept inside its bounds, or collapses
    /// one of them (``SplitPaneMove/dragged(_:index:base:)``); the panes
    /// elsewhere do not change.
    ///
    /// - Returns: `true` when the panes changed.
    @discardableResult
    func move(by delta: Int, from base: SplitPaneSizes.Moment) -> Bool {
        guard let standing = SplitPaneMove.standing(index: index, base: base),
            let asked = SplitPaneMove.dragged(delta, index: index, base: base)
        else { return false }
        let last = dragged ?? (standing, standing)
        guard asked != last.asked else { return false }
        let made = answer(to: asked, standing: last.made, base: base) {
            SplitPaneMove.dragged(delta, index: index, base: $0)
        }
        dragged = (asked, made)
        guard made != last.made else { return false }
        apply(made, to: base, keptFrom: base)
        return true
    }

    /// Moves the divider `delta` cells for a key press, between its two panes,
    /// each kept inside its bounds. A press where the divider can go no further
    /// collapses the pane on that side, if it can collapse and the key is not
    /// a held one repeating (`isRepeat`, which only some terminals tell from a
    /// press); and a press away from a collapsed pane opens it.
    func moveByKey(_ delta: Int, isRepeat: Bool) {
        let base = panes.moment
        guard let standing = SplitPaneMove.standing(index: index, base: base),
            let asked = SplitPaneMove.pressed(delta, index: index, base: base, isRepeat: isRepeat)
        else { return }
        // Presses one way are one run, which a pane they collapse is kept from
        // the start of.
        let run = panes.keyRun.flatMap { run in
            run.divider == index && run.forwards == (delta > 0) && run.start.layout == base.layout
                && run.start.sizes.count == base.sizes.count ? run : nil
        } ?? SplitPaneSizes.KeyRun(divider: index, forwards: delta > 0, start: base)
        panes.keyRun = run
        let made = answer(to: asked, standing: standing, base: base) { _ in standing }
        guard made != standing else { return }
        apply(made, to: base, keptFrom: run.start)
    }

    /// What comes of `asked`, a move of the panes from how they stand: itself,
    /// once a pane it collapses or opens has been told and its app has taken
    /// it. An app may not (`.constant(true)`): the divider is then where `held`
    /// says for a pane that cannot collapse, or stays, for one that will not
    /// open.
    private func answer(
        to asked: SplitPaneMove, standing: SplitPaneMove, base: SplitPaneSizes.Moment,
        held: (SplitPaneSizes.Moment) -> SplitPaneMove?
    ) -> SplitPaneMove {
        for pane in [index, index + 1] where standing.collapses(pane) && !asked.collapses(pane) {
            if base.panes[pane]?.ask(false) == false { return standing }
        }
        for pane in [index, index + 1] where asked.collapses(pane) && !standing.collapses(pane) {
            guard base.panes[pane]?.ask(true) == false else { continue }
            var open = base
            open.panes[pane] = nil
            return held(open) ?? standing
        }
        return asked
    }

    /// Makes `move` of the panes as they were in `base`. A pane that collapses
    /// keeps the size it had in `origin`, and the choice of sizes the reader
    /// had made then stands: a pane shrunk on its way to being put away was not
    /// given that size.
    private func apply(
        _ move: SplitPaneMove, to base: SplitPaneSizes.Moment, keptFrom origin: SplitPaneSizes.Moment
    ) {
        var sizes = base.sizes
        var collapsed = base.collapsed
        let (this, next) = (index, index + 1)
        let pair = sizes[this] + sizes[next]
        var isChoice = true
        switch move {
        case .shown(let size):
            (sizes[this], sizes[next]) = (size, pair - size)
            collapsed[this] = nil
            collapsed[next] = nil
        case .collapsed(let pane):
            let other = pane == this ? next : this
            (sizes[pane], sizes[other]) = (0, pair)
            collapsed[other] = nil
            if collapsed[pane] == nil {
                let open = SplitPaneSizes.expanded(origin.sizes, collapsed: origin.collapsed, bounds: origin.bounds)
                collapsed[pane] = SplitPaneSizes.kept(pane, of: open, bounds: origin.bounds)
            }
            SplitPaneSizes.note(other, takingFrom: pane, in: &collapsed)
            isChoice = origin.chosen != nil
        }
        panes.sizes = sizes
        panes.collapsed = collapsed
        // The sizes for when the arrangement comes back: an inspector that has
        // collapsed is gone from the split by the next frame.
        let arrangement = SplitPaneSizes.Arrangement(layout: base.layout, count: sizes.count)
        let open = SplitPaneSizes.expanded(sizes, collapsed: collapsed, bounds: base.bounds)
        panes.remembered[arrangement] = (open, open.reduce(0, +))
        panes.choose(isChoice ? open : nil, for: arrangement)
    }
}
