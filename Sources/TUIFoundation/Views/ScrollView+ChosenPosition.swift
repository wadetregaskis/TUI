//  🖥️ TUI — A Terminal UI framework for Swift
//  ScrollView+ChosenPosition.swift
//
//  A scroll view's position across a resize (`Documentation/Layout and
//  scrolling/Scroll anchoring.md` §6): the offset the person chose is kept
//  apart from one a size forced — the clamp of a taller viewport, the reveal
//  that keeps the focused control on a shorter one — and comes back when there
//  is room for it.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

/// What a scroll view lays a frame out from, and what tells that the person
/// moved it: its two offsets, and the focus — a Tab, a click or a key taken by
/// the focused control at a small size chooses again, scrolled or not. Not a
/// focus a pass's end moves: a control a tiny size has no room for hands its
/// focus on and takes it back, and neither is the person's doing
/// (`FocusManager.focusChoiceGeneration`).
struct ScrollViewChoice: Equatable {
    var offset: Int
    var horizontalOffset: Int
    var focusChoice: UInt64
    var interaction: UInt64
}

/// The chosen position's content, as the frame that chose it laid it out:
/// what its offset means.
struct ScrollViewChoiceExtent: Equatable {
    /// The width the content was laid out at, and its height there.
    var width: Int?
    var height: Int
}

extension _ScrollViewCore {
    /// Starts a frame laid out at `viewport` from the offset the person chose,
    /// where a size forced another on an earlier frame and this one is at a new
    /// size (``ChosenPosition``), and hands `seek` back.
    ///
    /// Nothing is restored for a view following its tail, held at its top or
    /// holding a row, nor for one placed this frame — a seek, a request, a
    /// glide: their rules place the frame, and the offset they leave is
    /// chosen. At the width it was chosen at, the offset comes back exactly and
    /// places the frame (`ScrollViewHandler/placedByChosenPosition`): neither
    /// the top-row hold nor the reflow of drawn-whole content moves it. At
    /// another width the content's height there is not known until it is
    /// drawn, so the offset comes back scaled by the height the last frame drew
    /// the content at against the chosen frame's, and the reflow from the last
    /// frame's width to this one's moves it on, as on any frame.
    ///
    /// - Parameters:
    ///   - seek: This frame's seek, if any.
    ///   - viewport: The size the view is laid out in this frame.
    ///   - contentWidth: The width the content is laid out at, inside the bars.
    ///   - placed: Whether a request or the tail places the frame.
    func resumingChosenPosition(
        seek: ScrollToRequest?, handler: ScrollViewHandler, viewport: CellSize, contentWidth: Int, placed: Bool,
        context: RenderContext
    ) -> ScrollToRequest? {
        guard !context.isMeasuring else { return seek }
        handler.placedByChosenPosition = false
        let current = currentChoice(handler: handler, context: context)
        let wasHeld = handler.chosenPosition.chosen != nil
        let start = handler.chosenPosition.position(at: viewport, from: current)
        // Nothing held, which is every frame of a view nobody resized: the
        // rules below are not asked.
        guard let chosen = handler.chosenPosition.chosen else { return seek }
        let modes = pageDeclaredAnchorModes(context.environment)
        let declared = ScrollAnchorMode.governing(
            opening: modes.opening, standing: modes.standing, hasOpened: handler.hasOpened)
        let mode = ScrollAnchorMode.effective(
            boundAnchor: pageAnchorPosition(context.environment)?.wrappedValue, declared: declared)
        if placed || seek != nil || mode != .window || handler.glide != nil {
            handler.chosenPosition.forget()
            return seek
        }
        if !wasHeld {
            // Chosen this frame, from the frame before, which drew it — and
            // the row at its top, which a windowed stack remembered then.
            handler.chosenExtent = ScrollViewChoiceExtent(
                width: handler.lastContentWidth, height: handler.contentHeight)
            handler.contentAnchor.chosenTopRow = nil
            handler.contentAnchor.capturesTopRow = true
        }
        guard start == chosen, start != current, let extent = handler.chosenExtent else { return seek }
        handler.horizontal.scrollOffset = chosen.horizontalOffset
        if let row = handler.contentAnchor.chosenTopRow, holdsTopRow(handler: handler, from: chosen, context: context) {
            // The row the person had at the top, held where the content now
            // puts it: the top-row hold moves the chosen line by however far
            // that row moved since — a reflow at another width, rows inserted
            // or removed above it while the terminal was small.
            // The anchored walk reads a change of offset since the frame it
            // derived its anchor at as a scroll to walk from it: the line comes
            // from the held row, so there is none.
            handler.scrollOffset = chosen.offset
            handler.contentAnchor.derivedOffset = chosen.offset
            handler.contentAnchor.restoringTopRow = row
        } else if extent.width == contentWidth || extent.height <= 0 {
            handler.scrollOffset = chosen.offset
            handler.placedByChosenPosition = extent.width == contentWidth
        } else {
            let scaled = Double(chosen.offset) * Double(handler.contentHeight) / Double(extent.height)
            handler.scrollOffset = Int(clamping: scaled.rounded())
        }
        return seek
    }

    /// Records where this frame's clamps and reveals left the offset.
    func settleChosenPosition(handler: ScrollViewHandler, context: RenderContext) {
        guard !context.isMeasuring else { return }
        // Held through the passes a resize goes on settling for: the focus a
        // tiny size dropped is handed back at the end of the resize's own pass
        // (`FocusManager.returnFocusResizedAway()`), and revealed on the next.
        handler.chosenPosition.settle(
            currentChoice(handler: handler, context: context),
            stillSettling: context.environment.focusManager?.passIsResized ?? false)
        handler.contentAnchor.endTopRowExchange()
    }

    /// Whether this frame's top-row hold moves a restored offset with its row:
    /// what ``topRowHold(handler:glued:placed:context:)`` asks of a frame that
    /// is neither glued nor placed, which a restored one is not.
    private func holdsTopRow(
        handler: ScrollViewHandler, from chosen: ScrollViewChoice, context: RenderContext
    ) -> Bool {
        handler.lastWindowHold == .topRow && pageWindowHold(context.environment) == .topRow && chosen.offset > 0
            && !context.environment.transaction.disablesScrollContentOffsetAdjustment
    }

    /// The offsets as they stand, and the focus.
    private func currentChoice(handler: ScrollViewHandler, context: RenderContext) -> ScrollViewChoice {
        let focus = context.environment.focusManager
        return ScrollViewChoice(
            offset: handler.scrollOffset, horizontalOffset: handler.horizontal.scrollOffset,
            focusChoice: focus?.focusChoiceGeneration ?? 0, interaction: focus?.focusedInteractionGeneration ?? 0)
    }

    /// Places the frame before content draws, moves the opening frame straight
    /// to the tail when glued to the bottom, and marks the view open on render
    /// passes.
    func openAndGlue(
        handler: ScrollViewHandler, viewport: CellSize, context: RenderContext
    ) -> (requested: Bool, movedByApp: Bool, wasGluedToBottom: Bool) {
        // What places the frame before the content is drawn, in order: a
        // written anchor, a glide in flight, a bound position's edge or offset
        // (see the helper), and the tail seek they and End leave.
        let (requested, movedByApp, seekingTail) = placeBeforeDrawing(
            handler: handler, viewport: viewport, context: context)
        let wasGluedToBottom =
            isGluedToBottom(handler: handler, context: context) || seekingTail
        // The opening frame is glued by definition (see `isGluedToBottom`) but
        // its offset is still 0, so move it to the tail BEFORE the content
        // renders, as End does — the height is known, because the app's first
        // frame measured the page before drawing it. Rendered at 0 and re-glued
        // afterwards, the jump is the whole content: the band drawn at 0 covers
        // none of the tail, and `coverSnappedViewport` has to render it again
        // there. Until the full walk under 256 rows reported the lines it drew,
        // nothing could see that, and the frame showed blank lines where the
        // newest rows belong; now it is the second render this placement spares.
        // With no walk beforehand (a view rendered directly) the height is
        // still 0, so is `maxOffset`, and this changes nothing.
        if wasGluedToBottom, !handler.hasOpened, !context.isMeasuring {
            handler.scrollOffset = handler.maxOffset
        }
        // The opening frame is now spent: from here on the `.sizeChanges`
        // anchor governs. Render passes only — a measure must not consume it.
        // It is also when the view appeared, where a flash of its indicators
        // on appearing starts.
        if !context.isMeasuring { handler.open(atNanos: context.environment.frameNowNanos) }
        return (requested, movedByApp, wasGluedToBottom)
    }

    /// Resolves the seek carried into the first content draw, using the
    /// settled chrome's indicator inset and restoring a person-chosen offset
    /// after a temporary resize.
    func resolveSeek(
        handler: ScrollViewHandler, edgeInset: Int, viewport: CellSize, contentWidth: Int,
        placed: Bool, context: RenderContext
    ) -> ScrollToRequest? {
        // The chrome's indicator answer, here and below, and never the
        // environment's: only the chrome knows the viewport is too short for the
        // pair, and a seek that charged a line for an indicator the frame does not
        // draw landed its row one line down.
        // Then, where a size forced another offset on an earlier frame and this
        // one is at a new size, the offset the person chose (`Scroll anchoring.md` §6).
        resumingChosenPosition(
            seek: consumedSeek(handler: handler, edgeInset: edgeInset, context: context), handler: handler,
            viewport: viewport, contentWidth: contentWidth, placed: placed, context: context)
    }

    /// Records the rendered content's height, adopts a seek or re-glues to the
    /// bottom, syncs the horizontal axis, and clamps the vertical offset on
    /// render passes.
    func clampAndReglue(
        drawing: ScrollContentDrawing,
        seek: (offset: Int?, request: ScrollToRequest?),
        handler: ScrollViewHandler,
        canvas: (viewport: CellSize, horizontal: Bool, extentWidth: Int),
        placement: (requested: Bool, wasGluedToBottom: Bool),
        context: RenderContext
    ) {
        let seekIsLanding = spendSeekRequest(handler: handler, context: context)
        // A sliced reply (Stage 6): the buffer holds only the rendered band;
        // the content height comes from the metadata (estimated suffixes and
        // all — the §3 scrollbar trade), and every content-space consumer
        // below rebases by the slice origin. An estimated total is surfaced
        // in the indicators as an approximate count.
        recordContentHeight(
            of: drawing, handler: handler, contentWidth: canvas.viewport.width,
            placed: seek.offset != nil || placement.requested || placement.wasGluedToBottom, context: context)
        // The content rendered AT the request's offset; adopt it, dropping
        // any overscroll excursion with it — the slide drawn later would
        // otherwise move the row the seek aimed at. (The bottom re-glue
        // below must not fight it — scrolling away IS the release,
        // expressed programmatically.) Made inside an animation, a request
        // glides there instead, from where the view stands; a hold jumps.
        if let seekOffset = seek.offset {
            adoptSeek(
                seekOffset, request: seek.request, isLanding: seekIsLanding,
                handler: handler, viewport: canvas.viewport, context: context)
        } else if placement.wasGluedToBottom {
            // Re-glue against the REAL rendered height: the content rendered
            // at the offset the frame began with — for a followed view, the
            // tail as last drawn — and this frame's tail is further down by
            // whatever arrived, grew taller, or the viewport lost. The band's
            // margin absorbs a row of that; `coverSnappedViewport` below draws
            // the band again at the new tail when it does not.
            handler.scrollOffset = handler.maxOffset
        }
        syncHorizontalAxis(
            handler: handler, wantsHorizontal: canvas.horizontal,
            bufferWidth: drawing.buffer.width, contentExtentWidth: canvas.extentWidth,
            contentWidth: canvas.viewport.width, context: context)
        // Re-clamp the offset against the now-known content height — but only on
        // the real render pass. A measure pass may be offered a larger height
        // than the ScrollView finally renders into (e.g. when it shares space
        // with fixed siblings like a trailing footer), so clamping against that
        // measure-time viewport computes too small a `maxOffset` and pulls the
        // offset back every frame, making the content's last screenful
        // unreachable. The render pass runs last and clamps with the true
        // viewport, so legitimate clamping (content grew/shrank) still happens.
        // Mirrors _ListCore / Table.
        if !context.isMeasuring { handler.clampScrollOffset() }
    }
}
