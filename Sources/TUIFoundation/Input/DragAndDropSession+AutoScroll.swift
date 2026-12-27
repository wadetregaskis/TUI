//  🖥️ TUI — A Terminal UI framework for Swift
//  DragAndDropSession+AutoScroll.swift
//
//  A drag held near a registered scrollable's edge scrolls it: which
//  scrollable, how fast, and when. Its own file to keep
//  `DragAndDropSession.swift` within its length.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

extension DragAndDropSession {
    /// Geometry and cadence for drag auto-scroll.
    enum AutoScroll {
        /// Rows of "hot margin" just inside an edge where scrolling engages at
        /// the modest base rate; the rate ramps up the further past the edge
        /// the cursor is dragged.
        static let hotMarginRows = 2
        /// The fastest auto-scroll step, in lines/rows per tick.
        static let maxRate = 6
        /// The repeat once engaged, in ticks of 1/60 s: a step every 3, 50 ms, 20
        /// a second.
        ///
        /// How often to step is input timing, but the steps are drawn by renders
        /// the run loop makes at `AnimationRequest.dragAutoScroll`'s firings, a
        /// lattice of the same 3 ticks; so after a step the next is due on that
        /// lattice, a whole interval past the step's tick
        /// (`AnimationClock.nanoseconds(ofRepeatTicks:afterStepAt:)`), and a render
        /// late within its tick still steps. It was 55 ms from each step's instant
        /// against an 18 Hz grid anchored where the drag engaged: a render later
        /// into its firing than the one before by more than the 0.56 ms the two
        /// periods differ found its step not yet due and waited a whole firing, so
        /// the steps came one firing or two apart, 55.6 or 111 ms give or take the
        /// renders' lateness, unevenly.
        static let intervalTicks = 3
    }

    /// One auto-scroll zone plus the per-tick step to apply to it.
    private struct AutoScrollStep {
        let zone: AutoScrollZone
        let dy: Int
        let dx: Int
    }

    // Never for a keyboard carry: hunt DND-8.
    /// Drives one auto-scroll tick for the drag in flight when the cursor is
    /// near a registered scrollable's edge, returning whether auto-scroll is
    /// currently engaged. While engaged the run loop keeps ticking even if the
    /// cursor holds still, so a held-at-edge drag keeps scrolling. A no-op (and
    /// `false`) when nothing is dragging or the cursor is near no edge.
    ///
    /// This lives on the session — not on a scrollable — because deciding
    /// *which* scrollable to move and *how far past its edge* the cursor sits
    /// needs the absolute on-screen geometry (from the dispatcher) together
    /// with the drag cursor (here); a scrollable only ever knows its own size,
    /// never where the compositor placed it. The run loop calls this at the top
    /// of a frame, against the still-present previous frame's zones and region
    /// rects (a re-render re-registers both before the mutated scroll shows),
    /// so the scroll appears without a visible frame of lag.
    ///
    /// Never for a keyboard carry. Its pointer is where Tab put
    /// it, the top row of the stop it moved to, which is no dwell at an edge:
    /// a scrolled list ran to its top a second after a carry arrived, and
    /// back again after each Page Down. The carry has the keys for what is
    /// out of sight instead: the paging keys scroll what it is over, and Up
    /// and Down move it among the rows on screen.
    ///
    /// - Parameter nowNanos: This frame's monotonic timestamp.
    @discardableResult
    package func driveAutoScroll(nowNanos: UInt64) -> Bool {
        guard active != nil || autoScrollArmed, carry == nil, let dispatcher, let cursor = lastAbsoluteEvent,
            let step = bestAutoScroll(
                cursorX: cursor.x, cursorY: cursor.y, dispatcher: dispatcher)
        else {
            autoScrollEngagedSinceNanos = nil
            releaseAutoScrollFlags()
            return false
        }

        // Mark the driven scrollable, so a view that tidies up resting scroll
        // positions leaves this one alone until the gesture ends.
        if !step.zone.vertical.isAutoScrolling {
            releaseAutoScrollFlags()
            step.zone.vertical.isAutoScrolling = true
            autoScrollDriven = step.zone.vertical
        }

        if autoScrollEngagedSinceNanos == nil {
            // Just engaged: arm the configurable initial delay before the first
            // tick, so a drag merely crossing an edge on its way elsewhere
            // doesn't yank the viewport.
            autoScrollEngagedSinceNanos = nowNanos
            autoScrollNextFireNanos = Duration.deadline(nowNanos, plus: step.zone.delayNanos)
        } else if nowNanos >= autoScrollNextFireNanos {
            var moved = false
            if step.dy != 0 { moved = step.zone.vertical.scrollFine(by: step.dy) }
            if step.dx != 0, step.zone.horizontal?.scrollFine(by: step.dx) == true { moved = true }
            if moved { step.zone.drawing?.changed() }
            autoScrollNextFireNanos = UInt64(
                bitPattern: AnimationClock.nanoseconds(
                    ofRepeatTicks: AutoScroll.intervalTicks, afterStepAt: Int64(bitPattern: nowNanos)))
        }
        return true
    }

    /// The innermost engaged zone at the cursor and its per-tick step, or `nil`
    /// when the cursor is near no scrollable edge. Innermost wins: zones are
    /// registered outer-first, and the smallest-area match is the deepest, so a
    /// drag over a scrollable nested in another scrolls the inner one.
    private func bestAutoScroll(
        cursorX: Int, cursorY: Int, dispatcher: MouseEventDispatcher
    ) -> AutoScrollStep? {
        // Where the drag would land if it were let go now. A zone the cursor
        // has LEFT for that destination is no longer what the user is aiming
        // into, however far past its edge the cursor sits (hunt DND-7): the
        // lower of two stacked lists, its middle, is a drop there, not a
        // request to run the upper one to its end.
        let aimedAt = active.flatMap { drag in
            resolveTarget(atX: cursorX, y: cursorY, payload: drag.payload)
                .flatMap { dispatcher.regionRect(for: $0.handlerID) }
        }
        var best: (step: AutoScrollStep, area: Int)?
        for zone in autoScrollZones {
            guard let rect = dispatcher.regionRect(for: zone.handlerID),
                canReceiveDrag(zone, rect: rect, dispatcher: dispatcher)
            else { continue }
            let withinCols = cursorX >= rect.offsetX && cursorX < rect.offsetX + rect.width
            let withinRows = cursorY >= rect.offsetY && cursorY < rect.offsetY + rect.height
            // The gesture's own scrollable keeps its past-the-edge scroll: a
            // reorder can land nowhere else.
            if !(withinCols && withinRows), let aimedAt, !Self.overlap(aimedAt, rect),
                autoScrollOwner != ObjectIdentifier(zone.vertical)
            {
                continue
            }

            // Vertical scroll needs the cursor over the zone's columns (so a
            // cursor far to the side isn't a candidate); horizontal needs it
            // within the rows. A cursor past an edge stays a candidate on the
            // OTHER axis' overlap — that is the "drag past the edge" case.
            // Measured against the scrollable band, not the whole box: the
            // insets are chrome the rows never occupy, and a margin spent on
            // chrome is a margin the user cannot reach. (`withinCols`, the
            // area tiebreak and `canReceiveDrag` all keep the FULL rect —
            // they are asking where the control is, not where its rows are.)
            let dy =
                withinCols
                ? Self.autoScrollDelta(
                    position: cursorY, start: rect.offsetY + zone.topInset,
                    extent: max(0, rect.height - zone.topInset - zone.bottomInset),
                    canBackward: zone.vertical.hasContentAbove,
                    canForward: zone.vertical.canScrollForward)
                : 0
            let dx: Int
            if let horizontal = zone.horizontal, withinRows {
                dx = Self.autoScrollDelta(
                    position: cursorX, start: rect.offsetX, extent: rect.width,
                    canBackward: horizontal.hasContentAbove,
                    canForward: horizontal.canScrollForward)
            } else {
                dx = 0
            }

            guard dy != 0 || dx != 0 else { continue }
            let (rawArea, overflowed) = rect.width.multipliedReportingOverflow(by: rect.height)
            let area = overflowed ? Int.max : rawArea
            if best.map({ area <= $0.area }) ?? true {
                best = (AutoScrollStep(zone: zone, dy: dy, dx: dx), area)
            }
        }
        return best?.step
    }

    /// Whether a zone is somewhere this drag could actually land — the only
    /// scrollables with any business moving under it. A page that scrolls away
    /// beneath a payload it would refuse is just the view running off.
    ///
    /// Answered from the dispatcher's geometry rather than by asking the
    /// scrollable, which knows nothing about payloads: a zone qualifies when a
    /// drop destination that ACCEPTS this payload overlaps it. That makes the
    /// rule automatic for every scrollable — no new API, and an app that adds a
    /// `dropDestination` gets the auto-scroll that goes with it for free.
    func canReceiveDrag(
        _ zone: AutoScrollZone, rect: HitTestRegion, dispatcher: MouseEventDispatcher
    ) -> Bool {
        // The gesture's own scrollable always qualifies: a reorder carries a
        // payload no destination can name (or none at all), and the list still
        // has to reach the rest of itself.
        if let autoScrollOwner, ObjectIdentifier(zone.vertical) == autoScrollOwner { return true }
        guard let payload = active?.payload else { return false }
        return targets.contains { target in
            guard target.accepts(payload),
                let targetRect = dispatcher.regionRect(for: target.handlerID)
            else { return false }
            return Self.overlap(targetRect, rect)
        }
    }

    /// Whether two on-screen rects share a cell.
    private static func overlap(_ lhs: HitTestRegion, _ rhs: HitTestRegion) -> Bool {
        lhs.offsetX < rhs.offsetX + rhs.width && rhs.offsetX < lhs.offsetX + lhs.width
            && lhs.offsetY < rhs.offsetY + rhs.height && rhs.offsetY < lhs.offsetY + lhs.height
    }

    /// The signed per-tick step for one axis: negative toward the start,
    /// positive toward the end, `0` when the cursor is comfortably inside the
    /// viewport or the axis cannot move that way. The magnitude ramps from the
    /// modest base rate within the hot margin to ``AutoScroll/maxRate`` the
    /// further past the edge the cursor sits — the macOS drag-autoscroll feel
    /// (near the edge: gentle; dragged past it: markedly faster). When a
    /// scrollable butts against the screen edge the cursor clamps there and the
    /// rate tops out modestly; when it has room past its edge (a scrollable
    /// smaller than the screen) the cursor can go further and accelerate — the
    /// same distinction macOS makes.
    static func autoScrollDeltaForTesting(
        position: Int, start: Int, extent: Int, canBackward: Bool, canForward: Bool
    ) -> Int {
        autoScrollDelta(
            position: position, start: start, extent: extent,
            canBackward: canBackward, canForward: canForward)
    }

    private static func autoScrollDelta(
        position: Int, start: Int, extent: Int, canBackward: Bool, canForward: Bool
    ) -> Int {
        guard extent > 0 else { return 0 }
        let lastEdge = start + extent - 1
        // The margin is clamped so the two hot zones can never meet: on a short
        // scrollable a fixed 2-row margin is more than half the viewport, so
        // every row lands inside one zone or the other and hovering the MIDDLE
        // scrolled. Leaving at least one neutral row keeps "near an edge"
        // meaning near an edge. (A 1-row viewport gets no margin at all —
        // there is no room for one, and its only row must stay inert.)
        let margin = Swift.max(0, Swift.min(AutoScroll.hotMarginRows, (extent - 1) / 2))
        let pastStart = (start + margin) - position
        let pastEnd = position - (lastEdge - margin)
        if pastStart > 0, canBackward { return -rate(forOvershoot: pastStart) }
        if pastEnd > 0, canForward { return rate(forOvershoot: pastEnd) }
        return 0
    }

    /// Lines/rows per tick for how far the cursor is past the hot-margin
    /// trigger: the base rate within the margin, then one more per row beyond
    /// the edge, capped at ``AutoScroll/maxRate``.
    private static func rate(forOvershoot overshoot: Int) -> Int {
        Swift.min(AutoScroll.maxRate, 1 + Swift.max(0, overshoot - AutoScroll.hotMarginRows))
    }
}
