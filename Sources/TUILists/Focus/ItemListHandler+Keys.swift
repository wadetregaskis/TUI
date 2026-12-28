//  🖥️ TUI — A Terminal UI framework for Swift
//  ItemListHandler+Keys.swift
//
//  The list handler's keyboard half: what each chord does to the cursor, the
//  selection and the viewport, and the navigation arithmetic behind it. Split
//  from ItemListHandler.swift, which holds the state and its scroll geometry —
//  the two halves had grown past the file-length gate together.
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIFoundation

// MARK: - Key Event Handling

extension ItemListHandler {
    // MODKEY-1 (owner, 2026-12-09).
    /// The chords a list binds: its row shortcuts (``RowShortcuts``: ⌃R to
    /// pick a row up, ⌥↑ to move it, ⌃A to select all), and in a tree ⌥→ and
    /// ⌥←, which open and close a branch with everything under it. No other
    /// key held with a command modifier reaches the list, so ⌃↓ does not move
    /// the cursor and ⌃Space does not choose a row.
    @MainActor
    package func takesCommandChord(_ event: KeyEvent) -> Bool {
        shortcuts.action(for: event) != nil || isTreeChord(event)
    }

    /// ⇧→ and ⇧← in a tree whose columns all fit, but on a row whose swipe
    /// actions they reveal. The tree has no use of its own for Shift there, and
    /// keeps the keys on every row (``handleDisclosureKey(_:)``), so a scroll
    /// view around it never had them.
    @MainActor
    package func leavesSidewaysScrolling(_ event: KeyEvent) -> Bool {
        guard outlineActivation != nil, event.shift, event.key == .left || event.key == .right,
            horizontalScroll?.scrollsForUser != true
        else { return false }
        guard let edge = swipeEdge(for: event), !cursorIsUnplaced else { return true }
        return swipeEdges[focusedIndex]?[edge] == nil
    }

    /// The disclosure arrow `event` names in a tree: ← / → themselves, or
    /// readline's Meta-B / Meta-F (`ESC b` / `ESC f`), which macOS Terminal
    /// and iTerm2's default profile send for ⌥← and ⌥→.
    ///
    /// Only where the terminal cannot tell those apart from ⌥B and ⌥F
    /// (``takesReadlineArrows``). One that reports keys unambiguously sends ⌥→
    /// as itself, so an `ESC f` there is ⌥F, which the menu bar's File menu
    /// and the app's own shortcuts are owed.
    private func outlineArrowKey(for event: KeyEvent) -> Key? {
        switch event.key {
        case .left, .right:
            return event.key
        case .character("b"), .character("B"):
            guard takesReadlineArrows, outlineActivation != nil, event.alt, !event.ctrl, !event.shift, !event.command
            else { return nil }
            return .left
        case .character("f"), .character("F"):
            guard takesReadlineArrows, outlineActivation != nil, event.alt, !event.ctrl, !event.shift, !event.command
            else { return nil }
            return .right
        default:
            return nil
        }
    }

    /// Whether `event` is ⌥→ or ⌥← (or, where ``takesReadlineArrows``, their
    /// readline equivalents `ESC f` / `ESC b`), which in a tree open or close a branch with everything under it.
    private func isTreeChord(_ event: KeyEvent) -> Bool {
        guard outlineActivation != nil, event.alt, !event.ctrl, !event.command else { return false }
        return outlineArrowKey(for: event) != nil
    }

    @MainActor
    private func handleEmptyListHorizontalScroll(_ event: KeyEvent) -> Bool {
        guard event.key == .left || event.key == .right, event.shift, horizontalScroll?.scrollsForUser == true else {
            return false
        }
        _ = stepColumnsSideways(event)
        return true
    }

    @MainActor
    package func handleKeyEvent(_ event: KeyEvent) -> Bool {
        // A table's columns, picked from the keyboard: the chord that picks
        // one, and while one is picked the keys that move, resize and hide it.
        // Handled even on an empty table so column customization and horizontal
        // scrolling still work with zero rows.
        if let handled = handleColumnKey(event) {
            return handled
        }

        if itemCount == 0 {
            return handleEmptyListHorizontalScroll(event)
        }

        // The row menu, on the cursor row — Shift+F10 or the Menu key, the
        // binding `.contextMenu` uses for a focused view, and the keyboard's
        // only way to a menu a right-click opens. None from no row
        // (``cursorIsUnplaced``), nor with a row in hand, when the cursor row
        // is its neighbour: taken, and nothing opens.
        if event.opensContextMenu, !event.ctrl, !event.alt, let openContextMenu {
            return cursorIsUnplaced || isReordering || openContextMenu(false)
        }

        // Everything reordering claims — picking a row up, the keys a held row
        // answers, and the navigators during a mouse drag — ahead of the
        // selection keys and of the plain movement below, both of which would
        // otherwise move the cursor out from under the gesture.
        if let handled = handleReorderKey(event) {
            return handled
        }

        // The Table sort chords, ahead of the selection branch below — which a
        // single-selection table never enters — and ahead of the plain movement
        // keys, which have no use for them.
        if let handled = handleSortKey(event) {
            return handled
        }

        // The swipe keys, on a cursor row with actions at that edge — ahead of
        // the multi-selection keys, where Shift on an arrow would otherwise
        // extend. A row with none lets the key fall through.
        if let handled = handleSwipeKey(event) {
            return handled
        }

        // Multi-selection lists understand the macOS selection keys (range
        // extension, select-all, deselect-all). Consulted first so an extending
        // movement key doesn't fall into the plain-movement cases below;
        // `nil` means "not a selection concern — handle normally".
        if selectionMode == .multi, let handled = handleMultiSelectionKey(event) {
            return handled
        }

        // A chord the keys above could not carry out, and any key while a row
        // is in hand, go no further: the keys below are the cursor row's.
        if let answer = answerAheadOfCursorRowKeys(event) { return answer }

        // The plain cursor keys, in their own function: not a tidying split but
        // the one this file can afford, since the six of them are half this
        // switch's branches and none of them consults anything the branches
        // below do.
        let cursor = cursorBeforeKey
        if let handled = handleCursorMovementKey(event) {
            followCursor(from: cursor)
            return handled
        }

        switch event.key {
        case .enter, .space:
            handleSelectionKey(event.key)
            return true

        // A tree's own keys, and the reason the row does not have to spend
        // Space or Return on disclosure: Right opens the focused branch. It
        // falls through on a leaf, on a node already open, and on a list that
        // is not a tree at all — the list has no other use for the key, so
        // nothing is taken away.
        //
        // Held with Option it carries that state down the WHOLE subtree, which
        // is the outline-view gesture people already know from the Finder: ⌥→
        // opens everything under the branch, ⌥← folds it all away again.
        //
        // A table whose columns do not fit scrolls sideways on whichever of
        // the two keys the rows had no use for, and on both with Shift, which
        // reaches a tree's too (decisions TABLE-HSCROLL). With Shift the key
        // is the table's at its edges as well: it is there for scrolling, and
        // one press too many would otherwise move the focus off the table.
        case .right, .left:
            if event.shift, horizontalScroll?.scrollsForUser == true {
                _ = stepColumnsSideways(event)
                return true
            }
            // Left out of a subtree moves the cursor to the parent.
            defer { followCursor(from: cursor) }
            return handleDisclosureKey(event) || stepColumnsSideways(event)

        case .delete, .backspace:
            return deleteFocusedRow()

        default:
            // Readline's ESC b / ESC f, which macOS Terminal and iTerm2's
            // default profile send for ⌥← and ⌥→.
            if let arrow = outlineArrowKey(for: event) {
                defer { followCursor(from: cursor) }
                return handleDisclosureKey(KeyEvent(key: arrow, alt: true))
            }
            // A typed character finds a row by its text (type select).
            return typeSelect(event)
        }
    }

    /// The answer to a key that stops short of the cursor row's keys, or `nil`
    /// for one they are to have.
    private func answerAheadOfCursorRowKeys(_ event: KeyEvent) -> Bool? {
        // A row shortcut the keys above could not carry out (⌃↓ on a row that
        // cannot move) goes no further: a chord is never the plain key, so it
        // does not move the cursor instead (MODKEY-1).
        if event.holdsCommandModifier, !isTreeChord(event) { return false }
        // A row in hand, or in a drag: the cursor row is then not the row held.
        if isReordering { return handleCursorRowKeyWhileReordering(event) }
        return nil
    }

    /// What a key that acts on the cursor row does while a row is in hand
    /// (⌃R, or a drag): it is taken, and does nothing.
    ///
    /// The cursor is then not on the row held. A move from the keyboard parks
    /// it beside the slot, so that an enclosing scroller follows the slot
    /// (``moveHeldRow(to:toward:)``), and that is a neighbour of the faint copy
    /// the list shows as in hand. Delete deleted that neighbour, and left the
    /// rows in hand numbered as before the delete, so Return then moved
    /// another row again; Space selected the neighbour, and a typed letter
    /// walked the cursor away from the slot with the row still held.
    ///
    /// Taken rather than passed on, as type select takes a letter that finds
    /// no row: a bare key must not reach a binding beyond the list while the
    /// list is in a mode of its own. Tab, Escape and every chord are not the
    /// cursor row's, and go on as they did; a table's sideways scroll, which
    /// is no row's either, still answers the arrows it shares with a tree.
    private func handleCursorRowKeyWhileReordering(_ event: KeyEvent) -> Bool {
        switch event.key {
        case .enter, .space, .delete, .backspace:
            return true
        case .left, .right:
            return stepColumnsSideways(event)
        default:
            return outlineArrowKey(for: event) != nil || (typeSelected.isEnabled && TypeSelectBuffer.takes(event))
        }
    }

    /// Up / Down / Home / End / PageUp / PageDown, the keys that move the cursor
    /// and nothing else. `nil` for anything they do not claim.
    private func handleCursorMovementKey(_ event: KeyEvent) -> Bool? {
        switch event.key {
        case .up:
            // From no row, Up comes in from below the list
            // (``enterFromOutside(movingDown:)``).
            if cursorIsUnplaced {
                enterFromOutside(movingDown: false)
                return true
            }
            // A plain Up moves one row and wraps; Shift jumps by the multiplier
            // and clamps at the top (an accelerated move, not a cycle). Within
            // a row taller than the list, a plain one is a line of it first
            // (``stepCursor(down:accelerated:)``).
            stepCursor(down: false, accelerated: event.shift)
            return true

        case .down:
            if cursorIsUnplaced {
                enterFromOutside(movingDown: true)
                return true
            }
            stepCursor(down: true, accelerated: event.shift)
            return true

        // The page keys glide the viewport under `scrollKeyboardAnimation(_:)`;
        // the cursor moves at once (`glidingPageKey`).
        case .home:
            glidingPageKey {
                if let row = firstLandableRow(orElse: 0) { focusedIndex = row }
                revealWithEdge(.top)
            }
            return true

        case .end:
            glidingPageKey {
                if let row = lastLandableRow(orElse: itemCount - 1) { focusedIndex = row }
                revealWithEdge(.bottom)
            }
            return true

        // The CURSOR moves by the rows on screen, which is what
        // `viewportHeight` already is — deliberately NOT `pageDistance`, whose
        // job is the SCROLL OFFSET's unit (lines under line granularity) and
        // whose walk starts at the viewport, not at the focused row. A cursor
        // page that overshoots is corrected by `ensureFocusedItemVisible`
        // anyway, so the staleness that forces `pageDistance` to recompute
        // does not bite here.
        //
        // In a scroll view's content as tall as its rows (SCROLL-FIT) — pulled
        // (`isScrollEnabled` off) or drawn whole (`maxOffset == 0`), where the
        // enclosing scroll view is what scrolls it — a page key that does not
        // move the cursor, on the first row or the last, is not taken, so it
        // pages that scroll view on (`FocusManager.scrollActiveSection(for:)`),
        // as it does over a focused button. Taken, it moved nothing, and text
        // below the list, or above it, that nothing focuses was out of the
        // keys' reach.
        //
        // A row taller than the list is paged through before the cursor
        // leaves it, and is where a page that would pass it stops
        // (`ItemListHandler+TallRow.swift`).
        case .pageUp:
            return scrollWithinTallCursorRow(by: -pageDistance)
                || pageKeyMovesCursor { glidingPageKey { pageCursor(by: -viewportHeight) } }

        case .pageDown:
            return scrollWithinTallCursorRow(by: pageDistance)
                || pageKeyMovesCursor { glidingPageKey { pageCursor(by: viewportHeight) } }

        default:
            return nil
        }
    }

    /// Runs a page key's `move`, and says whether the list takes the key (see
    /// the page keys above): always where it scrolls itself (`isScrollEnabled`
    /// and overflowing); where its scroll view scrolls it, when the cursor
    /// moved.
    private func pageKeyMovesCursor(_ move: () -> Void) -> Bool {
        let cursor = focusedIndex
        move()
        return (isScrollEnabled && maxOffset > 0) || focusedIndex != cursor
    }

    /// The ``Table`` sort chords. `nil` unless the view handed this handler an
    /// `onSort` — so a `List`, and a `Table` with no `sortOrder` binding, leave
    /// Ctrl-S and Ctrl-D to the app.
    ///
    /// Refused while a row is in hand, mouse or keyboard: a reorder holds
    /// ABSOLUTE indices, so re-sorting under it would land the row somewhere
    /// nobody pointed at.
    private func handleSortKey(_ event: KeyEvent) -> Bool? {
        guard let onSort, !isReordering,
            let action = shortcuts.action(for: event)?.action,
            action == .sortNextColumn || action == .sortPreviousColumn || action == .reverseSortOrder
        else { return nil }
        onSort(action)
        return true
    }

    /// Reveals the cursor row's swipe actions at the edge `event` names
    /// (``swipeEdge(for:)``), or `nil` where it names none or the row has no
    /// actions there. The cursor stays on the row while the actions hold the
    /// keyboard, as it does while the row's menu is up.
    private func handleSwipeKey(_ event: KeyEvent) -> Bool? {
        guard !isReordering, !cursorIsUnplaced, let edge = swipeEdge(for: event),
            swipeEdges[focusedIndex]?[edge] != nil
        else { return nil }
        revealedSwipe = (focusedIndex, edge)
        focusLeavesForRowMenu = true
        return true
    }

    /// The edge whose swipe actions `event` reveals, as the row shortcuts bind
    /// the swipe keys, or `nil`.
    package func swipeEdge(for event: KeyEvent) -> HorizontalEdge? {
        switch shortcuts.action(for: event)?.action {
        case .revealLeadingSwipeActions: .leading
        case .revealTrailingSwipeActions: .trailing
        default: nil
        }
    }

    /// The multi-selection keyboard model (macOS semantics, adapted to what
    /// terminals can deliver — see the type comment's key table). Returns
    /// `nil` when the event isn't a selection gesture, `false` when it is one
    /// but there's nothing to do (Escape out of extend mode MUST fall through,
    /// so a focused list never blocks page navigation).
    private func handleMultiSelectionKey(_ event: KeyEvent) -> Bool? {
        // A movement key extends while Shift is held OR extend mode is on;
        // any other movement falls to the plain-navigation handling, and so
        // does every one while rows are picked one by one
        // (``isPickingRows``), where a span would replace those picked.
        if isExtendingSelection || event.shift, !isPickingRows,
            let handled = handleExtensionMovement(event)
        {
            return handled
        }

        // Chord-bound operations go through the app-customisable table (see
        // `RowShortcuts`), captured at render because the environment is out of
        // reach by the time the key arrives.
        switch shortcuts.action(for: event)?.action {
        case .extendSelection:
            toggleExtendMode()
            return true

        case .selectAll:
            toggleSelectAll()
            isExtendingSelection = false
            return true

        case .deselectAll:
            deselectAll()
            return true

        case .pickUpRow, .placeRow, .cancelMove, .moveRowUp, .moveRowDown,
            .moveRowToTop, .moveRowToBottom, .moveRowPageUp, .moveRowPageDown,
            .sortNextColumn, .sortPreviousColumn, .reverseSortOrder, .customizeColumns, .revealLeadingSwipeActions,
            .revealTrailingSwipeActions, nil:
            // Not selection business — handled above, or not a chord at all.
            break
        }

        switch event.key {
        case .escape:
            return handleEscapeKey()

        default:
            return nil
        }
    }

    /// The movement keys while extending: each moves the cursor and selects
    /// the anchored span. `nil` for non-movement keys.
    private func handleExtensionMovement(_ event: KeyEvent) -> Bool? {
        switch event.key {
        case .up, .down:
            // Inside extend mode Shift keeps its accelerated meaning (the
            // multiplier); outside it Shift+arrow extends one row, exactly
            // like macOS.
            let step = (isExtendingSelection && event.shift) ? max(1, shiftStepMultiplier) : 1
            extendSelection(movingBy: event.key == .up ? -step : step)
            return true

        case .home:
            glidingPageKey { if let row = firstLandableRow(orElse: 0) { extendSelection(to: row) } }
            return true

        case .end:
            glidingPageKey { if let row = lastLandableRow(orElse: itemCount - 1) { extendSelection(to: row) } }
            return true

        case .pageUp:
            glidingPageKey { extendSelection(movingBy: -viewportHeight) }
            return true

        case .pageDown:
            glidingPageKey { extendSelection(movingBy: viewportHeight) }
            return true

        default:
            return nil
        }
    }

    /// `v`: enters or exits extend mode. Entering re-anchors at the cursor
    /// and selects it (a span of one) — the immediate highlight is the
    /// mode's feedback. Exiting keeps the selection made; the mode only
    /// changes what movement keys do.
    private func toggleExtendMode() {
        if isExtendingSelection {
            isExtendingSelection = false
        } else {
            isExtendingSelection = true
            selectionAnchor = focusedIndex
            applyAnchoredSpan()
        }
    }

    // Probe: `Tools/SwiftUIProbes/Escape in a focused list or field (HUNT-ESCAPE)/`.
    // Escape cleared a non-empty selection here until the owner's HE-LISTESC
    // (2026-12-05).
    /// Escape ends extend mode, TUI's own (``RowAction/extendSelection``).
    /// Otherwise it is NOT consumed, a selection or none: it falls through to
    /// what is around the list, a page's back, an `.onExitCommand` or a
    /// sheet's dismissal, as SwiftUI's `List` and `Table` let it go on macOS
    /// with rows selected (measured). To clear a selection, use ⌃⇧A, or ⌃A on
    /// a selection of every row.
    private func handleEscapeKey() -> Bool {
        guard isExtendingSelection else { return false }
        isExtendingSelection = false
        return true
    }
}

// MARK: - Navigation Helpers

extension ItemListHandler {
    /// Moves focus by the given delta, optionally wrapping around.
    ///
    /// - Parameters:
    ///   - delta: The number of items to move (negative = up, positive = down).
    ///   - wrap: Whether to wrap around at boundaries.
    func moveFocus(by delta: Int, wrap: Bool) {
        guard itemCount > 0, delta != 0 else { return }
        // The cursor moving is the user's: a programmatic glide stops where it
        // stands, a page key's lands, and the reveal below acts from there.
        interruptGlide()

        var newIndex = focusedIndex + delta

        // If selectableIndices is populated (or may be — see
        // `landingSetMayRestrict`), or a row has reported
        // `.selectionDisabled()`, or a row no frame has drawn may (a `List`'s,
        // asked as the walk reaches it), skip past whichever this lands on.
        if landingSetMayRestrict || !selectionDisabledRows.isEmpty || asksUndrawnRowsBeforeLanding {
            let step = delta > 0 ? 1 : -1
            var ask = LandingAsk()
            let maxAttempts = itemCount + 1
            var attempts = 0

            // Keep moving until we find a landable index or hit max attempts
            while attempts < maxAttempts {
                if wrap {
                    // Wrap around: -1 becomes last, count becomes 0
                    newIndex = ((newIndex % itemCount) + itemCount) % itemCount
                } else {
                    // If the jump overshoots a boundary (common for Page Up /
                    // Page Down within one page of the top/bottom), land on the
                    // nearest landable item AT that boundary rather than
                    // refusing to move. The previous `return` here made
                    // Page Up/Down "stop short" — it did nothing whenever the
                    // jump would pass the first/last item instead of clamping
                    // to it. A `.selectionDisabled()` row at the boundary is
                    // passed over like any other unlandable row; with none
                    // landable the cursor stays put.
                    if newIndex < 0 {
                        guard let row = firstLandableRow(orElse: 0, asking: &ask) else { return }
                        newIndex = row
                        break
                    }
                    if newIndex >= itemCount {
                        guard let row = lastLandableRow(orElse: itemCount - 1, asking: &ask) else { return }
                        newIndex = row
                        break
                    }
                }

                // Check if this index can be landed on, asking the row first
                // where no frame has drawn it (`LandingAsk`).
                if isLandable(newIndex, asking: &ask, step: step) {
                    break
                }

                newIndex += step
                attempts += 1
            }

            // If we couldn't find a landable index, don't move
            if attempts >= maxAttempts {
                return
            }
        } else {
            // Backward compatibility: all items are selectable
            if wrap {
                // Wrap around: -1 becomes last, count becomes 0
                newIndex = ((newIndex % itemCount) + itemCount) % itemCount
            } else {
                // Clamp to valid range
                newIndex = max(0, min(itemCount - 1, newIndex))
            }
        }

        focusedIndex = newIndex
        ensureFocusedItemVisible()
    }

    /// Whether `index` is a valid landing spot for the cursor: within
    /// ``ItemListHandler/selectableIndices`` when that whitelist is non-empty
    /// (the header/footer exclusion `List`'s `Section` path builds), AND not a
    /// row a `.selectionDisabled()` reported as it drew, this frame or an
    /// earlier one (see
    /// ``ItemListHandler/selectionDisabledRows``). Asks nothing: the cursor
    /// keys ask through ``isLandable(_:asking:step:)``, which asks a row no
    /// frame has drawn first. Consulted by the cursor's landing after a delete
    /// (``ItemListHandler/deleteFocusedRow()``), a click and type select.
    func isLandable(_ index: Int) -> Bool {
        isInLandingSet(index) && !selectionDisabledRows.contains(index)
    }

    /// Reveals the cursor that Home or End just put on the first or last row
    /// it can land on, with the rows beyond it to that edge of the list: the
    /// rows above the first landable row, or below the last, are rows the
    /// cursor cannot reach — a section's header, a row the selection cannot
    /// name, a tab view sidebar's header and footer — and Home and End go to
    /// the top and the bottom, as a macOS list's do. A control in such a row
    /// is drawn, and so a Tab stop, only while the row is in the window.
    ///
    /// The cursor still wins: rows past it taller than the window leave it
    /// revealed, not them.
    private func revealWithEdge(_ edge: VerticalEdge) {
        interruptGlide()
        scrollOffset = edge == .top ? 0 : settledMaxOffset
        scrollTopClipLines = 0
        ensureFocusedItemVisible()
    }

    /// The first row the cursor may land on (Home, and the Page clamp at the
    /// top): ``ItemListHandler/firstLandingRow(orElse:)`` walked forward past
    /// any `.selectionDisabled()` rows, as `moveFocus(by:wrap:)` walks past
    /// them. `nil` when no row from there on is landable, so the caller leaves
    /// the cursor where it is rather than parking it on a refused row.
    ///
    /// The walk runs only when a row has reported itself disabled, or a row
    /// no frame has drawn may have to be asked (a `List`'s: `LandingAsk`);
    /// otherwise this is exactly `firstLandingRow(orElse:)`, so the windowed
    /// path's unsettled answers are not settled by it.
    func firstLandableRow(orElse fallback: Int) -> Int? {
        var ask = LandingAsk()
        return firstLandableRow(orElse: fallback, asking: &ask)
    }

    /// The last row the cursor may land on (End, and the Page clamp at the
    /// bottom) — see ``firstLandableRow(orElse:)``, walked backward.
    func lastLandableRow(orElse fallback: Int) -> Int? {
        var ask = LandingAsk()
        return lastLandableRow(orElse: fallback, asking: &ask)
    }

    /// ``firstLandableRow(orElse:)`` for a key that has asked rows already.
    private func firstLandableRow(orElse fallback: Int, asking ask: inout LandingAsk) -> Int? {
        let first = firstLandingRow(orElse: fallback)
        guard !selectionDisabledRows.isEmpty || asksUndrawnRowsBeforeLanding else { return first }
        for row in max(0, first)..<max(max(0, first), itemCount) where isLandable(row, asking: &ask, step: 1) {
            return row
        }
        return nil
    }

    /// ``lastLandableRow(orElse:)`` for a key that has asked rows already.
    private func lastLandableRow(orElse fallback: Int, asking ask: inout LandingAsk) -> Int? {
        let last = lastLandingRow(orElse: fallback)
        guard !selectionDisabledRows.isEmpty || asksUndrawnRowsBeforeLanding else { return last }
        for row in stride(from: min(last, itemCount - 1), through: 0, by: -1)
        where isLandable(row, asking: &ask, step: -1) {
            return row
        }
        return nil
    }

    /// The extent that `ScrollableOffsetState` measures
    /// against. For ``ItemListHandler`` that is everything
    /// DRAWABLE, in rows: ``itemCount``, plus the row a
    /// hovering drag borrows so a drop can reach past the last
    /// one. (The indicators deliberately do not follow it —
    /// see ``hasContentBelow`` immediately below.)
    ///
    /// (``scroll(by:)`` and ``clampScrollOffset()`` are
    /// supplied by the `ScrollableOffsetState` extension
    /// using this extent. Wheel-scroll routing is similarly
    /// handled by the protocol's ``handleWheelEvent(_:
    /// linesPerTick:)``. See the protocol comment for why
    /// these moved out of this class.)
    package var extent: Int { itemCount + dropSlotLines }

    /// The "▼ N more rows below" indicator's subject, which is ROWS THE USER
    /// CANNOT SEE — so it counts the data, never the line a hovering drag
    /// borrowed (``dropSlotLines``). That line is the landing slot, which is
    /// on screen and is not a row.
    ///
    /// The split is deliberate and is the whole shape of the feature: the
    /// SCROLL BOUNDS (``extent``, ``maxOffset``) describe everything drawable,
    /// so the viewport can reach the slot past the last row; the INDICATORS
    /// describe the data, so they never promise a row that isn't one. Deriving
    /// both from `extent` says "▼ 0 more rows below" at the bottom of a
    /// hovering list, and deriving both from `itemCount` puts the end out of
    /// reach again.
    /// One screenful of rows from where the viewport is NOW — recomputed per
    /// press rather than read from ``viewportHeight``.
    ///
    /// A list's visible row count is not a constant: it shrinks by a line for
    /// each "N more" indicator on screen, and an indicator appears the moment
    /// you leave an edge. `viewportHeight` is last render's answer, and the app
    /// drains a burst of auto-repeated keys before rendering again — so paging
    /// by it means a held Page Down measures the second jump with the first
    /// jump's viewport and steps over a row nobody saw. The walk below is
    /// bounded by one viewport, and only runs on a page key.
    ///
    /// Answers in ``scrollFine(by:)``'s unit for this granularity: LINES under
    /// `.line` (where the offset advances a line at a time and a row may
    /// straddle the edge), whole ROWS otherwise.
    ///
    /// **This is a third statement of the window rule**, after
    /// `_ListCore.resolveVisibleWindow` and `Table.reserveIndicatorLines`, and
    /// the three must agree — `PageDistanceTests` renders a real list and
    /// checks this against the rows actually drawn, at every offset, so a
    /// change to one of the others cannot quietly drift from this.
    package var pageDistance: Int {
        // No content height means the owner reserves indicator lines itself and
        // `viewportHeight` is the literal visible count (the handler's own unit
        // tests, and any caller following that contract).
        guard let contentHeight, contentHeight > 0 else { return max(1, viewportHeight) }
        // The landing slot is drawn among the rows and takes one of their
        // lines — the same subtraction `_ListCore` makes before its walk.
        var budget = contentHeight - dropSlotLines
        if alwaysReservesIndicatorLines {
            // Both lines, at every offset — nothing to discover.
            budget -= 2
        } else if reservesIndicatorLine {
            // A scrollbar spends a column, not a line, so it reserves nothing.
            // Otherwise: a line for "▲ N more" whenever anything is hidden
            // above…
            if drawnOffset > 0 || scrollTopClipLines > 0 { budget -= 1 }
            // …and one for "▼ N more" if the fill leaves rows over, resolved
            // the way the window walk resolves it — fill assuming none, then
            // look to see whether any remain.
            if drawnOffset + rowsFitting(in: budget) < itemCount { budget -= 1 }
        }
        budget = max(1, budget)
        return scrollStepUnit == .line ? budget : max(1, rowsFitting(in: budget))
    }

    /// How many whole rows fit in `lines`, starting at ``drawnOffset``.
    ///
    /// At least one: a row taller than the viewport still has to be pageable,
    /// or Page Down would sit on it forever. The top clip is not subtracted —
    /// a row-granularity step clears it (see ``scrollFine(by:)``), and under
    /// line granularity this result is not used as the distance.
    private func rowsFitting(in lines: Int) -> Int {
        guard let rowHeight else { return max(1, lines) }
        var used = 0
        var count = 0
        var index = drawnOffset
        while index < itemCount {
            let height = max(1, rowHeight(index))
            if used + height > lines, count > 0 { break }
            used += height
            count += 1
            index += 1
        }
        return count
    }

    var hasContentBelow: Bool { drawnOffset + viewportHeight < itemCount }

    var rowsBelow: Int { max(0, itemCount - (drawnOffset + viewportHeight)) }

    /// The offset the viewport was actually DRAWN from, which the indicators
    /// count from — `nil` until a frame publishes one, and then
    /// ``scrollOffset``.
    ///
    /// ``ScrollWindowOrigin/absorbing(offset:topClip:firstRowHeight:)`` draws a
    /// one-line-hidden offset from the line above instead, because announcing
    /// it would cost the very line it hides. That is a resolution, not a state
    /// change, so the two disagree — and the indicators must follow the
    /// drawing, exactly as the rows, the bands and the click mapping do.
    ///
    /// Normally the disagreement cannot be seen, because
    /// ``settleRestingOffset(overflowing:drawsTextIndicators:firstRowHeight:)``
    /// snaps a resting offset of 1 down to 0. It deliberately does not while a
    /// drop slot hovers — a viewport being steered is not resting — and there
    /// two frames drawing identical rows disagreed about how many were below,
    /// one of them by counting a row the user could plainly see.
    ///
    /// The indicators are not the only consumer: a PAGE is also measured from
    /// here, via `ScrollableOffsetState/pageDelta(_:)`, so that one Page Down
    /// from two identical-looking screens goes to the same place. Steps are
    /// not, and must not be — see that method.
    package var drawnOffset: Int {
        get { drawnWindowOffset ?? scrollOffset }
        set { drawnWindowOffset = newValue }
    }

    /// The rows on screen, and therefore DATA indices — `Table` subscripts
    /// `data` with them directly. The protocol's default bounds this by
    /// ``extent``, which while a drag hovers is one past the last row: that
    /// borrowed line is the landing slot, and there is nothing to subscript
    /// for it. (`List` never exposed this — it reads rows through a window it
    /// computed itself — so the trap only bites the `Table`.)
    package var visibleRange: Range<Int> {
        guard itemCount > 0 else { return 0..<0 }
        let start = max(0, min(scrollOffset, itemCount - 1))
        return start..<min(itemCount, start + max(0, viewportHeight))
    }

    /// The rows on screen as DRAWN — from ``drawnOffset``, the origin after
    /// the single-line absorb — where ``visibleRange`` reads the raw offset.
    /// The doctrine is +Resting's: everything derived from the offset picks a
    /// side, and *the indicators count from `drawnOffset`*; the two differ
    /// only at offset 1 under text indicators, which survives to render
    /// exactly while steering.
    package var drawnVisibleRange: Range<Int> {
        guard itemCount > 0 else { return 0..<0 }
        let start = max(0, min(drawnOffset, itemCount - 1))
        return start..<min(itemCount, start + max(0, viewportHeight))
    }

    /// The wheel/arrow step (`ScrollableOffsetState` requirement). Under
    /// line steps (``ScrollStepUnit/line``) with multi-line rows, each step moves one
    /// terminal LINE: the top clip advances within the top row and rolls into
    /// ``scrollOffset`` at row boundaries, so a five-line row scrolls in five
    /// smooth steps instead of one jump. Row granularity — or uniform
    /// single-line rows, where the two coincide — keeps the protocol's
    /// row-stepping default. Only the touched rows' heights are queried, so
    /// the cost is O(delta), independent of list size.
    @discardableResult
    package func scrollFine(by delta: Int) -> Bool {
        guard scrollStepUnit == .line, let rowHeight else {
            let before = (scrollOffset, scrollTopClipLines)
            // Row granularity is a promise about this gesture: a step lands on
            // a row boundary. It is the ONLY place that promise is kept — a
            // reveal or a centred anchor may well have left the viewport
            // mid-row, and snapping here is what returns it to the lattice
            // without forbidding those positions in the first place.
            scrollTopClipLines = 0
            scroll(by: delta)
            return (scrollOffset, scrollTopClipLines) != before
        }
        guard delta != 0, viewportHeight > 0, maxOffset > 0 else { return false }
        var moved = false
        var remaining = delta
        while remaining > 0 {  // Scrolling down.
            // maxOffset is recomputed per step: far from the tail it
            // short-circuits to a cheap floor (an UNDER-estimate — stopping
            // there would strand the scroll short of the true bottom), and
            // only within reach of the tail does it do the exact walk.
            let bottom = maxOffset
            if scrollOffset >= bottom {
                // The bottom: the last row-aligned top; no clip past it.
                scrollTopClipLines = 0
                break
            }
            // Under a row taller than the rows' lines the row-aligned bottom
            // is past that row, with every line of it gone: the steps ran
            // its last lines up the screen to blank ones, where the settle
            // put them back, round and round. Its end is its last lines over
            // the rows after it, which is where the settle rests the
            // viewport (``lineBottomRest()``), so the steps stop there.
            if scrollOffset == bottom - 1, let rest = lineBottomRest(), rest.inTallRow,
                scrollTopClipLines >= rest.clip
            {
                scrollTopClipLines = rest.clip
                break
            }
            let topHeight = max(1, rowHeight(scrollOffset))
            if scrollTopClipLines + 1 < topHeight {
                scrollTopClipLines += 1
            } else {
                scrollOffset += 1
                scrollTopClipLines = 0
            }
            moved = true
            remaining -= 1
        }
        while remaining < 0 {  // Scrolling up.
            if scrollTopClipLines > 0 {
                scrollTopClipLines -= 1
            } else if scrollOffset > 0 {
                scrollOffset -= 1
                scrollTopClipLines = max(0, max(1, rowHeight(scrollOffset)) - 1)
            } else {
                break
            }
            moved = true
            remaining += 1
        }
        return moved
    }

    /// The step a user scroll of `delta` takes under the scroll target
    /// behaviour (`ScrollableOffsetState` requirement): a page under
    /// `.paging`, measured from what is drawn as Page Down's is; under
    /// `.viewAligned`, as many rows as its limit allows — a step is already
    /// rows there (``scrollFine(by:)``); and `delta` otherwise, a behaviour of
    /// the app's own included (``ListScrollTargeting``).
    package func userScrollStep(_ delta: Int) -> Int {
        guard delta != 0 else { return 0 }
        if scrollTargeting.pages {
            return pageDelta(delta > 0 ? pageDistance : -pageDistance)
        }
        guard scrollTargeting.unit == .row else { return delta }
        var limit = scrollTargeting.rowLimit
        if scrollTargeting.limitsToScreenful { limit = min(limit ?? .max, pageDistance) }
        guard let limit else { return delta }
        return delta.signum() * min(abs(delta), max(1, limit))
    }

    /// Settles a released scrollbar thumb or page track
    /// (`ScrollableOffsetState` requirement): under whole-row steps the top
    /// row is shown whole, as a step would leave it.
    package func settleUserScroll() {
        guard scrollTargeting.unit == .row, scrollTopClipLines > 0 else { return }
        scrollTopClipLines = 0
    }

    /// An absolute jump lands row-aligned (`ScrollableOffsetState`
    /// requirement — its doc promises a sub-row-unit conformer discards the
    /// clip too). Without this override a generic caller's Home — the focus
    /// system's section scroll, a mid-drag navigator — jumped the OFFSET to 0
    /// but left ``scrollTopClipLines`` where the wheel had put it, showing
    /// row 0 with its first lines still scrolled off at the very top.
    package func scrollToOffset(_ offset: Int) {
        scrollOffset = max(0, min(resolvedMaxOffset(reaching: offset), offset))
        scrollTopClipLines = 0
    }

    /// Clamps ``scrollTopClipLines`` to its valid range for the current rows:
    /// zero at the bottom (``maxOffset``), and always inside the top row's
    /// height. Called alongside `ScrollableOffsetState/clampScrollOffset()`
    /// on the render pass.
    ///
    /// Deliberately NOT conditioned on ``scrollStepUnit``. The step unit is
    /// how far one scroll STEP moves — see ``scrollFine(by:)``, which is where
    /// row granularity re-aligns to a row boundary. It is not a constraint on
    /// where the viewport may sit, and zeroing the clip here made it one:
    /// every position a reveal or an anchor computed was quantised to the
    /// lattice of row-height prefix sums, which with variable row heights
    /// almost never contains the line a centred row needs.
    func clampTopClip() {
        guard scrollTopClipLines > 0 else { return }
        guard let rowHeight else {
            scrollTopClipLines = 0
            return
        }
        if scrollOffset >= maxOffset {
            scrollTopClipLines = 0
            return
        }
        scrollTopClipLines = min(scrollTopClipLines, max(0, max(1, rowHeight(scrollOffset)) - 1))
    }

    /// Adjusts scroll offset to keep the focused item visible.
    ///
    /// When ``contentHeight`` is set the scroll-down target reserves
    /// a line for the scroll indicators that will be present, so the
    /// focused row never ends up hidden behind a "N more below"
    /// indicator at the top→middle transition. ``clampScrollOffset()``
    /// then snaps the offset back to the true bottom near the end,
    /// where only one indicator shows and one extra row fits.
    ///
    /// With ``contentHeight`` `nil` the original literal-viewport
    /// arithmetic is used (the caller has already reserved indicator
    /// space, and the handler's unit tests rely on this form).
    func ensureFocusedItemVisible() {
        // A reveal positions the viewport precisely on a row; an overscroll
        // excursion left under it would offset the very row it just aimed at.
        // Moving the cursor is also the clearest statement that the user is done
        // pushing past the edge.
        clearOverscroll()
        guard let contentHeight else {
            ensureFocusedItemVisibleLegacy()
            return
        }
        guard contentHeight > 0 else { return }

        // Centring a list whose row heights are known — which is every `List`,
        // single-line rows included, plus a `Table` whose columns wrap: hold a
        // specific LINE of the focused row at the viewport centre with sub-row
        // precision, rather than the whole-row margin below (which drifts as
        // neighbouring row heights vary). A uniform `Table` passes no
        // `rowHeight` and takes the margin instead.
        if let anchor = followMargin.centeredAnchor, rowHeight != nil {
            anchorFocusedRow(anchor: anchor)
            return
        }

        // Scroll up: the focused row (plus any follow margin) becomes the
        // first visible content. When it isn't the very first item an
        // "above" indicator appears, but the focused row is still shown
        // (just below the indicator), so it stays visible. A focused
        // row must be FULLY visible, so any line-granularity top clip
        // on it is cleared too.
        let marginAbove = followMarginRows(from: focusedIndex, step: -1)
        if revealBelowPinnedHeader(from: max(0, focusedIndex - marginAbove)) {
            // Settled against the header pinned over the rows.
        } else if focusedIndex - marginAbove < scrollOffset {
            scrollOffset = max(0, focusedIndex - marginAbove)
            scrollTopClipLines = 0
        } else if focusedIndex == scrollOffset, scrollTopClipLines > 0, !cursorRowIsTallerThanTheRows {
            // But not on a row taller than the rows' lines, which no position
            // shows whole: the clip is where its reader has scrolled to in
            // it, and clearing it threw them back to its first line at every
            // key that reveals the cursor.
            scrollTopClipLines = 0
        }

        // Scroll down: keep the focused row within the visible rows.
        // `rowLineBudget` is how many of those lines rows actually get once the
        // "N more" indicators have taken theirs; clampScrollOffset() pulls the
        // offset back to the true bottom near the end.
        if let rowHeight, focusedIndex < itemCount {
            // Multi-line rows: pull the top down only as far as needed for the
            // focused row (plus as much of the follow margin below it as the
            // area allows) to fit as the last visible content, accumulating
            // heights. The top row's height counts net of any line-granularity
            // clip. A scrollbar reserves no indicator lines, so it gets the
            // full area.
            let budget = rowLineBudget
            var used = rowHeight(focusedIndex)
            var tail = focusedIndex
            let marginTail = min(
                itemCount - 1, focusedIndex + followMarginRows(from: focusedIndex, step: 1))
            while tail < marginTail, used + rowHeight(tail + 1) <= budget {
                used += rowHeight(tail + 1)
                tail += 1
            }
            // Land the LAST row this reveal must show flush against the bottom
            // edge, rather than scrolling the least that fits it. Scrolling the
            // least leaves the leftover lines below the row — and the renderer
            // fills them from the row AFTER it, so arrowing onto a row revealed
            // that row *and a slice of the next one*. Walking up from the tail
            // instead spends the slack above, where it hides content the user
            // has already passed.
            var top = tail
            let tailHeight = rowHeight(tail)
            var covered = tailHeight
            while covered < budget, top > 0 {
                covered += rowHeight(top - 1)
                top -= 1
            }
            // Whatever overshoots the budget is clipped off the TOP row, which
            // is what lands `tail` exactly flush against the bottom edge.
            //
            // Dropping the top row whole instead — which row granularity used
            // to do, having no sub-row position to clip with — leaves those
            // lines as slack at the BOTTOM, and the renderer fills slack from
            // the row after `tail`. So the reveal showed a row the follow
            // margin never asked for: with a margin of 1, arrowing onto row 19
            // revealed 21. Granularity sizes a scroll step; it does not get to
            // round off a reveal.
            // The clip spends only the lines the rows ABOVE `tail` contributed
            // — never `tail`'s own. NOT a redundant bound: when `tail` is
            // taller than the whole budget the walk-up above never ran, so
            // `covered - budget` is a slice of `tail` ITSELF, and taking it hid
            // the HEAD of the very row this reveal was called to show — row 0
            // on Home included, where there is nothing above it to have
            // scrolled past, and where the scroll-up branch had just cleared
            // the clip for exactly that reason. A row that cannot fit is shown
            // from its first line, which is also the only position row
            // granularity can hold: `scrollFine` zeroes the clip, so a
            // tail-flush position there is unreachable as well as unwanted.
            let clip = max(0, min(covered - budget, covered - tailHeight))
            // Only ever scroll DOWN here — the scroll-up branch above owns the
            // other direction, and re-deciding it would fight a user who has
            // scrolled away and is arrowing back.
            if top > scrollOffset || (top == scrollOffset && clip > scrollTopClipLines) {
                scrollOffset = top
                scrollTopClipLines = clip
            }
        } else {
            let safeRows =
                (!reservesIndicatorLine || itemCount <= contentHeight)
                ? contentHeight
                : max(1, contentHeight - 2)
            let tail = min(
                itemCount - 1, focusedIndex + followMarginRows(from: focusedIndex, step: 1))
            if tail >= scrollOffset + safeRows {
                // Keep the margin rows below the cursor visible too — but the
                // cursor itself always wins over its margin.
                scrollOffset = min(focusedIndex, tail - safeRows + 1)
                scrollTopClipLines = 0
            }
        }

        clampScrollOffset()
        clampTopClip()
    }

    /// Scrolls up, where it must, so the row at `first` — the focused row, or
    /// the top of the follow margin above it, or a `scrollTo`'s row
    /// (``scroll(toRow:anchor:)``) — sits BELOW the section header
    /// pinned over the top of a `List`'s rows (``pinnedSectionHeader``): the
    /// header covers as many lines as it is tall, and a cursor under it is one
    /// nobody can see.
    ///
    /// Walks up from `first` through the rows the header will cover, until
    /// they make its height or the walk reaches the header itself — which is
    /// then the first row, drawn where it is with nothing pinned. Whatever the
    /// walk overshoots by is clipped off the top row, as the reveal below
    /// clips, so `first` lands on the line under the header exactly.
    ///
    /// Where `first` is already in the window, the header that covers it is
    /// the one pinned over the window AS IT STANDS — an earlier section's, and
    /// perhaps a taller one, while the window still opens in that section — so
    /// that is the header it must clear; the walk then settles the window in
    /// `first`'s own section, under `first`'s own header, which may scroll DOWN
    /// to it.
    ///
    /// - Returns: `false` where no header covers `first`, leaving the plain
    ///   reveal to it; `true` where this settled the top, scrolling or not.
    @discardableResult
    func revealBelowPinnedHeader(from first: Int) -> Bool {
        guard let rowHeight, let pinnedOver = pinnedSectionHeader else { return false }
        if first >= scrollOffset {
            guard let covering = pinnedOver(scrollOffset) else { return false }
            // Far enough down already: the header covers only rows above it.
            var linesAbove = -scrollTopClipLines
            for index in scrollOffset..<first {
                linesAbove += rowHeight(index)
                if linesAbove >= covering.height { return true }
            }
        }
        guard let pin = pinnedOver(first), pin.index < first else {
            // Nothing pins over `first` itself — a header, or a row above every
            // section — so with it at the top nothing covers it.
            guard first >= scrollOffset else { return false }
            scrollOffset = first
            scrollTopClipLines = 0
            return true
        }
        var top = first
        var covered = 0
        while top > pin.index, covered < pin.height {
            covered += max(1, rowHeight(top - 1))
            top -= 1
        }
        scrollOffset = top
        scrollTopClipLines = top == pin.index ? 0 : covered - pin.height
        return true
    }

    /// How many of ``contentHeight``'s lines the ROWS actually get — the area
    /// minus whatever the "▲/▼ N more" indicators take.
    ///
    /// The reveal has to reason in these, not in the whole content height, or it
    /// counts lines the renderer has already spent on chrome: a `Table` showing
    /// both indicators gives its rows two fewer lines than the reveal assumed,
    /// so the reveal placed the top a row too high and the renderer filled the
    /// difference from below — the row after the one being revealed.
    ///
    /// A scrollbar is not an indicator: it takes a *column*, so it costs rows no
    /// lines. Both ends are assumed to need one while scrolling, which is what
    /// makes this a bound rather than an exact count: at the very top or bottom
    /// one of them is absent, and `clampScrollOffset()` reclaims that line.
    var rowLineBudget: Int {
        guard let contentHeight else { return 1 }
        let indicators = drawsScrollIndicators ? 2 : 0
        return max(1, contentHeight - indicators)
    }

    /// Positions the viewport so a chosen LINE of the focused row lands on the
    /// viewport's centre line — sub-row precise via ``scrollTopClipLines``, so a
    /// tall multi-line row centres stably instead of the whole-row margin
    /// jumping as neighbouring heights vary. Walks UP from ``focusedIndex`` only,
    /// accumulating real row heights until it has covered the lines that must
    /// sit above the anchor, so it is O(viewport) whatever the list size. Near
    /// the top the row still rests against the edge; near the bottom
    /// ``clampScrollOffset()`` pulls it back.
    ///
    /// Line-precise under BOTH granularities. Arrow keys move the selection, so
    /// the anchor runs identically either way, and the row they land on is the
    /// same row — quantising the resulting viewport to a row boundary under
    /// whole-row steps (``ScrollStepUnit/row``) only moved the row off the centre it had just
    /// been given, by a different amount for each neighbourhood of row heights.
    /// Granularity is the size of a scroll STEP; see ``scrollFine(by:)``.
    private func anchorFocusedRow(anchor: ScrollFollowMargin.RowAnchor) {
        guard let rowHeight, let contentHeight, contentHeight > 0,
            focusedIndex >= 0, focusedIndex < itemCount
        else { return }

        let focusedHeight = max(1, rowHeight(focusedIndex))
        // How many content lines must sit above the focused row's FIRST line.
        //
        // `.center` centres the ROW, not a line within it. It must NOT be
        // computed as (viewport centre line) − (row centre line): that floors
        // twice, and the two roundings disagree by one whenever the viewport
        // height and the row height are BOTH even — placing the row a line above
        // centre and leaving half a row visible at each edge instead of whole
        // rows. A 6-line viewport of 2-line rows (the Multi-line Cells demo) is
        // exactly that case. One subtraction, floored once, is correct for every
        // parity; where the row cannot be exactly centred (even row in an even
        // viewport has no single middle line) it sits the half-line HIGH, which
        // keeps whole rows at both edges.
        //
        // Measured in the lines the ROWS get, not the whole content area: the
        // "N more" indicators own the rest, and counting them centred the row
        // against a taller area than it lives in — one line low for every
        // indicator drawn above it.
        let area = rowLineBudget
        var linesAbove: Int
        switch anchor {
        case .top:
            linesAbove = (area - 1) / 2
        case .center:
            linesAbove = (area - focusedHeight) / 2
        case .line(let index):
            linesAbove = (area - 1) / 2 - max(0, min(focusedHeight - 1, index))
        }

        place(row: focusedIndex, linesAbove: linesAbove, rowHeight: rowHeight)
        // A centre too near the top for the header pinned there — a short
        // viewport, a tall header — would leave the cursor under it.
        revealBelowPinnedHeader(from: focusedIndex)

        clampScrollOffset()
        clampTopClip()
    }

    /// Scrolls so `linesAbove` content lines sit above the first line of the
    /// row at `index`: with none or fewer, the row's own first lines are
    /// clipped off the top; otherwise the walk goes up through whole rows until
    /// the lines are covered, and clips its overshoot off the top row, so the
    /// row lands on the exact line asked for. With too few rows above it, the
    /// row rests against the top. Unclamped.
    func place(row index: Int, linesAbove: Int, rowHeight: (Int) -> Int) {
        if linesAbove <= 0 {
            scrollOffset = index
            scrollTopClipLines = -linesAbove
            return
        }
        var top = index
        var covered = 0
        while top > 0, covered < linesAbove {
            covered += max(1, rowHeight(top - 1))
            top -= 1
        }
        // No granularity test: the row a centred anchor puts under the cursor
        // is the same row either way, and rounding it to a row boundary — which
        // is what the clip-zeroing forced — is what made `.row` drift by a line
        // or three from row to row while `.line` sat still.
        scrollOffset = top
        scrollTopClipLines = max(0, covered - linesAbove)
    }

    /// The number of rows of context the follow margin keeps visible beyond
    /// the cursor in one direction (`step` −1 above / +1 below) — see
    /// ``followMargin``.
    ///
    /// A `.steps` margin is expressed in whatever this scrollable moves by, so
    /// under whole-row steps (``ScrollStepUnit/row``) a step IS a row and counts directly.
    /// Under line granularity — and for `.fraction` / `.centered`, which are
    /// line-space by definition — it resolves to terminal lines and converts by
    /// walking real row heights outward from `index` (1:1 when rows are
    /// single-line). Clamped so the cursor can always rest strictly inside the
    /// visible area.
    private func followMarginRows(from index: Int, step: Int) -> Int {
        guard let contentHeight, contentHeight > 1 else { return 0 }
        switch followMargin.value {
        case .steps(let count) where scrollStepUnit == .row:
            return min(max(0, count), max(0, (contentHeight - 1) / 2))
        case .steps, .fraction, .centered:
            let lines = followMargin.resolvedLines(viewportLines: contentHeight)
            guard lines > 0 else { return 0 }
            guard let rowHeight else { return lines }
            var rows = 0
            var used = 0
            var i = index + step
            while i >= 0, i < itemCount, used < lines {
                used += max(1, rowHeight(i))
                rows += 1
                i += step
            }
            return rows
        }
    }

    /// The pre-dynamic-indicator scroll-into-view arithmetic, kept
    /// for callers (and tests) that set ``viewportHeight`` to the
    /// literal visible-row count and do their own indicator
    /// reservation.
    private func ensureFocusedItemVisibleLegacy() {
        guard viewportHeight > 0 else { return }

        // If focused item is above the viewport, scroll up
        if focusedIndex < scrollOffset {
            scrollOffset = focusedIndex
        }

        // If focused item is below the viewport, scroll down
        if focusedIndex >= scrollOffset + viewportHeight {
            scrollOffset = focusedIndex - viewportHeight + 1
        }

        // Clamp scroll offset to valid range
        let maxOffset = max(0, itemCount - viewportHeight)
        scrollOffset = max(0, min(maxOffset, scrollOffset))
    }
}

// (``hasContentAbove``, ``rowsAbove``, ``scroll(by:)``,
//  ``clampScrollOffset()`` and the wheel routing are provided by the
//  `ScrollableOffsetState` extension and read the ``extent`` defined
//  above. What this class answers for itself splits two ways, and the
//  split decides who sees the answer: ``maxOffset`` and
//  ``scrollFine(by:)`` are protocol REQUIREMENTS, so every caller
//  dispatches to these versions, while ``hasContentBelow``,
//  ``rowsBelow`` and ``visibleRange`` exist only in that extension and
//  are merely SHADOWED here — a caller holding
//  `any ScrollableOffsetState` still gets the extension's arithmetic.
//  That used to be load-bearing by accident: the drag auto-scroller's
//  `canForward` read ``hasContentBelow`` through the existential and so
//  got the arithmetic, which happens to be what a drag wants because it
//  counts the borrowed drop slot — and which also carried the mixed-unit
//  subtraction, so the drag could not reach a straddling last row. It
//  asks `ScrollableOffsetState/canScrollForward` now, which goes
//  through the ``resolvedMaxOffset(reaching:)`` REQUIREMENT and reaches
//  this class. Nothing outside this file depends on the shadowing any
//  more, which is what makes promoting one of the three to a requirement
//  a decision rather than a silent behaviour change. Each says at its
//  own declaration why it differs. The list-specific arithmetic lives in
//  ``ensureFocusedItemVisible()``.)

// MARK: - The contextual menu's key

extension ItemListHandler: ContextMenuFocusHandler {
    package var hasContextMenu: Bool { !cursorIsUnplaced && !isReordering && openContextMenu?(true) == true }
}
