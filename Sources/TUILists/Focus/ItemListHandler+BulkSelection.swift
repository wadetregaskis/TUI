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
        let rows = min(anchorRow, cursorRow)...max(anchorRow, cursorRow)
        learnRefusals(of: IndexSet(integersIn: rows))
        var span = Set<SelectionValue>()
        for row in rows where isSelectableRow(row) {
            if let id = id(at: row) { span.insert(id) }
        }
        writeMultiSelection(span)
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
