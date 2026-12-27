//  🖥️ TUI — A Terminal UI framework for Swift
//  ScrollViewReveal.swift
//
//  Reveal-on-focus for ``_ScrollViewCore``: when focus moves (or the focused
//  control consumes a key), snap the viewport so the focused control is
//  actually visible — accounting for the indicator rows that replace the
//  viewport's edge lines, and for Stage-6 sliced content whose regions are
//  band-local — on both axes of a view that scrolls both ways.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

extension _ScrollViewCore {

    /// "Follow the focused control" — snap the viewport back to the focused
    /// control when focus just moved (Tab / click / programmatic) or the
    /// focused control just consumed a key (it was poked via the keyboard
    /// while wheel-scrolled off-screen). Focus moves are detected by comparing
    /// `focusManager.currentFocusedID`, keyboard pokes by comparing
    /// `focusManager.focusedInteractionGeneration` (bumped inside
    /// `FocusManager.dispatchKeyEvent` when the focused handler consumes a
    /// key), each against the value seen at the previous render. Wheel
    /// scrolling changes neither, so peek mode (scroll the focused control
    /// off-screen, no snap-back) is preserved naturally.
    ///
    /// This is a render-pass-only side effect and is skipped while measuring:
    /// `renderToBuffer` runs several times per frame in measuring mode, and
    /// during those passes the inner controls do NOT emit their hit-test
    /// regions (they gate on `!isMeasuring`), so the focused control's region
    /// is absent. If the detection ran while measuring it would see "focus
    /// changed", update its bookkeeping WITHOUT being able to scroll, and the
    /// real render would then see no change and never snap — so a focused
    /// control below the fold (a Slider after some Buttons, say) would never
    /// scroll into view. Gating keeps the signal intact for the one render
    /// that can act on it.
    /// `suppressed` skips the snap itself while still updating the change-
    /// detection baselines: on a `scrollTo` frame the programmatic scroll
    /// must win over the reveal heuristic (the triggering Button both holds
    /// focus and just consumed a key — the classic snap conditions — and an
    /// un-suppressed snap would yank the viewport straight back to it), but
    /// the baselines must advance or the NEXT frame would fire the deferred
    /// snap and undo the scroll anyway.
    /// - Returns: Whether the snap MOVED the offset this frame — the caller
    ///   stamps the pursuit with the frame's final, settled offset via
    ///   ``settleRevealPursuit(armed:reportedAt:handler:context:)`` once coverage,
    ///   re-glue, and clamping have all had their say. Stamping here, with
    ///   the raw write, made the pursuit read its own clamped-next-frame
    ///   offset as a foreign scroll and cancel one hop in.
    @discardableResult
    func snapViewportToFocusedControl(
        handler: ScrollViewHandler,
        fullBuffer: FrameBuffer,
        viewportHeight: Int,
        regionOriginY: Int = 0,
        indicatorsActive: Bool = true,
        suppressed: Bool = false,
        context: RenderContext
    ) -> Bool {
        let stateStorage = context.stateStorage ?? StateStorage()
        let lastFocusedKey = StateStorage.StateKey(
            identity: context.identity,
            propertyIndex: StateIndex.lastFocusedID
        )
        let lastFocusedBox: StateBox<LastFocusedIDBox> = stateStorage.storage(
            for: lastFocusedKey, default: LastFocusedIDBox())

        let lastInteractionKey = StateStorage.StateKey(
            identity: context.identity,
            propertyIndex: StateIndex.lastInteractionGen
        )
        let lastInteractionBox: StateBox<LastInteractionGenBox> = stateStorage.storage(
            for: lastInteractionKey, default: LastInteractionGenBox())

        guard !context.isMeasuring else { return false }

        // No focus system → nothing to reveal-on-focus.
        guard let focusManager = context.environment.focusManager else { return false }
        // Usually "what has the focus", but a subtree may name its own target
        // instead — an open pop-up menu owns an ordinal rather than a focus id,
        // and its highlighted row still has to be scrolled into view.
        let currentFocusedID = context.environment.revealTargetID ?? focusManager.currentFocusedID
        let currentInteractionGen = focusManager.focusedInteractionGeneration

        // The third trigger: the viewport itself changed size. A terminal
        // resize (or a split-view divider moving, or a disclosure opening
        // above — hence GEOMETRY, not SIGWINCH) leaves `scrollOffset` a valid
        // number that now means something else, and the focused control can
        // end up off screen with nothing to bring it back.
        //
        // Deliberately the minimum deviation: the reveal already scrolls as
        // little as it can, and everything else about a resize keeps its
        // soft top-left pin. Content only moves when it must — and then only
        // as far as it must — rather than everything shifting to preserve a
        // proportional position that means little once the content re-flows
        // at a new width.
        let viewportKey = StateStorage.StateKey(
            identity: context.identity, propertyIndex: StateIndex.lastViewport)
        let lastViewportBox: StateBox<LastViewportBox> = stateStorage.storage(
            for: viewportKey, default: LastViewportBox())
        let viewport = (width: context.availableWidth, height: viewportHeight)
        // The first sighting is not a change: nothing was on screen to keep.
        let viewportJustChanged = lastViewportBox.value.value.map { $0 != viewport } ?? false
        lastViewportBox.value.value = viewport
        if viewportJustChanged { settleTargetAfterResize(handler) }

        let focusJustChanged = currentFocusedID != lastFocusedBox.value.value
        let interactionJustFired = currentInteractionGen != lastInteractionBox.value.value

        // The pursuit (see `ScrollViewHandler/revealPursuitOffset`): a snap toward an off-band row
        // scrolls to an ESTIMATED position and can land short, and with focus
        // unchanged nothing used to re-check — the viewport parked one band
        // away. Pursue while the last snap's own write is still the offset
        // (any other writer — a wheel peek, a scrollTo — wins and ends it)
        // and the target remains outside the visible band.
        let pursuing = handler.revealPursuitOffset == handler.scrollOffset
        if handler.revealPursuitOffset != nil, !pursuing {
            handler.revealPursuitOffset = nil
        }
        if suppressed { handler.revealPursuitOffset = nil }

        let shouldSnap =
            focusJustChanged || interactionJustFired || viewportJustChanged || pursuing

        if shouldSnap, !suppressed,
           let focusedID = currentFocusedID,
           let target = revealTarget(
               focusedID, in: fullBuffer, arriving: focusJustChanged, viewportHeight: viewportHeight,
               context: context)
        {
            // Where it is drawn: a control in a pinned section header is at
            // the edge it is pinned to, not where the flow drew it. Anything
            // else is kept clear of the lines pinned chrome covers, as of the
            // "N more" lines below — under a pinned header a focused row is
            // not seen (`PinnedChromeCover`).
            let pinnedChrome = pinnedChromeCover(
                of: fullBuffer, handler: handler, sliceOriginY: regionOriginY,
                overwritesEdgeLines: indicatorsActive, context: context)
            let region = pinnedChrome.drawn(target)
            let chromeTop = region.isChrome ? 0 : pinnedChrome.top
            let chromeBottom = region.isChrome ? 0 : pinnedChrome.bottom
            // Sliced content (Stage 6): the buffer's regions are band-local;
            // rebase them into content space before comparing to the offset.
            let regionTop = region.top + regionOriginY
            let regionBottom = regionTop + region.height
            let viewportTop = handler.scrollOffset
            let viewportBottom = handler.scrollOffset + viewportHeight

            // With the text indicator style the visible buffer overwrites its
            // top and / or bottom rows with the 'N more above / below' chrome
            // whenever there's content off-screen in that direction. Reserve a
            // row for those indicators when computing the target scrollOffset,
            // else the snap puts the focused control on the row the indicator
            // then covers. The decision is bidirectional: after snapping there
            // is still content above iff scrollOffset > 0 and below iff
            // scrollOffset + viewportHeight < contentHeight.
            //
            // The FIRE condition must be indicator-aware too: a region whose
            // only line lands exactly on the viewport's first/last row is
            // inside the viewport by cell math yet INVISIBLE — that row is
            // replaced by the indicator. Without this, a focused row could
            // rest stably hidden behind "▼ N more below" and, focus being
            // unchanged, no later frame would ever re-snap.
            // Indicators need 3+ viewport rows (content always wins the
            // last lines — see applyScrollChrome), and the snap's
            // visibility math must agree or it reserves headroom for
            // chrome that never renders.
            let indicatorsFit = viewportHeight >= 3
            let topIndicatorShows =
                indicatorsActive && indicatorsFit && viewportTop > 0
            let bottomIndicatorShows =
                indicatorsActive && indicatorsFit
                && viewportBottom < handler.contentHeight
            // The follow margin widens both the fire condition and the snap
            // targets below, so the revealed control keeps that much context
            // visible beyond it (see ScrollFollowMargin). Regions as tall as
            // the viewport skip it — they fill the window regardless.
            //
            // Held to what the control leaves of the lines nothing covers: a
            // margin wider than that is met at no offset, so that each key the
            // control took moved the page to satisfy one side, then the other.
            // A control taller than those lines shows its top.
            let indicatorLines = indicatorsActive && indicatorsFit ? 2 : 0
            let room = viewportHeight - indicatorLines - chromeTop - chromeBottom - region.height
            let isTooTall = room < 0 || region.height >= viewportHeight
            let margin =
                isTooTall
                ? 0
                : min(
                    room / 2,
                    context.environment.scrollFollowMargin.resolvedLines(viewportLines: viewportHeight))
            let visibleTop = viewportTop + (topIndicatorShows ? 1 : 0) + margin + chromeTop
            let visibleBottom = viewportBottom - (bottomIndicatorShows ? 1 : 0) - margin - chromeBottom

            revealAcross(focusedID, in: fullBuffer, wholeControl: focusJustChanged, handler: handler)
            let offsetBeforeSnap = handler.scrollOffset
            if regionTop < visibleTop || (regionBottom > visibleBottom && isTooTall) {
                // Scroll-up: align the region's top with viewportTop, leaving
                // 1 row of headroom for the top indicator when one appears.
                // A region TALLER than the viewport (a focused Table/List
                // bigger than the visible area) also top-aligns when reached
                // by scrolling down: its header row is what identifies the
                // control, so show its top rather than its tail.
                // Headroom is gated on `indicatorsActive` like the fire
                // condition above: a scrollbar supersedes the text
                // indicators, so reserving a row for them would over-scroll
                // every reveal by exactly one line.
                let proposed = regionTop - margin - chromeTop
                let topIndicatorRow =
                    (indicatorsActive && indicatorsFit && proposed > 0) ? 1 : 0
                handler.scrollOffset =
                    max(0, min(handler.maxOffset, proposed - topIndicatorRow))
            } else if regionBottom > visibleBottom {
                // Scroll-down: align the region's bottom with viewportBottom,
                // leaving 1 row for the bottom indicator if one appears.
                let proposed = regionBottom - viewportHeight + margin + chromeBottom
                let bottomIndicatorWouldAppear =
                    indicatorsActive && indicatorsFit
                    && (proposed + viewportHeight < handler.contentHeight)
                handler.scrollOffset = max(0, min(handler.maxOffset, proposed + (bottomIndicatorWouldAppear ? 1 : 0)))
            }
            // A reveal that moved the view stops a programmatic glide where
            // the reveal put it: the focus moved, or the focused control took a
            // key, and showing it is what the user is now asking for.
            if handler.scrollOffset != offsetBeforeSnap { handler.stopGlide() }
            // The overscroll slide (`applyOverscroll`) is drawn on the finished
            // viewport AFTER this, and every number above is unslid geometry,
            // so an excursion left standing moves the control just placed. A
            // push past the top hides the viewport's LAST rows, which is where
            // a scroll-down reveal aims; one past the bottom hides the first,
            // where a scroll-up reveal aims. A Tab after a push revealed its
            // control straight off the screen — and with the unslid target
            // reading as visible, no later frame re-snapped. `List` and `Table`
            // clear in `ensureFocusedItemVisible`; this twin never did.
            //
            // Not on every snap, though. A resize, or a Tab to a control the
            // push leaves on screen, is no reason to cancel a push the user
            // still holds (`ScrollOverscrollState.resolve` keeps a legal one
            // through a resize on purpose). Dropped when the snap MOVED the
            // offset, which aimed the target at an exact line, or when the
            // rows the slide pushes off include the target — whether or not
            // the snap itself saw anything to do: a target inside the unslid
            // window fires nothing above and is still slid out of sight.
            let overscroll = handler.overscrollState
            if overscroll.excursion != 0,
                handler.scrollOffset != offsetBeforeSnap
                    || overscroll.pushesOff(
                        top: regionTop, bottom: regionBottom,
                        shownTop: viewportTop + (topIndicatorShows ? 1 : 0),
                        shownBottom: viewportBottom - (bottomIndicatorShows ? 1 : 0))
            {
                handler.clearOverscroll()
            }
            // A FOCUS-JUMP snap that MOVED arms (or continues) the pursuit
            // for the next frame, where refined estimates may relocate the
            // target; one that did not — the target is visible, or the clamp
            // has no further to give — is convergence, and the pursuit ends.
            // Ending on a stalled hop is also what keeps this from
            // re-rendering forever against an unreachable estimate. An
            // INTERACTION snap never arms: its target rendered this frame
            // and the hop is exact — pursuing it made the reveal re-snap a
            // focused List/Table to its own top every frame, fighting the
            // control's internal cursor-follow.
            lastFocusedBox.value.value = currentFocusedID
            lastInteractionBox.value.value = currentInteractionGen
            return (focusJustChanged || pursuing) && handler.scrollOffset != offsetBeforeSnap
        }
        lastFocusedBox.value.value = currentFocusedID
        lastInteractionBox.value.value = currentInteractionGen
        return false
    }

    // B-SCROLLFIT-6, SCROLL-FIT design 2e.
    /// What the snap reveals of the control `focusedID` names: on arrival
    /// (`arriving`, the focus just moved to it) the whole control, every
    /// region carrying the id; otherwise the smallest, the part of it that is
    /// active — see ``FrameBuffer/revealTarget(focusID:wholeControl:)``.
    ///
    /// A control arrived at that is taller than the viewport is revealed by its
    /// smallest region too, its cursor's line, and so not moved at all when
    /// that line is on screen. Revealed whole, it was top-aligned: a
    /// content-sized table or list focused at launch scrolled the title above
    /// it out of sight, and one tabbed to scrolled to its top, past the row its
    /// cursor is on. A control that fits is still shown whole, border and
    /// header included.
    private func revealTarget(
        _ focusedID: String, in fullBuffer: FrameBuffer, arriving: Bool, viewportHeight: Int,
        context: RenderContext
    ) -> (top: Int, height: Int)? {
        let target = fullBuffer.revealTarget(focusID: focusedID, wholeControl: arriving)
        guard arriving, let target, target.height > viewportHeight
        else { return target }
        return fullBuffer.revealTarget(focusID: focusedID, wholeControl: false)
    }

    // SCROLL-FIT design 1e.
    /// Reveals the focused control by setting the anchor, when the focus has
    /// just moved to one the content holds only off its band, or one held only
    /// off its band has just taken a key: the content drawn again with a seek
    /// for the control
    /// (``offBandRevealSeek(handler:drawing:edgeInset:suppressed:context:)``),
    /// the offset adopted from it, and `drawing` replaced by it.
    ///
    /// Moved by the region, the offset landed at the estimate and a pursuit
    /// closed in over the frames after, the walk crossing a far jump by the
    /// running pitch; sought, the control's row becomes the anchor, placed as
    /// a minimal-movement `scrollTo` places a row, and the snap then shows the
    /// control in it from the drawing that holds it.
    func revealOffBandFocus(
        handler: ScrollViewHandler, drawing: inout ScrollContentDrawing,
        canvas: (contentWidth: Int, viewportHeight: Int, horizontal: Bool, edgeInset: Int),
        settledExtents: (width: Int, height: Int)?, suppressed: Bool, checkpoint: RenderWalkCheckpoint?,
        context: RenderContext
    ) {
        let (contentWidth, viewportHeight, horizontal, edgeInset) = canvas
        guard
            let reveal = offBandRevealSeek(
                handler: handler, drawing: drawing, edgeInset: edgeInset, suppressed: suppressed, context: context)
        else { return }
        // The walk put back, so the rows drawn again take the first drawing's
        // ids and places in the focus ring.
        checkpoint?.rewind(context: context)
        let sought = renderedContent(
            contentWidth: contentWidth, viewportHeight: viewportHeight, horizontal: horizontal,
            verticalScrollOffset: handler.scrollOffset, horizontalScrollOffset: handler.horizontal.scrollOffset,
            slide: contentSlide(handler: handler, viewportHeight: viewportHeight, context: context),
            shiftAcross: handler.horizontalAlignmentShift, seek: reveal, edgeInset: edgeInset, handler: handler, contentAnchor: handler.contentAnchor,
            checkpoint: checkpoint, context: context, settledExtents: settledExtents,
            topRowHold: redrawnTopRowHold(handler: handler, context: context))
        drawing = ScrollContentDrawing(
            buffer: sought.buffer, slice: sought.slice, drawnLines: sought.drawnLines, placement: sought.placement)
        if let offset = sought.seek?.offset {
            handler.stopGlide()
            handler.jumpProgrammatically(to: offset)
        }
        recordContentHeight(of: drawing, handler: handler, contentWidth: contentWidth, placed: true, context: context)
        handler.clampScrollOffset()
    }

    /// Whether the focus has just moved to a control the content drew only off
    /// its band — a row a windowed or pulled stack draws for its place in the
    /// focus ring, at an estimated place — or such a control has just taken a
    /// key, and so the seek that reveals it by its route
    /// (``ScrollToRequest/focusID``), or `nil`: the snap reveals a control on
    /// the band by its drawn region, which is exact.
    ///
    /// The key matters for a pulled `List` or `Table` the page has gone past:
    /// Home moves its cursor to its first row, and the snap, reading the
    /// regions it drew off the band at their estimated place (the column
    /// prices a child above the band at its pitch, one line for a list of
    /// forty), scrolled to the text below the list rather than to the row. A
    /// seek routes to the list, which answers with its cursor's row.
    func offBandRevealSeek(
        handler: ScrollViewHandler, drawing: ScrollContentDrawing, edgeInset: Int, suppressed: Bool,
        context: RenderContext
    ) -> ScrollToRequest? {
        guard !context.isMeasuring, !suppressed, drawing.slice != nil, context.environment.revealTargetID == nil,
            let focusManager = context.environment.focusManager,
            let focusID = focusManager.currentFocusedID,
            let stateStorage = context.stateStorage
        else { return nil }
        let lastFocused: StateBox<LastFocusedIDBox> = stateStorage.storage(
            for: StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.lastFocusedID),
            default: LastFocusedIDBox())
        let lastInteraction: StateBox<LastInteractionGenBox> = stateStorage.storage(
            for: StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.lastInteractionGen),
            default: LastInteractionGenBox())
        guard focusID != lastFocused.value.value
            || focusManager.focusedInteractionGeneration != lastInteraction.value.value
        else { return nil }
        // Off the band by what it drew, not by its reveal outsets: a pulled
        // control drawn off the band (`markPulledControl`) reaches every line
        // of itself with them, the band's included.
        let height = drawing.buffer.height
        let drawn = drawing.buffer.hitTestRegions.filter { $0.focusID == focusID && !$0.isGeometryMarker }
        guard !drawn.isEmpty, drawn.allSatisfy({ $0.offsetY + $0.height <= 0 || $0.offsetY >= height })
        else { return nil }
        var seek = ScrollToRequest(key: focusID, anchor: nil, focusID: focusID)
        seek.topInset = edgeInset
        seek.bottomInset = edgeInset
        return seek
    }

    /// Brings the columns of the control `focusedID` names into a view that scrolls across,
    /// by as little as shows them — or to their leading edge where they are
    /// wider than the view, as a control taller than the view shows its top.
    /// The vertical reveal's twin, minus what the vertical one has to allow
    /// for: no "N more" line and no pinned chrome sits at a side, and the
    /// band holds every column of its rows, so nothing is drawn again. Tab
    /// along a row of buttons in a `ScrollView(.horizontal)`, or across a
    /// grid of them in a two-axis one, focused the ones past the edge without
    /// showing them.
    private func revealAcross(
        _ focusedID: String, in fullBuffer: FrameBuffer, wholeControl: Bool, handler: ScrollViewHandler
    ) {
        guard axes.contains(.horizontal),
            let columns = fullBuffer.revealColumns(focusID: focusedID, wholeControl: wholeControl)
        else { return }
        let axis = handler.horizontal
        let width = axis.viewportHeight
        guard width > 0 else { return }
        let left = axis.scrollOffset
        let target: Int
        if columns.left < left || (columns.width > width && columns.left != left) {
            target = columns.left
        } else if columns.left + columns.width > left + width, columns.width <= width {
            target = columns.left + columns.width - width
        } else {
            return
        }
        axis.scrollToOffset(target)
        // As the vertical reveal does: a glide left standing went on from here,
        // and took the control off again.
        handler.stopGlide(horizontally: true)
    }

    // "Locating things without drawing them" §3: estimates cover only what was never rendered.
    /// A coverage render refines the content-height estimate, which can move
    /// maxOffset out from under the earlier re-glue — leaving the view off the
    /// tail, where the NEXT frame's glue condition (offset >= maxOffset) would
    /// silently release the follow. Re-glue against the refined number, and
    /// again after the render that number calls for, until the tail holds
    /// still.
    ///
    /// Once used to be enough when the refined estimate was close: the guard
    /// render's band then reaches the tail, whose totals are exact
    /// (estimates cover only what was never rendered). A burst of wrapped lines
    /// is not close. The band at the refined tail reaches only a row past the
    /// viewport, the rows beyond it are still estimates, the total grows again,
    /// and the view was left short of the end. The follow then let go, and a
    /// log stopped following itself mid-burst. Each pass measures rows the last
    /// one estimated, so this converges; the bound only guards against an
    /// estimator that never does, and costs nothing on the usual frame, which
    /// stops after one pass because its band already covered the tail.
    func reglueToRefinedTail(
        handler: ScrollViewHandler, drawing: inout ScrollContentDrawing, contentWidth: Int,
        viewportHeight: Int, horizontal: Bool, checkpoint: RenderWalkCheckpoint?, context: RenderContext
    ) {
        for _ in 0..<Self.reglueLimit {
            handler.scrollOffset = handler.maxOffset
            coverSnappedViewport(
                handler: handler, drawing: &drawing, contentWidth: contentWidth,
                viewportHeight: viewportHeight, horizontal: horizontal, checkpoint: checkpoint,
                context: context)
            if handler.scrollOffset >= handler.maxOffset { return }
        }
    }

    /// How many times ``reglueToRefinedTail`` re-renders chasing a tail whose
    /// estimate keeps growing, before it settles for the next frame.
    static var reglueLimit: Int { 4 }

    /// Records the reveal pursuit's memory for the next frame: the offset the
    /// frame SETTLED on when the snap moved it, or nothing when it did not.
    ///
    /// Called after ``coverSnappedViewport``, the tail re-glue, and a final
    /// clamp — everything that legitimately adjusts the offset within the
    /// frame — so that next frame's "did anyone else scroll?" comparison sees
    /// the number that will actually still be there. See `ScrollViewHandler/revealPursuitOffset`.
    ///
    /// `reported` is the offset the frame's first drawing was made at, which is
    /// the one a bound scroll position was told of
    /// (``askToReportPosition(reportedAt:handler:context:)``).
    func settleRevealPursuit(armed: Bool, reportedAt reported: Int, handler: ScrollViewHandler, context: RenderContext) {
        guard !context.isMeasuring else { return }
        defer { askToReportPosition(reportedAt: reported, handler: handler, context: context) }
        guard armed else {
            // The overwhelmingly common frame: no pursuit, nothing to record.
            // Touch nothing — the extra unconditional clamp this used to do
            // showed up as ~1% of megalist's frame.
            if handler.revealPursuitOffset != nil { handler.revealPursuitOffset = nil }
            return
        }
        // The clamp against the coverage-refined content height is part of
        // what this frame's offset really is.
        handler.clampScrollOffset()
        handler.revealPursuitOffset = handler.scrollOffset
    }

    /// Re-renders the content at the (post-snap) scroll offset when the
    /// rendered band no longer covers the visible rows.
    ///
    /// A snap can jump beyond the band: a far focus target renders OFF-band
    /// (only its hit regions are grafted in, `graftOffBandRow`) precisely so
    /// the band stays compact, which means the snapped offset may land in a
    /// gap the band never materialised. Rendering once more at the new
    /// offset — O(window), and only on focus-jump frames — lets this same
    /// frame show the revealed row. One frame of blank viewport is not an
    /// acceptable alternative: with no new event arriving, the render loop
    /// would not redraw, and the blank would simply stay.
    ///
    /// The band is the slice when there is one, and otherwise the lines a
    /// full-height canvas drew for real (`drawnLines`): the full walk under 256
    /// rows draws only the rows around the offset it was given, so a move past
    /// its one row of margin — the bottom re-glue on a terminal that shrank, or
    /// on several rows arriving at once — landed on placeholders just as a
    /// slice's gap does. Eager content reports neither, and is all drawn.
    /// SwiftUI consults a scroll target behaviour when the view changes size
    /// too: a paging view resized between two pages is put back on one. Each
    /// axis this view scrolls is settled when the resize left it between its
    /// edges, and only then: every behaviour rests at an edge, and a bottom
    /// anchor's follow holds that one, and must keep holding it. Per axis, so a
    /// horizontal pager — whose vertical offset is always 0 — settles at all,
    /// and a two-axis view at its bottom keeps it while its columns settle.
    private func settleTargetAfterResize(_ handler: ScrollViewHandler) {
        guard handler.scrollTargeting != nil else { return }
        var between: Axis.Set = []
        if axes.contains(.vertical), handler.scrollOffset > 0, handler.scrollOffset < handler.maxOffset {
            between.insert(.vertical)
        }
        let across = handler.horizontal
        if axes.contains(.horizontal), across.scrollOffset > 0, across.scrollOffset < across.maxOffset {
            between.insert(.horizontal)
        }
        guard !between.isEmpty else { return }
        handler.settle(between)
    }

    ///
    /// The walk is put back first (`checkpoint`, noted before the content's
    /// first drawing), so the rows drawn again take the ids and indices the
    /// first drawing gave them: a scroll visibility observer's marker, a
    /// control's mouse handler, an `onChange` slot.
    ///
    /// The frame a glide starts on is one: the content was drawn at the
    /// glide's target, to find it, and the frame shows its start.
    func coverSnappedViewport(
        handler: ScrollViewHandler, drawing: inout ScrollContentDrawing, contentWidth: Int,
        viewportHeight: Int, horizontal: Bool, checkpoint: RenderWalkCheckpoint?, context: RenderContext
    ) {
        guard !context.isMeasuring, let band = drawing.band else { return }
        let visibleEnd = min(handler.scrollOffset + viewportHeight, handler.contentHeight)
        guard handler.scrollOffset < band.lowerBound || visibleEnd > band.upperBound else { return }
        checkpoint?.rewind(context: context)
        let recovered = renderedContent(
            contentWidth: contentWidth, viewportHeight: viewportHeight,
            horizontal: horizontal, verticalScrollOffset: handler.scrollOffset,
            horizontalScrollOffset: handler.horizontal.scrollOffset,
            slide: contentSlide(handler: handler, viewportHeight: viewportHeight, context: context),
            shiftAcross: handler.horizontalAlignmentShift, contentAnchor: handler.contentAnchor, checkpoint: checkpoint, context: context,
            topRowHold: redrawnTopRowHold(handler: handler, context: context))
        drawing = ScrollContentDrawing(
            buffer: recovered.buffer, slice: recovered.slice, drawnLines: recovered.drawnLines,
            placement: recovered.placement)
        handler.contentHeight = drawing.slice?.totalHeight ?? drawing.buffer.height
        handler.contentHeightIsEstimate = drawing.slice?.totalIsEstimate ?? false
        handler.clampScrollOffset()
    }
}

// MARK: - Overriding what gets revealed

private struct RevealTargetIDKey: EnvironmentKey {
    static let defaultValue: String? = nil
}

extension EnvironmentValues {
    /// The hit-test region a scroller in this subtree should keep on screen,
    /// instead of whatever holds the focus.
    ///
    /// Set by a presentation whose "selected thing" is not a focus stop — today
    /// only an open pop-up menu, whose highlight is an ordinal (see
    /// ``MenuPopupController``). Everything downstream of the reveal is
    /// unchanged: it is still a region id matched against the rendered buffer,
    /// so a subtree that sets this gets exactly the scrolling behaviour a
    /// focused control would have got.
    var revealTargetID: String? {
        get { self[RevealTargetIDKey.self] }
        set { self[RevealTargetIDKey.self] = newValue }
    }
}
