//  🖥️ TUI — A Terminal UI framework for Swift
//  ScrollbarInteraction.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

// MARK: - Click behaviour

/// What happens when the *track* of a scrollbar (not the thumb or an arrow) is
/// clicked.
public enum ScrollbarClickBehavior: Sendable, Hashable, CaseIterable {
    /// Move one viewport towards the click (the classic scrollbar behaviour).
    case page
    /// Jump so the thumb centres on the clicked spot.
    case jump
}

extension EnvironmentValues {
    // Module split step A3.
    /// `@usableFromInline`, so internal rather than `private`, with its default: the
    /// `@inlinable` accessor reads it.
    @usableFromInline
    struct ScrollbarClickBehaviorKey: EnvironmentKey {
        @usableFromInline static let defaultValue: ScrollbarClickBehavior = .page
    }

    /// How a click on a scrollbar's track behaves. Defaults to
    /// ``ScrollbarClickBehavior/page``.
    @inlinable
    public var scrollbarClickBehavior: ScrollbarClickBehavior {
        get { self[ScrollbarClickBehaviorKey.self] }
        set { self[ScrollbarClickBehaviorKey.self] = newValue }
    }
}

extension View {
    /// Sets how a click on a scrollbar's track behaves within this view — paging
    /// towards the click (default) or jumping to it. The thumb is always
    /// draggable and the end arrows always step by one regardless.
    nonisolated public func scrollbarClickBehavior(_ behavior: ScrollbarClickBehavior) -> some View {
        environment(\.scrollbarClickBehavior, behavior)
    }
}

// MARK: - Auto-repeat

/// A scroll action that repeats while a scrollbar arrow (or a `.page`-mode track)
/// is held down. Terminals send no key/button auto-repeat, so the bar's owner
/// drives it from the render loop (see `ScrollbarRenderer.driveAutoRepeat`).
package struct ScrollbarRepeat: Sendable, Equatable {
    /// The offset delta applied on each repeat tick (±1 for an arrow, ±viewport
    /// for a page-track hold). Its **sign is the fixed direction** of the hold —
    /// a page hold never reverses, even if the mouse later moves the other way.
    package var delta: Int
    /// For a `.page`-track hold, the offset at which paging stops — where the thumb
    /// reaches the held mouse position. Paging ticks only move *toward* it (never
    /// past, never reversed); once reached the hold idles until the mouse moves
    /// further in the same direction (which updates this). `nil` for an arrow hold,
    /// which repeats unconditionally while held.
    package var stopAtOffset: Int?
    /// The absolute time of the next tick, in nanoseconds (`environment.frameNowNanos`
    /// scale). `0` means "not yet scheduled" — the driver seeds it with the initial
    /// delay the first frame it sees the hold.
    package var nextFireNanos: Int64

    package init(delta: Int, stopAtOffset: Int? = nil, nextFireNanos: Int64 = 0) {
        self.delta = delta
        self.stopAtOffset = stopAtOffset
        self.nextFireNanos = nextFireNanos
    }
}

extension ScrollbarRenderer {
    /// The pause before a held arrow/track starts repeating (like a key-repeat
    /// delay).
    ///
    /// The initial delay must clear a deliberate CLICK's press–release span:
    /// a careful click on a one-cell arrow commonly holds the button for
    /// 400–600 ms, and if the first repeat fires inside that window a single
    /// click "sometimes scrolls two rows" (timing-dependent, so it reads as
    /// inconsistent). 700 ms is comfortably past a slow click while still
    /// prompt for an intentional hold — the same reasoning as OS key-repeat
    /// delays.
    static let autoRepeatInitialDelayNanos: Int64 = 700_000_000

    /// The gap between repeats once they start, in ticks of 1/60 s: 4, 66.7 ms,
    /// 15 a second. It is also the lattice the bar keeps the run loop rendering
    /// on while it is held, so every render a hold causes is one a repeat can be
    /// due at.
    ///
    /// How often to repeat is input timing, like the initial delay. But a repeat
    /// is only taken at a render, and the renders a hold causes are the lattice's
    /// instants, so the next repeat is due on that lattice, a whole interval past
    /// the tick the last one was taken in
    /// (`AnimationClock.nanoseconds(ofRepeatTicks:afterStepAt:)`). It was 60 ms
    /// from each repeat against a 20 Hz grid: the render 50 ms after a repeat
    /// found the next not yet due and it waited for the render after, so a held
    /// arrow on a page with nothing else to draw stepped every 100 ms. Four ticks
    /// because 60 ms is the pace meant: 3 ticks is 17% shorter than it, 4 ticks
    /// 11% longer.
    package static let autoRepeatIntervalTicks = 4

    /// Drives a held scrollbar's auto-repeat. Call it each frame from the bar's
    /// owner (with a bar shown): while `state.scrollbarRepeat` is set it keeps the
    /// run loop waking and scrolls by the repeat delta once the initial delay has
    /// passed and then every interval, on the lattice it keeps the loop rendering
    /// on. The hold's mouse handler sets the repeat on press and clears it on
    /// release.
    ///
    /// The token is an autoclosure: a bar's owner builds it from its identity
    /// path, which is a string rendered on every call, and it is needed only
    /// while a bar is held.
    @MainActor
    package static func driveAutoRepeat(
        state: ScrollableOffsetState, token: @autoclosure () -> String, context: RenderContext
    ) {
        guard !context.isMeasuring, var repeating = state.scrollbarRepeat else { return }
        // Scrolling turned off mid-hold: drop the hold rather than let it keep
        // ticking, and stop asking for animation frames for it.
        guard state.isScrollEnabled else {
            state.scrollbarRepeat = nil
            return
        }
        // Keep the loop rendering while held so the deadline below is checked, at
        // the instants the repeats are due on.
        context.requestAnimation(token: token(), frameTicks: autoRepeatIntervalTicks)
        let now = context.environment.frameNowNanos
        if repeating.nextFireNanos == 0 {
            repeating.nextFireNanos = now + autoRepeatInitialDelayNanos
        } else if now >= repeating.nextFireNanos {
            if let target = repeating.stopAtOffset {
                // Page-track hold: advance toward the held mouse position without
                // passing it, and stop (no scroll) once reached — the hold then
                // idles until a drag moves the target further (same direction).
                let remaining = target - state.scrollOffset
                if repeating.delta > 0 && remaining > 0 {
                    state.releaseAnchorOnUserScroll()
                    state.scroll(by: min(repeating.delta, remaining))
                } else if repeating.delta < 0 && remaining < 0 {
                    state.releaseAnchorOnUserScroll()
                    state.scroll(by: max(repeating.delta, remaining))
                }
            } else {
                // An arrow hold: fine steps, like the arrow click itself — and
                // like it, a held arrow at the edge pushes into any overscroll
                // allowance rather than simply stalling.
                state.userScrollFine(by: repeating.delta)
            }
            repeating.nextFireNanos = AnimationClock.nanoseconds(
                ofRepeatTicks: autoRepeatIntervalTicks, afterStepAt: now)
        }
        state.scrollbarRepeat = repeating
    }
}

// MARK: - Hit testing

/// Which part of a scrollbar a coordinate falls on.
enum ScrollbarHit: Equatable {
    /// An arrow button; `delta` is the direction it scrolls — `-1` toward the
    /// start (`▲` / `◀`), `+1` toward the end (`▼` / `▶`). With `.double` arrows
    /// both arrows appear at *each* end, so the direction is decided by which
    /// glyph was hit, not by which end of the bar it sits at.
    case arrow(delta: Int)
    /// The track before the thumb (above / left of it).
    case trackBefore
    /// The thumb; `grab` is the offset of the hit within the thumb, in cells.
    case thumb(grab: Int)
    /// The track after the thumb (below / right of it).
    case trackAfter
    /// Outside the bar entirely.
    case outside
}

extension ScrollbarRenderer {
    /// Classifies a bar-relative `position` (0 at the start of the bar) against a
    /// bar `length` cells long, using the same thumb geometry as ``trackCells``.
    static func hitTest(
        position: Int, length: Int, extent: Int, viewport: Int, offset: Int,
        arrows: ScrollbarArrows, proportional: Bool
    ) -> ScrollbarHit {
        guard position >= 0, position < length else { return .outside }
        let perEnd = (length > arrowReserve(arrows) ? arrowReserve(arrows) : 0) / 2
        if perEnd > 0 {
            if position < perEnd {
                return .arrow(delta: arrowDelta(sub: position, perEnd: perEnd, atHead: true))
            }
            if position >= length - perEnd {
                return .arrow(delta: arrowDelta(sub: position - (length - perEnd), perEnd: perEnd, atHead: false))
            }
        }
        let trackLen = length - 2 * perEnd
        guard trackLen > 0 else { return .outside }
        let trackPos = position - perEnd
        let span = thumbSpan(
            count: trackLen, extent: extent, viewport: viewport, offset: offset,
            proportional: proportional)
        let firstCell = span.start / 8
        let lastCell = (span.end - 1) / 8
        if trackPos < firstCell { return .trackBefore }
        if trackPos > lastCell { return .trackAfter }
        return .thumb(grab: trackPos - firstCell)
    }

    /// The scroll direction (−1 toward the start, +1 toward the end) for a click on
    /// an arrow cell `sub` cells into an end's `perEnd`-cell arrow region. With
    /// `.double` arrows (`perEnd == 2`) each end renders `[▲, ▼]` (`[◀, ▶]`), so the
    /// sub-position alone decides direction — the *same* at both ends, which is why
    /// the up-arrow at the bottom end must scroll up, not down. With `.single`
    /// (`perEnd == 1`) the head is `▲`/`◀` and the tail is `▼`/`▶`.
    private static func arrowDelta(sub: Int, perEnd: Int, atHead: Bool) -> Int {
        if perEnd >= 2 { return sub == 0 ? -1 : 1 }
        return atHead ? -1 : 1
    }

    /// The thumb length in whole cells for a `trackLen`-cell track (constant for a
    /// given extent/viewport, so the offset is immaterial).
    static func thumbCellCount(
        trackLen: Int, extent: Int, viewport: Int, proportional: Bool
    ) -> Int {
        let span = thumbSpan(
            count: trackLen, extent: extent, viewport: viewport, offset: 0, proportional: proportional)
        return max(1, (span.end - 1) / 8 - span.start / 8 + 1)
    }

    /// The scroll offset that places the thumb's top (left) edge at `topCell` of
    /// the track, clamped to the valid range.
    static func offset(
        forThumbTopCell topCell: Int, trackLen: Int, extent: Int, viewport: Int,
        proportional: Bool
    ) -> Int {
        let thumbCells = thumbCellCount(
            trackLen: trackLen, extent: extent, viewport: viewport, proportional: proportional)
        let travel = max(1, trackLen - thumbCells)
        let maxOffset = max(0, extent - viewport)
        let clamped = max(0, min(travel, topCell))
        return Int(clamping: (Double(clamped) / Double(travel) * Double(maxOffset)).rounded())
    }
}

// MARK: - Mouse handler

extension ScrollbarRenderer {
    /// Builds the mouse handler for a scrollbar `length` cells long that drives
    /// `state`: the arrows step by one, a track click pages or jumps per `behavior`,
    /// and a press on the thumb begins a drag that the dispatcher routes here until
    /// release. `vertical` picks which localised coordinate is the bar position —
    /// `event.y` for a vertical bar, `event.x` for a horizontal one. Returns `true`
    /// for any left-button event on the bar so it is consumed.
    ///
    /// Works in the bar's own units, which are `state`'s units for a `ScrollView`
    /// (each axis) and a single-line `Table` (one line per row); for a `List` whose
    /// bar is measured in lines while its offset is in rows, dragging is
    /// proportional rather than exact, acceptable for the uncommon variable-height
    /// case.
    ///
    /// Under ``TUI/View/scrollDisabled(_:)`` the bar is inert: it still draws
    /// (in its disabled colours) so the view reads as pinned content rather than
    /// as content that ran out, but no press on it moves anything.
    static func mouseHandler(
        for state: ScrollableOffsetState, length: Int, vertical: Bool,
        arrows: ScrollbarArrows, proportional: Bool, behavior: ScrollbarClickBehavior
    ) -> (MouseEvent) -> Bool {
        { event in
            let position = vertical ? event.y : event.x
            // Hover first, and regardless of the button: the pointer moving
            // over the bar carries no button at all, and a bar that cannot
            // scroll is not a control and does not answer the pointer.
            switch event.phase {
            case .entered, .moved:
                let wasLifted = state.hoveredBarCell != nil
                state.hoveredBarCell = state.isScrollEnabled ? position : nil
                return state.isScrollEnabled || wasLifted
            case .exited:
                state.hoveredBarCell = nil
                return true
            default:
                break
            }
            guard event.button == .left, state.isScrollEnabled else { return false }
            let perEnd = (length > arrowReserve(arrows) ? arrowReserve(arrows) : 0) / 2
            let trackLen = max(1, length - 2 * perEnd)
            // A drag maps the pointer through the extent it grabbed the thumb
            // at, until release (``ScrollbarDragExtentHolding``).
            let holder = state as? any ScrollbarDragExtentHolding
            let extent = state.scrollbarDragGrab == nil ? state.extent : holder?.scrollbarDragExtent ?? state.extent
            let viewport = state.viewportHeight

            func jumpOrDrag(topCell: Int) {
                let before = state.scrollOffset
                let target =
                    holder.flatMap { heldOffset(of: $0, at: topCell) }
                    ?? offset(
                        forThumbTopCell: topCell, trackLen: trackLen, extent: extent,
                        viewport: viewport, proportional: proportional)
                if target != before { state.scrollOffset = target }
                // Dragging the thumb IS a user scroll, so it releases a bound
                // anchor exactly as the wheel and the keys do. Writing the
                // offset directly left the anchor engaged, and the next frame
                // snapped the view straight back to the anchored row — the
                // thumb moved and nothing else did. Gated on actual movement,
                // so a no-op drag stays idempotent.
                noteMoved(state, from: before)
            }

            /// Takes hold of the thumb `grab` cells down it.
            func takeThumb(at grab: Int) {
                state.scrollbarDragGrab = grab
                holder?.scrollbarDragExtent = extent
                holder?.scrollbarDragStart = ScrollbarDragStart(
                    topCell: (position - perEnd) - grab, offset: state.scrollOffset)
            }

            // The offset at which a page hold should stop — where the thumb sits
            // centred under the mouse `position` (the same spot a jump-click lands).
            func pageStopTarget(at position: Int) -> Int {
                let thumbCells = thumbCellCount(
                    trackLen: trackLen, extent: extent, viewport: viewport, proportional: proportional)
                return offset(
                    forThumbTopCell: (position - perEnd) - thumbCells / 2, trackLen: trackLen,
                    extent: extent, viewport: viewport, proportional: proportional)
            }

            switch event.phase {
            case .pressed:
                let hit = hitTest(
                    position: position, length: length, extent: extent, viewport: viewport,
                    offset: state.scrollOffset, arrows: arrows, proportional: proportional)
                switch hit {
                case .arrow(let delta):
                    // Step in the clicked arrow's own direction (with `.double`
                    // arrows the bottom end has an up-arrow too), then auto-repeat
                    // while held (see driveAutoRepeat). The FINE step honours
                    // the step unit: with line steps a tall row scrolls in
                    // per-line steps, exactly like the wheel; under
                    // `.viewAligned` it falls back to a row step.
                    state.userScrollFine(by: delta)
                    state.scrollbarRepeat = ScrollbarRepeat(delta: delta)
                case .trackBefore, .trackAfter:
                    if behavior == .jump {
                        let thumbCells = thumbCellCount(
                            trackLen: trackLen, extent: extent, viewport: viewport,
                            proportional: proportional)
                        jumpOrDrag(topCell: (position - perEnd) - thumbCells / 2)
                        // Jump-to-spot implicitly grabs the thumb (centred under the
                        // cursor), so the press turns into a drag and the thumb
                        // follows the mouse until release — per macOS.
                        takeThumb(at: thumbCells / 2)
                    } else {
                        // Page towards the click now (a full viewport, as a single
                        // click always does), then auto-repeat the paging while the
                        // track stays held — but the repeat stops once the thumb
                        // reaches the mouse and never reverses (see driveAutoRepeat).
                        let pageDelta = (hit == .trackBefore) ? -max(1, viewport) : max(1, viewport)
                        let before = state.scrollOffset
                        state.scroll(by: pageDelta)
                        noteMoved(state, from: before)
                        state.scrollbarRepeat = ScrollbarRepeat(
                            delta: pageDelta, stopAtOffset: pageStopTarget(at: position))
                    }
                case .thumb(let grab):
                    takeThumb(at: grab)
                case .outside:
                    return false
                }
                return true
            case .dragged:
                if let grab = state.scrollbarDragGrab {
                    jumpOrDrag(topCell: (position - perEnd) - grab)
                    return true
                }
                // During a page-track hold, follow the mouse: move the stop target
                // to its new position. The delta sign is untouched, so paging still
                // can't reverse — dragging further in the held direction lets it
                // resume; dragging back simply leaves the thumb where it stopped.
                if var repeating = state.scrollbarRepeat, repeating.stopAtOffset != nil {
                    repeating.stopAtOffset = pageStopTarget(at: position)
                    state.scrollbarRepeat = repeating
                    return true
                }
                return false
            case .released:
                endHold(state)
                return true
            default:
                return false
            }
        }
    }

    /// The offset a drag began at, where the thumb's top is at the cell it was
    /// at then: held where it was taken, or brought back there, the thumb is at
    /// the line it was taken at, and not the line its cell maps to.
    private static func heldOffset(of holder: any ScrollbarDragExtentHolding, at topCell: Int) -> Int? {
        holder.scrollbarDragStart.flatMap { $0.topCell == topCell ? $0.offset : nil }
    }

    /// Records a move of the view from `before` by the thumb or the track, if
    /// it moved: a user's scroll, which ends a push past the edge it has left.
    private static func noteMoved(_ state: ScrollableOffsetState, from before: Int) {
        guard state.scrollOffset != before else { return }
        state.clearOverscroll()
        state.releaseAnchorOnUserScroll()
    }

    /// Lets go of whatever the bar held. A dragged thumb or a held page track
    /// ends a gesture where it is, and the scroll target behaviour settles it
    /// there; an arrow hold's steps were each landed already.
    private static func endHold(_ state: ScrollableOffsetState) {
        let settles = state.scrollbarDragGrab != nil || state.scrollbarRepeat?.stopAtOffset != nil
        state.scrollbarDragGrab = nil
        let holder = state as? any ScrollbarDragExtentHolding
        holder?.scrollbarDragExtent = nil
        holder?.scrollbarDragStart = nil
        state.scrollbarRepeat = nil
        if settles { state.settleUserScroll() }
    }

    /// Vertical convenience wrapper over ``mouseHandler(for:length:vertical:arrows:proportional:behavior:)``
    /// — the bar position is `event.y`.
    package static func verticalMouseHandler(
        for state: ScrollableOffsetState, length: Int, arrows: ScrollbarArrows,
        proportional: Bool, behavior: ScrollbarClickBehavior
    ) -> (MouseEvent) -> Bool {
        mouseHandler(
            for: state, length: length, vertical: true,
            arrows: arrows, proportional: proportional, behavior: behavior)
    }

    /// Horizontal convenience wrapper over ``mouseHandler(for:length:vertical:arrows:proportional:behavior:)``
    /// — the bar position is `event.x`.
    package static func horizontalMouseHandler(
        for state: ScrollableOffsetState, length: Int, arrows: ScrollbarArrows,
        proportional: Bool, behavior: ScrollbarClickBehavior
    ) -> (MouseEvent) -> Bool {
        mouseHandler(
            for: state, length: length, vertical: false,
            arrows: arrows, proportional: proportional, behavior: behavior)
    }

    /// Wraps a scrollbar's mouse handler so operating the bar also focuses the
    /// scrollable it belongs to.
    ///
    /// A scrollbar is not a control in its own right — it is its scrollable's
    /// visible handle, and (via `ScrollbarColors.focusIndicating`) that
    /// scrollable's focus indicator. So clicking the bar had the odd result of
    /// driving a view without focusing it: the arrows scrolled, the thumb
    /// dragged, and the bar stayed unlit, while a click one column left — on
    /// the content — lit it up.
    ///
    /// On **press**, not release, unlike the viewport's own handler. Pressing an
    /// arrow or the track starts an auto-repeat hold that can run for seconds
    /// before the button comes up, and the bar it is lighting should be lit for
    /// that whole time, not from the end of it.
    ///
    /// Only when the underlying handler claimed the event, so the inert cells a
    /// bar may contain (a corner where two bars meet) do not steal focus.
    package static func focusing(
        _ handler: @escaping (MouseEvent) -> Bool,
        focusID: String, focusManager: FocusManager?
    ) -> (MouseEvent) -> Bool {
        guard let focusManager else { return handler }
        return { event in
            let handled = handler(event)
            if handled, event.button == .left, event.phase == .pressed {
                focusManager.focus(id: focusID)
            }
            return handled
        }
    }
}
