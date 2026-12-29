//  🖥️ TUI — A Terminal UI framework for Swift
//  ItemListHandler+BulkSelection.swift
//
//  `List`/`Table` selections of more than one row at once: the span from the
//  anchor that Shift and the `v` extend mode build, and Select All and
//  Deselect All. Split from ItemListHandler+Selection.swift purely for length;
//  it is the same type.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFoundation

// MARK: - Spans and Select All

extension ItemListHandler {
    /// Extends the selection by moving the focus cursor `delta` rows (no
    /// wrap — extension clamps at the ends, like macOS) and selecting the
    /// whole span from the anchor to the new cursor. The first extension
    /// anchors at the pre-move cursor.
    func extendSelection(movingBy delta: Int) {
        guard itemCount > 0 else { return }
        if selectionAnchor == nil { selectionAnchor = focusedIndex }
        moveFocus(by: delta, wrap: false)
        applyAnchoredSpan()
    }

    /// Extends the selection to `index` (Home/End): the cursor jumps there
    /// and the span from the anchor is selected.
    package func extendSelection(to index: Int) {
        guard itemCount > 0 else { return }
        if selectionAnchor == nil { selectionAnchor = focusedIndex }
        focusedIndex = max(0, min(itemCount - 1, index))
        ensureFocusedItemVisible()
        applyAnchoredSpan()
    }

    /// Replaces the selection with the span between ``selectionAnchor`` and
    /// the focus cursor, skipping the rows ``isSelectableRow(_:)`` refuses —
    /// a `.selectionDisabled()` row inside the span stays out of it, as
    /// SwiftUI's does, a row of it no frame has drawn asked first
    /// (``learnRefusals(of:evenIfKept:)``). Shared by shift-click
    /// and every keyboard extension gesture, so the two pivot around the same
    /// anchor. Both ends are clamped into the current data range first — the
    /// anchor persists across frames and the data can shrink underneath it
    /// (the inverted-range trap of the scroll-offset seam).
    func applyAnchoredSpan() {
        guard let anchor = selectionAnchor, itemCount > 0 else { return }
        let bound = itemCount - 1
        let anchorRow = max(0, min(bound, anchor))
        let cursorRow = max(0, min(bound, focusedIndex))
        if let span = spanMoved(from: anchorRow, to: cursorRow) {
            writeMultiSelection(span)
            return
        }
        let rows = min(anchorRow, cursorRow)...max(anchorRow, cursorRow)
        learnRefusals(of: IndexSet(integersIn: rows))
        var span = Set<SelectionValue>()
        var ids: [SelectionValue] = []
        ids.reserveCapacity(rows.count)
        for row in rows where isSelectableRow(row) {
            if let id = id(at: row) {
                span.insert(id)
                ids.append(id)
            }
        }
        // Only a span of rows that are all in it, each with an id no other has.
        if span.count == rows.count, !rowRefusalMemory.keepsAny, selectionDisabledRows.isEmpty {
            appliedSpan = AppliedSpan(
                anchor: anchorRow, end: cursorRow, rowCount: itemCount, ids: anchorRow <= cursorRow ? ids : ids.reversed(),
                selection: span, refusalChanges: rowRefusalMemory.changes)
        } else {
            appliedSpan = nil
        }
        writeMultiSelection(span)
    }

    /// Forgets what was kept of the span from the anchor there was, which has
    /// moved or gone.
    func forgetAnchoredSpan() {
        rowRefusalMemory.clearProbedClean()
        appliedSpan = nil
    }

    /// A span ``applyAnchoredSpan()`` selected, every row of it: what lets the
    /// next one from the same anchor add or take out the rows the cursor
    /// passed, rather than ask, hash and select every row of the span again at
    /// each key of a held Shift-Down.
    ///
    /// Good only while a span made afresh would hold the same ids for the rows
    /// the two share. So: the same anchor and row count; each shared row's id
    /// read again and the one kept, as rows can move under the same count; and
    /// nothing refused, or forgotten of what the rows refuse, since
    /// (``RowRefusalMemory/changes``), so no shared row would be asked again.
    struct AppliedSpan {
        let anchor: Int
        /// The row at the other end, above the anchor, below it or on it.
        var end: Int
        let rowCount: Int
        /// The rows' ids, from the anchor's on to ``end``'s.
        var ids: [SelectionValue]
        /// ``ids``, as the set written.
        var selection: Set<SelectionValue>
        let refusalChanges: Int
    }

    /// The ids from `anchor`'s row to `end`'s, made from the span selected last
    /// (``appliedSpan``), or `nil` where it can't be and every row is to be
    /// asked. The rows the span did not hold are asked what they refuse first.
    private func spanMoved(from anchor: Int, to end: Int) -> Set<SelectionValue>? {
        // Taken out, so it is changed in place; put back only if it holds.
        guard var span = appliedSpan.take(), span.anchor == anchor, span.rowCount == itemCount,
            span.refusalChanges == rowRefusalMemory.changes, selectionDisabledRows.isEmpty,
            span.end == anchor || end == anchor || (span.end < anchor) == (end < anchor)
        else { return nil }
        let step = min(span.end, end) < anchor ? -1 : 1
        let length = abs(end - anchor) + 1
        for place in 0..<min(length, span.ids.count) where id(at: anchor + place * step) != span.ids[place] {
            return nil
        }
        if length > span.ids.count {
            let added = anchor + span.ids.count * step
            learnRefusals(of: IndexSet(integersIn: min(added, end)...max(added, end)))
            guard span.refusalChanges == rowRefusalMemory.changes, selectionDisabledRows.isEmpty else { return nil }
            for place in span.ids.count..<length {
                guard let id = id(at: anchor + place * step), span.selection.insert(id).inserted else { return nil }
                span.ids.append(id)
            }
        } else {
            for id in span.ids[length...] { span.selection.remove(id) }
            span.ids.removeSubrange(length...)
        }
        span.end = end
        appliedSpan = span
        return span.selection
    }

    // Owner's ruling O-04 (2026-11-21): undrawn rows are asked before a key
    // acts on them.
    /// Has the rows in `rows` that no frame has drawn report what they refuse
    /// before a key acts on them: each drawn
    /// as a measure, which registers nothing, through the probe the `List`
    /// installs over its rows (``ItemListHandler/refusalProbe``). A row kept
    /// as refusing is asked again only `evenIfKept`, which the edit keys ask
    /// for, so a delete or a move never acts on a stale answer. A row this
    /// frame drew is never asked: it reported as it drew. Nothing in a
    /// `Table`, which installs no probe.
    func learnRefusals(of rows: IndexSet, evenIfKept: Bool = false) {
        guard let refusalProbe, !rows.isEmpty else { return }
        refusalProbe(rows, evenIfKept)
    }

    /// Whether a bulk gesture — a span, select-all — may take `row`: every
    /// row but a `.selectionDisabled()` one, which refuses a click and Return
    /// already. The one test both bulk paths ask, so neither can forget it.
    private func isSelectableRow(_ row: Int) -> Bool {
        !selectionDisabledRows.contains(row)
    }

    // The toggle: the owner's HE-LISTESC (2026-12-05); *Deliberate deviations
    // from SwiftUI*, V12.
    /// ⌃A (``RowAction/selectAll``): selects every selectable row, or, when
    /// every one is selected already, deselects them all, so the chord a
    /// legacy encoding sends for ⌃⇧A deselects too. A `.selectionDisabled()`
    /// row is not counted: a selection holding every other row is every row.
    /// The toggle is TUI's; macOS's ⌘A only selects.
    func toggleSelectAll() {
        guard selectionMode == .multi else { return }
        let all = allSelectableIDs()
        if !all.isEmpty, let selection = multiSelection?.wrappedValue, all.isSubset(of: selection) {
            deselectAll()
        } else {
            writeMultiSelection(all)
        }
    }

    // The cursor staying: A-FIRSTKEY-3.
    /// ⌃⇧A (``RowAction/deselectAll``): nothing selected. The user's own
    /// clear, so the cursor stays where it is, and extend mode ends.
    func deselectAll() {
        guard selectionMode == .multi else { return }
        writeMultiSelection([])
        selectionAnchor = nil
        isExtendingSelection = false
    }

    // Measuring every undrawn row: owner's ruling O-04 (b), 2026-11-21.
    /// Every selectable row's id: every content row but the
    /// `.selectionDisabled()` ones. The one deliberate O(total)
    /// id materialisation on the windowed `List` path — user-initiated,
    /// never per-frame — and, for the same reason, a measure of every row no
    /// frame has drawn, to ask it whether it refuses.
    private func allSelectableIDs() -> Set<SelectionValue> {
        learnRefusals(of: selectableIndices.isEmpty ? IndexSet(integersIn: 0..<itemCount) : IndexSet(selectableIndices))
        var all = Set<SelectionValue>()
        if selectableIndices.isEmpty {
            all.reserveCapacity(itemCount)
            for row in 0..<itemCount where isSelectableRow(row) {
                if let id = id(at: row) { all.insert(id) }
            }
        } else {
            for row in selectableIndices where isSelectableRow(row) {
                if let id = id(at: row) { all.insert(id) }
            }
        }
        return all
    }
}
