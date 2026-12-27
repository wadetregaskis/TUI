//  🖥️ TUI — A Terminal UI framework for Swift
//  HelpRegion.swift
//
//  The pointer's half of `help(_:)`, for a buffer or a part of one: a view's
//  help, and a table column's in the table's header.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

/// Shows help text as a tooltip while the pointer rests on a buffer, or on a
/// part of it, as `help(_:)` does: it registers the hover, attaches the
/// popover once the tooltip shows, and asks for the wake at the end of the
/// delay.
///
/// `help(_:)` (TUIChrome's `HelpModifier`) calls it for the whole of its
/// content's buffer; a table calls it for each column title with help in its
/// header, whose cells are not views of their own. The keyboard's half, the
/// help key on the focused control, is ``FocusRegistration``'s.
@MainActor
package enum HelpRegion {
    /// Makes `region` of `buffer`, or all of it, show `text` under the pointer.
    ///
    /// - Parameters:
    ///   - text: The help text, resolved.
    ///   - owner: What the help is: the same across frames, and different for
    ///     every help on the screen (a view's identity and depth; a column's
    ///     key beside its table's identity).
    ///   - region: The part of `buffer` the help is about; `nil` for its
    ///     frame, as a view's help covers the view.
    ///   - buffer: The buffer to register the hover in and attach the panel to.
    ///   - context: The render context of the view `buffer` is.
    package static func attach(
        _ text: String, owner: String, region: CellRect? = nil, to buffer: inout FrameBuffer,
        context: RenderContext
    ) {
        // `isEnabled` is NOT checked, unlike `.onHover`'s SwiftUI-parity gate:
        // SwiftUI shows a disabled control's help, and explaining why a control
        // is unavailable is most of what help text is for. The keyboard half
        // still cannot reach one, because a disabled control does not register
        // with the focus system and so has nothing to reveal.
        guard !context.isMeasuring, let tooltips = context.environment.tooltipState else { return }
        // Counted whatever the trigger, `.never` included: the Help menu's
        // Show Tooltips must stay enabled to turn them back on.
        tooltips.noteHelpDrawn(in: context)
        guard context.environment.tooltipTrigger != .never,
            let dispatcher = context.environment.mouseEventDispatcher
        else {
            return
        }

        // Hover needs the terminal's any-event motion mode, requested per frame
        // exactly as `.onHover` requests it.
        dispatcher.requestFeature(.motion, in: context)

        let captured = text
        // The view across frames, which its candidate is found by however its
        // help changes — and told of that change here, as it draws.
        tooltips.hoveredViewDrew(owner: owner, text: text)
        let trigger = context.environment.tooltipTrigger
        let capturedStyle = trigger.presentation(context.environment.tooltipStyle)
        let capturedDelay = context.environment.tooltipDelay
        // The handler wants its own id, to hand a popover something to anchor
        // to — and cannot have it at the point the closure is formed. A box is
        // the smallest thing that closes the loop; the id is written before any
        // event can arrive, because events are dispatched between frames.
        let idBox = HandlerIDBox()
        // Where the arrival is reported, and for which view: see `.entered`.
        // Through `HandlerDrawing`, the report a control makes of what it
        // draws of itself, which reaches the cache through the cache's own
        // `Link`: a strong reference would be a cycle (a stored buffer's
        // journal keeps this closure, and the cache keeps the buffer), and a
        // weak one puts every retain and release of the cache through the
        // runtime's slow path.
        let drawing = HandlerDrawing(context)
        // An OBSERVER, as `.onHover` is. This region goes on after the
        // content's, so as an ordinary region it took the `.entered` /
        // `.exited` the control it explains needs for its own hover face —
        // `Button("Save") {}.help("…")` never lit up under the pointer. See
        // `MouseEventDispatcher.registerHoverObserver(in:_:)`.
        let handlerID = dispatcher.registerHoverObserver(in: context) { [weak dispatcher] event in
            switch event.phase {
            case .entered:
                // The event's own arrival time, not this frame's clock: the
                // pointer entered between frames, and measuring the rest from a
                // stale frame stamp would let a tooltip appear early by up to a
                // frame. Read on the clock of the dispatcher delivering it — the
                // monotonic clock, which frames are stamped on, in an app; the
                // caller's in a `HeadlessApp`, which stamps its own frames.
                // Read off the machine's clock there, two instances fed one
                // script put the tooltip in different frames. Weakly, because
                // the dispatcher keeps this closure in its own table: it is
                // alive whenever it calls it.
                let arrival = Int64(bitPattern: dispatcher?.nowNanos() ?? MonotonicClock.nowNanoseconds)
                let deferredInvalidation: (() -> Void)? =
                    (!trigger.showsEverything && !captured.isEmpty) ? { drawing.changed() } : nil
                let displacedShowing = tooltips.hovering(
                    captured, owner: owner, handlerID: idBox.id, nowNanos: arrival,
                    style: capturedStyle, delaySeconds: capturedDelay,
                    pendingInvalidation: deferredInvalidation)
                // Only drop buffers and request a frame right away when the
                // tooltip actually shows now (`.always` or zero/elapsed delay).
                // For a positive delay, the run loop holds `pendingDeadlineNanos`
                // and fires `pendingInvalidation` when the deadline arrives, so
                // sweeping the pointer across views with `.help(_:)` draws no
                // frames until the pointer rests. And when this view took the
                // pointer from one around it whose tooltip is up: that one
                // describes the container, not this, and stayed on screen
                // until this view's delay ended (for ever, with empty help).
                if trigger.showsEverything || displacedShowing
                    || (!captured.isEmpty && tooltips.isCandidateDue(owner: owner, text: captured, nowNanos: arrival))
                {
                    drawing.changed()
                    return true
                }
                return false
            case .exited:
                let departure = Int64(bitPattern: dispatcher?.nowNanos() ?? MonotonicClock.nowNanoseconds)
                let wasShowing = tooltips.leaving(captured, owner: owner, nowNanos: departure)
                // Under `.always` the panel IS stored, ranked first for the
                // pointer (`TooltipState.placementRank`), so its leaving is a
                // change to report, as the arrival was.
                if trigger.showsEverything {
                    drawing.changed()
                    return true
                }
                if wasShowing {
                    if capturedStyle == .popover { drawing.changed() }
                    return true
                }
                return false
            default:
                // Claim nothing else, so clicks and the wheel still reach
                // whatever is underneath — `help(_:)` must not make a view
                // swallow gestures it did not have before.
                return false
            }
        }
        idBox.id = handlerID
        if let region {
            buffer.hitTestRegions.append(
                HitTestRegion(
                    offsetX: region.x, offsetY: region.y, width: region.width, height: region.height,
                    handlerID: handlerID))
        } else {
            buffer.hitTestRegions += buffer.frameHitRegions(handlerID: handlerID)
        }

        // The popover presentation, attached HERE rather than by the run loop,
        // because the anchor is this buffer and an overlay's offsets are in its
        // own buffer's coordinates — carried and shifted as the buffer travels
        // up, exactly as a `Menu`'s drop-down is. The run loop has only the root
        // buffer and could not say where the control ended up.
        //
        // Identified by the view's identity, as `TooltipState.leaving`
        // identifies a candidate: handler ids are per-frame, and the resolved
        // candidate's id belongs to the frame that published it. The focus
        // slot names its owner too, the `help(_:)` the focused control's help
        // came from, so a help outside a `.focusable()` view and one inside it
        // each attach only their own; by the text only where a candidate names
        // no owner (`TooltipState.publishedBy`). Identified by the text alone until
        // 2026-11-22, every view with the hovered one's help drew a panel: one
        // down every row of a list whose rows' buttons share their help
        // (hunt 11-20, REST-11).
        if trigger.showsEverything {
            // Every panel, unprompted and for as long as the subtree is on screen.
            // Nothing is resolved and nothing waits: this mode is not "which
            // tooltip is showing" but "all of them". The slots only RANK the
            // panel, so the root, which places the set together, gives the
            // hovered and the focused view's panels the room first.
            // Empty help is none (`TooltipState.resolved(nowNanos:)`).
            if !text.isEmpty {
                TooltipPopover.attach(
                    text: text, to: &buffer, anchor: region, context: context,
                    peerRank: tooltips.placementRank(of: text, owner: owner))
            }
        } else if let showing = tooltips.resolved(nowNanos: context.environment.frameNowNanos),
            showing.style == .popover, showing.isPublished(by: owner, text: text)
        {
            TooltipPopover.attach(text: text, to: &buffer, anchor: region, context: context)
        }

        // The delay expires between frames, and nothing else will redraw for it
        // — a still-held focus least of all. Declared every frame while THIS
        // view's tooltip is pending, and it stops as soon as the tooltip is
        // showing or the candidate goes away: one wake per hover or focus, not
        // a poll. The run loop asks for it too once the frame is drawn, for a
        // candidate the frame's reshape sets after this has drawn
        // (`RenderLoop.requestTooltipFrames`); asked here as well because,
        // asked while drawing, it is a render side effect, which keeps a
        // memoizing ancestor from serving this view as it was stored while its
        // tooltip is pending (`RenderContext.requestWake`). Only this view's:
        // asked for whichever tooltip was pending, every view with help that
        // drew asked for a wake of its own at the same instant, and no memo
        // above any of them stored the frame (hunt 11-20, REST-12).
        if let deadline = tooltips.pendingDeadlineNanos(
            nowNanos: context.environment.frameNowNanos, owner: owner, text: text)
        {
            let seconds = Double(deadline - context.environment.frameNowNanos) / 1_000_000_000
            context.requestWake(token: "tooltip-\(context.identity.path)", afterSeconds: seconds)
        }
    }
}

/// A mutable cell for a handler id a closure needs before it exists.
private final class HandlerIDBox {
    var id: HitTestRegion.HandlerID?
}
