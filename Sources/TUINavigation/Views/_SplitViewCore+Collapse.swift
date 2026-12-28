//  🖥️ TUI — A Terminal UI framework for Swift
//  _SplitViewCore+Collapse.swift
//
//  A split view's collapsed panes: which can collapse, the arrow on the divider
//  that opens one, and keeping what is not drawn.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

extension _SplitViewCore {
    /// How each pane collapses: as ``View/splitViewPaneCollapsed(_:)`` on it
    /// says, and an inspector's as its host does; `nil` for one that does not.
    func collapses(of children: [ChildView]) -> [SplitPaneCollapse?] {
        let edgeIndex = edgePane.map { pane in
            pane.edge == .leading || pane.edge == .top ? 0 : children.count - 1
        }
        return children.enumerated().map { index, child in
            index == edgeIndex ? edgePane?.collapse : SplitPaneCollapse.of(child.wrappedView)
        }
    }

    /// The divider beside the pane `toggle` hides, of `count` panes' dividers.
    private func hidingDivider(_ count: Int, _ toggle: PanelToggle?) -> Int? {
        toggle.map { toggle in toggle.edge == .leading || toggle.edge == .top ? 0 : count - 2 }
    }

    /// The dividers that carry an arrow: the one beside the pane `toggle`
    /// hides, and those beside a `hidden` pane, a collapsed one — but not one
    /// whose header row is being dragged, until it is let go: the drag is that
    /// row's, and would end if the row stopped being the divider, so it could
    /// not go back and open the pane it had collapsed.
    func arrowDividers(_ hidden: [Bool], _ toggle: PanelToggle?, context: RenderContext) -> Set<Int> {
        var arrows = Set(
            hidden.indices.dropLast().filter {
                (hidden[$0] || hidden[$0 + 1]) && !isDraggedByHeader($0, context: context)
            })
        if let hiding = hidingDivider(hidden.count, toggle) { arrows.insert(hiding) }
        return arrows
    }

    /// Whether divider `index` is being dragged by the header row it is drawn
    /// as. A drag given up without its release leaves no gesture under way.
    private func isDraggedByHeader(_ index: Int, context: RenderContext) -> Bool {
        let handler: StateBox<_SplitPaneDividerHandler>? = context.stateStorage?.existingStorage(
            for: StateStorage.StateKey(
                identity: context.identity, propertyIndex: SplitPaneStateIndex.dividerHandlerBase + index))
        return handler?.value.headerDrag != nil
            && context.environment.mouseEventDispatcher?.hasGestureUnderWay == true
    }

    /// The arrow divider `index` carries: beside a collapsed pane, one that
    /// opens it, pointing the way the divider goes; beside the pane `edgeToggle`
    /// hides, the toggle's, pointing the way the pane closes (▶ before a
    /// trailing pane); else none.
    func arrow(
        of index: Int, hidden: [Bool], collapses: [SplitPaneCollapse?], edgeToggle: PanelToggle?,
        context: RenderContext
    ) -> SplitDividerArrow? {
        let language = context.environment.stringLanguage
        if let pane = [index, index + 1].first(where: { hidden[$0] }), let collapse = collapses[pane] {
            let opensForwards = pane == index
            let glyph =
                axis == .horizontal
                ? (opensForwards ? TerminalSymbols.rightArrow : TerminalSymbols.leftArrow)
                : (opensForwards ? TerminalSymbols.downArrow : TerminalSymbols.upArrow)
            return SplitDividerArrow(
                glyph: glyph, perform: { collapse.set(false) },
                label: LocalizationService.shared.string(
                    for: axis == .horizontal ? LocalizationKey.StatusBar.showColumn : .open, in: language))
        }
        guard let edgeToggle, index == hidingDivider(hidden.count, edgeToggle) else { return nil }
        let action = edgeToggle.action
        return SplitDividerArrow(
            glyph: edgeToggle.arrow, perform: { action.perform() },
            label: edgeToggle.activationLabel(named: edgeToggle.name(in: context), in: language))
    }

    /// Keeps the state of `child`, a collapsed pane, which is not drawn, as a
    /// collapsed disclosure group keeps its content's: a list comes back
    /// scrolled where it was.
    func keepState(of child: ChildView, context: RenderContext) {
        guard !context.isMeasuring, let stateStorage = context.stateStorage else { return }
        // The pane itself as well as what is below it: a retained subtree is
        // its root's strict descendants.
        let identity = child.identity(in: context)
        stateStorage.markActive(identity)
        stateStorage.retainSubtree(identity)
    }
}
