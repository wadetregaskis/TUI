//  🖥️ TUI — A Terminal UI framework for Swift
//  FocusManagerScrollKeys.swift
//
//  Page Up, Page Down, Home and End that the focused control did not take:
//  the active section's one scroll container moves by them, and by ⇧← and ⇧→.
//
//  Created by Wade Tregaskis
//  License: MIT

extension FocusManager {
    /// Scrolls the active section's enclosing scroll container for a
    /// page/home/end key the focused element didn't consume.
    ///
    /// Scrolls the viewport directly through `ScrollableOffsetState` (so it
    /// never disturbs a list's selection — it is a viewport move, not a focus
    /// move), and only when the active section has exactly one scroller that can
    /// currently move. That one-scroller guard keeps it unambiguous (the common
    /// "a single ScrollView/List wraps the page" case) and avoids scrolling the
    /// wrong container when several are on screen.
    ///
    /// - Returns: `true` if a scroll container was moved.
    ///
    /// Not private: a Home/End that runs out of laid-out rows sends the
    /// container to the same end, from `FocusManagerSubtreeJump.swift`.
    func scrollActiveSection(for key: Key) -> Bool {
        guard let scroller = pagingKeysScroller else { return false }

        // These are USER scrolls, so they go through the user entry points —
        // raw `scroll(by:)`/`scrollOffset` writes bypassed the shadow anchor
        // and the sub-row clip: a bound anchor stayed engaged (snapping the
        // viewport straight back on the next frame, so PageDown appeared
        // dead), Home left a wheel's partial top clip in place, and End
        // neither engaged bottom-follow nor set a ScrollView's tail seek —
        // all of which the scroller's OWN key handler gets right.
        // The one definition of a page, in the scroller's own stepping unit.
        let page = scroller.pageDistance
        // The offset before, so the caller can be told whether anything
        // actually moved. "A scroller exists" is not movement, and a jump that
        // resumes itself while the container is still travelling needs to know
        // the difference — see `moveFocus(inSubtreeAt:jump:)`.
        let before = scroller.scrollOffset
        switch key {
        // A page moves the PICTURE by a page — `pageDelta(_:)` re-bases it on
        // the offset the rows were drawn from, which near the top edge is not
        // always `scrollOffset`. Home/End below name absolute positions and so
        // need no re-basing; a single step must never be re-based at all (see
        // `ScrollableOffsetState.pageDelta(_:)`).
        case .pageUp: scroller.userScrollFine(by: scroller.pageDelta(-page))
        case .pageDown: scroller.userScrollFine(by: scroller.pageDelta(page))
        case .home: scroller.userScrollToTop()
        case .end: scroller.userScrollToBottom()
        default: return false
        }
        guard scroller.scrollOffset != before else { return false }
        invalidateScrolledRender(of: scroller)
        return true
    }

    /// Whether the paging keys the focused control lets go scroll something
    /// now, for the list F1 shows.
    package var scrollsWithPagingKeys: Bool { pagingKeysScroller != nil }

    /// The one scroll container of the active section that can move, other
    /// than the focused control: what ``scrollActiveSection(for:)`` scrolls.
    private var pagingKeysScroller: (any ScrollableOffsetState)? {
        guard let section = activeSection else { return nil }
        let focusedID = currentFocused?.focusID
        let scrollers = section.focusables.compactMap { focusable -> (any ScrollableOffsetState)? in
            guard focusable.focusID != focusedID,
                let scroller = focusable as? any ScrollableOffsetState,
                // A gesture, so `.scrollDisabled` applies — the scroller's own
                // key handler already declines these keys under it, and this
                // fallback must not scroll it from the outside instead.
                scroller.isScrollEnabled,
                scroller.maxOffset > 0
            else { return nil }
            return scroller
        }
        return scrollers.count == 1 ? scrollers[0] : nil
    }

    /// Scrolls the active section's enclosing scroll view sideways for a ⇧→
    /// or ⇧← the focused element didn't consume, by what the keys scroll one
    /// that has the focus. The plain arrows still move the focus.
    ///
    /// As for the paging keys, only where the section has exactly one scroll
    /// view that can move that way, other than the focused control. There the
    /// keys are the scroll view's at its edges too: one press too many would
    /// otherwise move the focus.
    ///
    /// - Returns: Whether there is such a scroll view.
    func scrollActiveSectionSideways(for event: KeyEvent) -> Bool {
        guard event.shift, event.key == .left || event.key == .right, !event.holdsCommandModifier,
            let scroller = sidewaysKeysScroller
        else { return false }
        if scroller.handleKeyEvent(event) { invalidateScrolledRender(of: scroller) }
        return true
    }

    /// Whether ⇧→ and ⇧←, let go by the focused control, scroll something now,
    /// for the list F1 shows.
    package var scrollsWithSidewaysKeys: Bool { sidewaysKeysScroller != nil }

    /// The one scroll view of the active section that can move sideways, other
    /// than the focused control.
    private var sidewaysKeysScroller: ScrollViewHandler? {
        guard let section = activeSection else { return nil }
        let focusedID = currentFocused?.focusID
        let scrollers = section.focusables.compactMap { $0 as? ScrollViewHandler }
            .filter { $0.focusID != focusedID && $0.isScrollEnabled && $0.horizontal.maxOffset > 0 }
        return scrollers.count == 1 ? scrollers[0] : nil
    }

    /// Scrolls the page sideways with a ⇧→ or ⇧← that `focused` leaves to it
    /// before using the key itself
    /// (``CommandChordScreening/leavesSidewaysScrolling(_:)``): a tree, which
    /// keeps the arrows on every row so that they don't leave it.
    @MainActor
    func scrollsPageFirst(
        _ event: KeyEvent, _ focused: any Focusable, _ appShortcutClaims: ((KeyEvent) -> Bool)?
    ) -> Bool {
        (focused as? any CommandChordScreening)?.leavesSidewaysScrolling(event) == true
            && appShortcutClaims?(event) != true && scrollActiveSectionSideways(for: event)
    }

    // FORM-WINDOW-2.
    /// Drops the cached pictures of the scroll container a key not its own
    /// has just scrolled: its own buffers and those containing it, its sizes
    /// kept, as the wheel's report drops them (`HandlerDrawing.changed()`).
    ///
    /// Its position is a property of the handler its `@State` holds, so the
    /// move is no `@State` write and the render cache hears nothing; and the
    /// container is not focused here, so a view around it — a `ForEach` row,
    /// an `.equatable()` view, a view of the app's own whose inputs did not
    /// change — was served from its memo as stored. Page Down with nothing
    /// focused moved a grouped `Form` that is its own scroll view, inside a
    /// view of the app's own, the first time, and then drew that page on
    /// every press after: its offset went on moving, out of
    /// sight. A control the focus stays in draws its own memo afresh, and
    /// the wheel reports its scroll view itself.
    private func invalidateScrolledRender(of scroller: any ScrollableOffsetState) {
        guard let focusID = (scroller as? any Focusable)?.focusID,
            let identity = renderedIdentity(ofFocusID: focusID)
        else { return }
        renderCacheHandle?.cache?.clearAffected(by: identity, keepingSizes: true, includingDescendants: false)
    }
}
