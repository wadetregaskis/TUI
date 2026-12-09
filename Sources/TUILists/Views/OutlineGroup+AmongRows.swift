//  🖥️ TUI — A Terminal UI framework for Swift
//  OutlineGroup+AmongRows.swift
//
//  An outline among a list's other rows (`List { OutlineGroup(…); Text("x") }`,
//  in a section beside a row, beside a `ForEach`, under a modifier): the
//  list's walk takes it apart into its rows with the rest of the content, and
//  each is one of the list's rows as an outline that is the list's whole
//  content has them (`OutlineGroup+ListRows.swift`). The list's cursor is its
//  focus, so its triangle is no Tab stop; a branch's links are its own
//  controls and a leaf's are followed from the row; it is named by its node's
//  id where the list's selection can hold one; and the list's Return, Right
//  and Left open and close its branch and walk out of it (OUTLINE-MIXED,
//  2026-12-01). Before, such rows were the rows a stack draws: each triangle a
//  Tab stop, a branch's link drawn as its label, no key of the list's reaching
//  the branch, and under a selection of the nodes' ids no row selectable.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

// MARK: - Taken apart by a list's walk

@MainActor extension OutlineGroup where Leaf: View {
    /// The walk of a branch's subtree a recursive open or close takes
    /// (``subtreeBranchWalk()``), for rows a list's own walk is taking this
    /// outline apart into; `nil` where nothing is, and the rows are a stack's.
    ///
    /// A list's walk keeps every section whole (`SectionWholeness.all`), under
    /// the list's row collector and outside any row it draws: a container
    /// drawing in one of its rows takes its own sections apart, and draws
    /// inside a row the list stamps (``RowEditRestrictions/currentRowIndex``).
    func listedRowsWalk(in context: RenderContext) -> ((Data.Element) -> [ID])? {
        guard context.sectionWholeness == .all, let restrictions = context.environment.listRowEditRestrictions,
            restrictions.currentRowIndex == nil
        else { return nil }
        return subtreeBranchWalk()
    }
}

// MARK: - A row the list drives

@MainActor extension _OutlineRow: OutlineRowMarking {
    var isListedOutlineRow: Bool { branchesUnder != nil }

    func outlineNodeID<T>(as type: T.Type) -> T? { id as? T }

    var outlineDepth: Int { depth }

    var outlineLabel: any View { content(element) }

    /// As an outline list's disclosure moves a row (`installActivation`): a
    /// recursive gesture takes its direction from this node and carries it
    /// down the subtree.
    func setOutlineRowExpanded(_ target: Bool?, includingDescendants: Bool) -> Bool {
        guard isBranch else { return false }
        let all = includingDescendants ? branchesUnder?(element) ?? [id] : [id]
        let wanted = target ?? !expansion.read().open.contains(id)
        return expansion.set(all, open: wanted) != nil
    }
}

/// The outline rows a list's walk took apart among its other rows, as one
/// outline the list opens and closes rows of (``OutlineRowActivating``): each
/// found by the id the list names it by, its parent by the rows before it.
@MainActor
struct ListedOutlines<ID: Hashable>: OutlineRowActivating {
    /// The rows, in the walk's order.
    let rows: [ListedOutlineRow<ID>]

    /// The outline rows as one, or `nil` where the walk took none apart.
    static func make(_ rows: [ListedOutlineRow<ID>]) -> Self? {
        rows.isEmpty ? nil : Self(rows: rows)
    }

    @discardableResult
    func setRowExpanded(_ id: AnyHashable, to target: Bool?, includingDescendants: Bool) -> Bool {
        guard let index = index(of: id) else { return false }
        return rows[index].row.setOutlineRowExpanded(target, includingDescendants: includingDescendants)
    }

    /// The nearest row before it one level up, among the outline rows that
    /// run up to it unbroken: an outline's rows are its nodes depth first, so
    /// that is its parent, in its own outline. A root has none.
    func parentRowID(of id: AnyHashable) -> AnyHashable? {
        guard let index = index(of: id) else { return nil }
        let depth = rows[index].row.outlineDepth
        guard depth > 0 else { return nil }
        var candidate = index
        while candidate > 0, rows[candidate - 1].place == rows[candidate].place - 1 {
            candidate -= 1
            guard rows[candidate].row.outlineDepth == depth - 1 else { continue }
            guard let parent = rows[candidate].id.id else { return nil }
            return AnyHashable(parent)
        }
        return nil
    }

    /// Which row the list names `id`: asked when a key arrives, of the rows
    /// alone, a screenful or a few.
    private func index(of id: AnyHashable) -> Int? {
        guard let wanted = id as? ID else { return nil }
        return rows.firstIndex { $0.id.id == wanted }
    }
}

// MARK: - A branch's own links

// Owner's ruling OUTLINE-LINKFACE (a) (2026-12-01): a branch's Return opens and
// closes it. Measured as drawn since HUNT-FITWIDTH.
/// A list's branch row, measured and drawn as a row whose links are its own
/// controls (``RowEditRestrictions/drawingRowWithOwnLinks(_:)``): buttons
/// that report nothing to the list, whose Return opens and closes the branch.
/// Measured as it is drawn, so a list sized to fit holds it.
struct _OutlineBranchLinks<Content: View>: View, Renderable, Layoutable {
    let content: Content

    var body: Never { fatalError("_OutlineBranchLinks renders via Renderable") }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        guard let restrictions = context.environment.listRowEditRestrictions else {
            return TUIView.renderToBuffer(content, context: context)
        }
        return restrictions.drawingRowWithOwnLinks { TUIView.renderToBuffer(content, context: context) }
    }

    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        guard let restrictions = context.environment.listRowEditRestrictions else {
            return measureChild(content, proposal: proposal, context: context)
        }
        return restrictions.drawingRowWithOwnLinks { measureChild(content, proposal: proposal, context: context) }
    }
}
