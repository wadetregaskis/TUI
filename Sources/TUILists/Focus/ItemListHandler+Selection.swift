//  🖥️ TUI — A Terminal UI framework for Swift
//  ItemListHandler+Selection.swift
//
//  `List`/`Table` selection: the macOS model (plain click = sole selection,
//  Shift = range from the anchor, Ctrl/Cmd = toggle), the `v` extend mode that
//  stands in for Shift+arrows where terminals strip the modifier, and the
//  anchor bookkeeping the two share. Split from ItemListHandler.swift purely
//  for length; it is the same type.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFoundation

// MARK: - Selection Helpers

extension ItemListHandler {
    /// Enter/Space at the focused row. With an activation action set, Enter
    /// "opens" the row while Space remains the selection key (the
    /// file-browser convention); without one, both keep the original select
    /// behaviour. Either way the key is an *action*, so it ends extend mode.
    @MainActor
    func handleSelectionKey(_ key: Key) {
        isExtendingSelection = false
        // From no row (``cursorIsUnplaced``) there is no row to choose or open.
        guard !cursorIsUnplaced else { return }
        if key == .enter, let primaryAction, let id = id(at: focusedIndex) {
            AmbientApp.renderState?.noteControlActivated()
            primaryAction(id)
            return
        }
        if key == .space {
            // Taken, so it reaches nothing else, as on macOS, where Space in
            // a single-selection list does nothing.
            if keysKeepSelection { return }
            toggleFocusedRow()
        } else {
            chooseFocusedRow()
        }
    }

    // Asked for by tuitop (G4, 2026-12-09): a master list with details beside
    // it wants a selection always. The owner ruled it so on 2026-12-12
    // (SPACE-UNDER-FOLLOW (b)); A-FIRSTKEY-3 (Space clears, the cursor stays
    // placed and drawn) still holds for a multiple selection and for a list
    // without the modifier. Return keeps it too, since the ruling's reason is
    // that no key empties such a list (the coordinator, 2026-12-12).
    /// Whether Space and Return leave the focused row's selection as it is:
    /// under `.selectionFollowsCursor()`, a single selection's selected row. A
    /// single-selection list on macOS can't be emptied from the keyboard, and a
    /// list whose keys select as they move is that list. Return still does
    /// what else it does on the row (``chooseFocusedRow()``). A multiple
    /// selection keeps the keys' toggle, the keyboard's stand-in for a
    /// Command-click, and a row the selection is not on (the pointer moved the
    /// cursor there) is still selected by them. Not in the column of a
    /// collapsed split view, where the keys choose the row and go to the next
    /// column.
    private var keysKeepSelection: Bool {
        selectionFollowsCursor && selectionMode == .single && compactColumnAdvance == nil
            && isSelected(at: focusedIndex)
    }

    // Link rows: measured in `Tools/SwiftUIProbes/NavigationLink as a list
    // row/links.out`, case B. Return clearing the row came back to was
    // LIST-RETURN-AFTER-POP (2026-11-30). Space clearing: `SwiftUI
    // compatibility guide.md` §2.11. This narrowing of deviation V1
    // (`Deliberate deviations from SwiftUI.md`) for a link row in a stack was
    // confirmed by the owner 2026-11-30 (V1-LINKROW a).
    // Button rows: measured in `Tools/SwiftUIProbes/Return on a List row that
    // is a Button/buttonrows.out`; the deviation was approved by the owner
    // 2026-11-30 (NR-BUTTONROW (b); `Deliberate deviations from SwiftUI.md`,
    // V11).
    /// What Return does to the focused row where the list has no action for
    /// it, and a tree's Return on a leaf, which has no branch to disclose:
    /// what Space does (``toggleFocusedRow()``), except on a selected row
    /// whose `NavigationLink` the list follows. There it follows the link
    /// again and leaves the row selected, where toggling would clear the
    /// selection and follow nothing. Under `.selectionFollowsCursor()` a
    /// single selection's selected row stays selected too
    /// (``keysKeepSelection``).
    ///
    /// SwiftUI keeps a stack's list row selected over the push and the pop,
    /// and Return on it pushes again. Were Return to toggle here, the row the
    /// user came back to would be the one row in the list Return could not
    /// follow: the second Return would clear it. Space still clears it, the
    /// list's way back to nothing selected, except under the modifier.
    ///
    /// Where choosing the row followed no link, and the row's only focusable
    /// control is a `Button` (the row's content, or one beside text and
    /// other views that take no focus: ``RowControls/button``), Return then
    /// presses it, in a list with a selection or without one; a disabled
    /// button does nothing. In a list with a selection the row's selection
    /// changes first, as it does on any row. SwiftUI's Return on such a row
    /// presses nothing: TUI differs on purpose, so that what a click on the
    /// row's button does has a key: no interaction is the mouse's alone.
    /// Space only selects.
    @MainActor
    package func chooseFocusedRow() {
        let index = focusedIndex
        let followed: Bool
        if followsLinkAgain(at: index) {
            anchorOnSelection(at: index)
            followed = followRowLink(at: index)
        } else if keysKeepSelection {
            // The selection stays, and the row's button is still pressed.
            anchorOnSelection(at: index)
            followed = false
        } else {
            followed = toggleFocusedRow()
        }
        if !followed { pressRowButton(at: index) }
    }

    /// What Space does to the focused row: toggles its selection, anchors a
    /// later Shift-extend on it, and follows its `NavigationLink` when that
    /// selected it. Answers whether it followed one.
    @MainActor
    @discardableResult
    func toggleFocusedRow() -> Bool {
        toggleSelectionAtFocusedIndex()
        anchorOnSelection(at: focusedIndex)
        return followRowLink(at: focusedIndex)
    }

    /// Presses the `Button` that is the only focusable control of the row at
    /// `index`, if it is one and enabled (``chooseFocusedRow()``).
    @MainActor
    private func pressRowButton(at index: Int) {
        guard let button = rowControls[index]?.button, button.canBeFocused else { return }
        AmbientApp.renderState?.noteControlActivated()
        button.press()
    }

    // A sidebar's re-click clearing: `SwiftUI compatibility guide.md` §2.11.
    /// Whether choosing the row at `index` by Return or a click follows its
    /// link again rather than toggling its selection: a selected row holding a
    /// link the list follows (``followRowLink(at:)``). A row reports a link
    /// only where a stack is around the list, so a sidebar's re-click still
    /// clears its selection.
    private func followsLinkAgain(at index: Int) -> Bool {
        rowLinks[index] != nil && compactColumnAdvance == nil && isSelected(at: index)
    }

    /// `.selectionFollowsCursor()`: after a key moved the cursor off
    /// `previous`, selects the row it landed on, as a macOS list does — the
    /// whole selection for a single one, that row alone (and the anchor a
    /// Shift-extension pivots on) for a multiple one. The one place every
    /// list, table and tree acts on the setting, called after each key that
    /// moves the cursor and nothing else: the arrows, Home and End, the paging
    /// keys, type select and a tree's Left to the parent. Not the keys that
    /// extend a selection (they select a span themselves), carry a held row,
    /// or delete one.
    ///
    /// Nothing where the cursor did not move, so a Space that cleared the
    /// selection is not undone by an arrow pressed against the end — but a key
    /// that started from no row (`previous` `nil`, ``cursorIsUnplaced``)
    /// selects wherever it put the cursor, so Down onto the first row, or
    /// Home there, selects it; nothing where it found no row to put it on. Nor
    /// in the
    /// column of a collapsed split view, where choosing a row goes to the next
    /// column and the keys browse. A row's `NavigationLink` is not followed:
    /// moving through a list in a stack does not push each row.
    func followCursor(from previous: Int?) {
        guard selectionFollowsCursor, !cursorIsUnplaced, focusedIndex != previous, compactColumnAdvance == nil,
            let id = id(at: focusedIndex)
        else { return }
        // A page key or End can land on a row no frame has drawn: asked first
        // (owner ruling O-04 (b), 2026-11-21).
        learnRefusals(of: IndexSet(integer: focusedIndex))
        guard !selectionDisabledRows.contains(focusedIndex) else { return }
        switch selectionMode {
        case .single:
            writeSingleSelection(id)
        case .multi:
            writeMultiSelection([id])
            selectionAnchor = focusedIndex
        }
        anchorOnSelection(at: focusedIndex)
    }

    // Measured: `Tools/SwiftUIProbes/NavigationLink as a list row/links.out`.
    /// Follows the `NavigationLink` in the row at `index`, if it holds one,
    /// when choosing the row was a choice of it: always in a list with no
    /// selection, and in one with a selection only when the row is now selected
    /// — Space on the selected row clears it, here, and that goes nowhere.
    /// Return or a click on it follows the link again
    /// (``chooseFocusedRow()``, ``followsLinkAgain(at:)``).
    ///
    /// SwiftUI's selection and a row's link are one gesture: a row chosen in a
    /// `List` in a `NavigationStack` is selected and its link followed, whether
    /// or not the list has a selection, and whichever of the row's views the
    /// link is.
    /// A row in a split view's column has no stack to follow into, and is only
    /// selected: the link reports nothing there. Nor does a list with a
    /// selection in the column on top of a collapsed split follow one, though a
    /// stack is around it there: choosing its row has shown the next column.
    @discardableResult
    private func followRowLink(at index: Int) -> Bool {
        let hasSelection = singleSelection != nil || multiSelection != nil
        guard let follow = rowLinks[index],
            !hasSelection || (isSelected(at: index) && compactColumnAdvance == nil)
        else { return false }
        // Not main-actor isolated, but the keys and the clicks that choose a
        // row are only ever handled on the main actor.
        MainActor.assumeIsolated { follow() }
        return true
    }

    // Re-selection as the restore: owner decision, 2026-07-31,
    // `Documentation/Layout and scrolling/Scroll anchoring.md` §3.1. The shadow-switch
    // is that document's §1.2.
    /// The shadow-switch: **selecting a row turns an EDGE anchor into a
    /// Row anchor** on that row, so a follow-the-log view stops chasing the
    /// tail and holds what the user just picked.
    ///
    /// Scoped exactly as the spec scopes it — "selecting a row shadow-switches
    /// **Top/Bottom** modes to Row" — and that is the whole scope: the declared
    /// anchor must name an edge. A declared Window has no edge policy to depart
    /// from, and its app asked for no anchoring at all, so selecting there must
    /// not silently start holding a row.
    ///
    /// It deliberately does NOT also require the view to be undeparted. That
    /// extra guard used to be here, and it made this the *first* switch away
    /// from an edge rather than a gesture the user can reach for: once a scroll
    /// had released the view to `.window`, selecting a row did nothing, so there
    /// was no way back to row-anchoring at all. **Re-selection IS the restore**
    /// — which requires that it work precisely when the view has departed,
    /// since that is the only time there is anything to restore. The
    /// rationale the old guard carried — "the user never asked for
    /// anchoring" — is the *declared Window* case, and that is still excluded
    /// below.
    ///
    /// A code-set `.top`/`.bottom` is overwritten too, on the same reading of
    /// the spec: an app that programmatically re-asserted "follow the log" and a
    /// user who then picks a row want the same thing — stop chasing the tail and
    /// hold this.
    ///
    /// The id is erased through `AnyHashable`, which preserves the base value —
    /// so it round-trips back to the app's own `ID`. If the app bound a
    /// *differently typed* `ScrollAnchor`, the modifier's setter drops the write
    /// rather than force-casting.
    func anchorOnSelection(at index: Int) {
        guard let binding = anchorPositionBinding,
            declaredAnchorMode == .top || declaredAnchorMode == .bottom,
            let id = id(at: index)
        else { return }
        binding.wrappedValue = .row(AnyHashable(id))
    }

    /// Extends the selection by moving the focus cursor `delta` rows (no
    /// wrap — extension clamps at the ends, like macOS) and selecting the
    /// whole span from the anchor to the new cursor. The first extension
    /// anchors at the pre-move cursor.
    func extendSelection(movingBy delta: Int) {
        if selectionAnchor == nil { selectionAnchor = focusedIndex }
        moveFocus(by: delta, wrap: false)
        applyAnchoredSpan()
    }

    /// Extends the selection to `index` (Home/End): the cursor jumps there
    /// and the span from the anchor is selected.
    package func extendSelection(to index: Int) {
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

    // Single-selection toggling: `SwiftUI compatibility guide.md` §2.11.
    /// Applies macOS mouse-selection semantics for a click on `index`:
    ///
    /// - plain click — the clicked row becomes the SOLE selection (and the
    ///   range anchor);
    /// - shift-click — selects the whole span from the anchor to the clicked
    ///   row (replacing the selection, exactly like Finder);
    /// - ctrl- or option-click — toggles the clicked row individually, like
    ///   command-click (terminals never report the command key, so both
    ///   reportable modifiers stand in for it).
    ///
    /// Single-selection mode toggles instead — a DELIBERATE divergence from
    /// macOS, for the same reason the line above gives: no terminal reports the
    /// command key, so the platform's own way of clearing a selection is not
    /// available to reproduce. The
    /// keyboard path (Space toggles at the focus cursor) is unchanged.
    /// Whether a release stamped `clickCount` on `row` completes a
    /// multi-click ON THAT ROW.
    ///
    /// The dispatcher counts by proximity — within one cell, a jitter
    /// allowance for cell-quantised coordinates — and rows are one cell
    /// tall, so two quick clicks on ADJACENT rows arrived stamped 1 and 2:
    /// the second row opened from two clicks that each landed once. The row
    /// identity lives here, where rows exist, shared by both twins.
    package func completesMultiClick(on row: Int, clickCount: Int) -> Bool {
        defer { lastClickedRow = row }
        return clickCount >= 2 && lastClickedRow == row
    }

    @MainActor
    package func handleClickSelection(at index: Int, event: MouseEvent) {
        defer { anchorOnSelection(at: index) }
        focusedIndex = index
        // A click is a pointer gesture with its own selection semantics —
        // whatever it does, it ends keyboard extend mode.
        isExtendingSelection = false
        // In a collapsed split a click chooses the row, whatever the mode.
        guard selectionMode == .multi, compactColumnAdvance == nil else {
            // A click on a selected link row follows it again, as Return
            // does (``chooseFocusedRow()``), rather than clearing it.
            if !followsLinkAgain(at: index) { toggleSelectionAtFocusedIndex() }
            followRowLink(at: index)
            return
        }
        guard let clickedID = id(at: index), !selectionDisabledRows.contains(index) else { return }

        if event.shift, selectionAnchor != nil {
            // The anchor stays put, so successive shift-clicks re-pivot the
            // range around the original anchor (Finder behaviour) — and
            // keyboard extension continues from the same anchor.
            applyAnchoredSpan()
            return
        }

        if event.ctrl || event.meta {
            toggleSelectionAtFocusedIndex()
            return
        }

        writeMultiSelection([clickedID])
        selectionAnchor = index
        followRowLink(at: index)
    }

    /// Toggles the selection state at the focused index.
    ///
    /// Refuses on a row that reports `.selectionDisabled()`, asked first where
    /// no frame has drawn it (``learnRefusals(of:evenIfKept:)``) — the
    /// choke point for both keyboard selection (Enter/Space, via
    /// ``handleSelectionKey(_:)``) and a single-selection click, and for the
    /// ctrl-/option-click toggle in multi-selection mode. The row keeps its
    /// FOCUS; only the commit is refused, matching `.deleteDisabled()`'s
    /// "still takes focus" precedent.
    @MainActor
    func toggleSelectionAtFocusedIndex() {
        guard let itemID = id(at: focusedIndex) else { return }
        learnRefusals(of: IndexSet(integer: focusedIndex))
        guard !selectionDisabledRows.contains(focusedIndex) else { return }
        if let compactColumnAdvance, chooseRow(itemID) {
            compactColumnAdvance()
            return
        }

        switch selectionMode {
        case .single:
            // Clicking the selected row again CLEARS the selection, where
            // macOS (and so SwiftUI) leaves it alone and reserves deselection
            // for command-click. Deliberate, and documented in
            // `SwiftUI compatibility guide.md` §2.11: command-click does not survive
            // most terminal clients, so a port that copied the platform rule
            // here would ship a single-selection list with no way at all to get
            // back to "nothing selected". An obvious way to clear it is worth
            // more than the convention, given the convention's other half is
            // unreachable.
            //
            // Multi-selection does NOT toggle on a plain click — see
            // `handleClickSelection`, which assigns `[clickedID]` — because
            // there the standing-in modifiers (ctrl, option) do reach us, so
            // the macOS rule is reproducible in full and is what we follow.
            writeSingleSelection(singleSelection?.wrappedValue == itemID ? nil : itemID)

        case .multi:
            // Multi-selection: toggle this item in the set. A toggle moves
            // the range anchor (like command-click), so a following range
            // extension pivots around the toggled row.
            if var current = multiSelection?.wrappedValue {
                if current.contains(itemID) {
                    current.remove(itemID)
                } else {
                    current.insert(itemID)
                }
                writeMultiSelection(current)
            }
            selectionAnchor = focusedIndex
        }
    }

    /// Makes `itemID` the whole selection, for a list in the column on top of
    /// a collapsed split view, where choosing a row goes to it: no toggling
    /// off, so the row chosen before going back is chosen again, not cleared.
    /// Answers whether there was a selection to make it — a list with no
    /// selection binding chooses nothing, and goes nowhere, as on iPhone.
    private func chooseRow(_ itemID: SelectionValue) -> Bool {
        switch selectionMode {
        case .single:
            guard singleSelection != nil else { return false }
            writeSingleSelection(itemID)
        case .multi:
            guard multiSelection != nil else { return false }
            writeMultiSelection([itemID])
            selectionAnchor = focusedIndex
        }
        return true
    }

    /// Returns whether the item at the given index is selected.
    ///
    /// - Parameter index: The item index.
    /// - Returns: True if the item is selected.
    package func isSelected(at index: Int) -> Bool {
        guard let itemID = id(at: index) else { return false }
        return isSelected(id: itemID)
    }

    /// Returns whether the item with the given id is selected: the half of
    /// ``isSelected(at:)`` that needs no index, for a caller that has the id
    /// from somewhere other than ``id(at:)``.
    package func isSelected(id itemID: SelectionValue) -> Bool {
        switch selectionMode {
        case .single:
            return singleSelection?.wrappedValue == itemID
        case .multi:
            return multiSelection?.wrappedValue.contains(itemID) ?? false
        }
    }

    // Placed always drawn, unplaced never: the owner, 2026-11-16.
    /// Returns whether the item at the given index is focused: drawn as the
    /// cursor's row while the list holds the focus. None is from no row
    /// (``cursorIsUnplaced``), as a macOS list with nothing selected draws
    /// none: a placed cursor is always drawn, and an unplaced one never is.
    ///
    /// - Parameter index: The item index.
    /// - Returns: True if the item is focused.
    package func isFocused(at index: Int) -> Bool {
        focusedIndex == index && !cursorIsUnplaced
    }
}
