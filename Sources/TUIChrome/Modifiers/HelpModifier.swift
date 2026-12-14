//  🖥️ TUI — A Terminal UI framework for Swift
//  HelpModifier.swift
//
//  `help(_:)` — SwiftUI's tooltip, on a surface with no pointer to depend on.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

// MARK: - Help Modifier

/// Attaches help text to a view: SwiftUI's `help(_:)`.
///
/// The modifier does two separable things, because a terminal has two ways to
/// point at a view and neither covers the other:
///
/// - **Hover.** It establishes a hit region and publishes the text to
///   ``TooltipState`` on `.entered` / `.exited`, exactly as `.onHover` does —
///   which is also why `help(_:)` makes a plain `Text` hit-testable where it was
///   not. The tooltip appears once the pointer has rested for
///   ``EnvironmentValues/tooltipDelay``, and the delay needs a clock the
///   demand-driven run loop does not otherwise have, so the modifier schedules a
///   one-shot wake at the deadline.
/// - **Focus.** It writes `EnvironmentValues.helpText` for its content, and the
///   focused control claims it from there. Revealed by the help key rather than
///   automatically — see `TooltipState.keyboardRevealed`.
nonisolated package struct HelpModifier<Content: View>: View {
    /// The content view.
    let content: Content

    /// The help text, with the key it was read from where it was: read again
    /// where a subtree's `\.locale` names another language.
    let text: _LocalizedPlainText

    @MainActor public var body: Never {
        fatalError("HelpModifier renders via Renderable")
    }

    @MainActor
    private func resolvedText(in context: RenderContext) -> String {
        text.resolved(in: context)
    }
}

// MARK: - Renderable

@MainActor extension HelpModifier: Renderable {
    public func renderToBuffer(context: RenderContext) -> FrameBuffer {
        let text = resolvedText(in: context)
        let owner = "\(context.identity.path)#\(context.environmentApplicationDepth)"
        var childContext = context
        childContext.environmentApplicationDepth += 1
        childContext.environment.helpText = text
        childContext.environment.helpOwner = owner
        // Inside a focused `.focusable()` view, this is the view's help for the
        // help key as well (`EnvironmentValues.focusStopHelp`). Before the
        // content draws, so a help nested inside this one writes over it and
        // the innermost wins, as under the pointer. A render side effect: a
        // memo between here and the stop must not serve a frame that would
        // not write it again.
        let gathering = context.isMeasuring ? nil : context.environment.focusStopHelp
        let gatheredBefore = gathering.map { (text: $0.text, owner: $0.owner) }
        if let gathering {
            gathering.text = text
            gathering.owner = owner
            context.environment.volatileReadTracker?.recordRenderSideEffect()
        }
        var buffer = TUIView.renderToBuffer(content, context: childContext)

        // Help on a view nothing can point at, a hidden one above all, is no
        // tooltip by any route, as SwiftUI's hidden view has none, in either
        // order of `.hidden()` and `.help(_:)` (measured,
        // `Tools/SwiftUIProbes/What a hidden view keeps (Q-B)/`). So it is not
        // a focused `.focusable()` view's help after all, and nothing inside a
        // hidden view holds the focus to claim it either.
        if buffer.keepsNoInteractionCell {
            if let gathering, let gatheredBefore {
                gathering.text = gatheredBefore.text
                gathering.owner = gatheredBefore.owner
            }
            return buffer
        }

        // `isEnabled` is NOT checked, unlike `.onHover`'s SwiftUI-parity gate:
        // SwiftUI shows a disabled control's help, and explaining why a control
        // is unavailable is most of what help text is for. The keyboard half
        // still cannot reach one, because a disabled control does not register
        // with the focus system and so has nothing to reveal.
        guard !context.isMeasuring, let tooltips = context.environment.tooltipState else { return buffer }
        // Counted whatever the trigger, `.never` included: the Help menu's
        // Show Tooltips must stay enabled to turn them back on.
        tooltips.noteHelpDrawn(in: context)
        guard context.environment.tooltipTrigger != .never,
            let dispatcher = context.environment.mouseEventDispatcher
        else {
            return buffer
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
                let arrival = dispatcher.map { Int64(bitPattern: $0.nowNanos()) } ?? FrameClock.nowNanos
                tooltips.hovering(
                    captured, owner: owner, handlerID: idBox.id, nowNanos: arrival,
                    style: capturedStyle, delaySeconds: capturedDelay)
                // This view is the candidate now, which is tooltip-session
                // state no memo keys on: a row memoized above it was served as
                // it was stored, so nothing asked for the wake at the end of
                // the delay — the loop slept past it — and no popover was
                // attached when a frame came anyway. So its own buffers and
                // those containing it are dropped, and the view draws on the
                // next frame, which an arrival always asks for, and asks for
                // its wake. Its sizes are kept: a candidate moves no cell, since
                // the popover is an overlay and the status-bar tooltip is drawn
                // at the root. Dropped as a `@State` write drops a view, sizes
                // and all, an arrival sent every windowed stack in the app
                // back to re-measure its widest row. Applied at once, as
                // a focus move is: events arrive on the main actor, between
                // frames. Nothing is stored while the tooltip is pending (the
                // wake is a side effect) or up (a popover is an overlay), so
                // its leaving needs no report.
                drawing.changed()
                return true
            case .exited:
                tooltips.leaving(captured, owner: owner)
                // Under `.always` the panel IS stored, ranked first for the
                // pointer (`TooltipState.placementRank`), so its leaving is a
                // change to report, as the arrival was.
                if trigger.showsEverything { drawing.changed() }
                return true
            default:
                // Claim nothing else, so clicks and the wheel still reach
                // whatever is underneath — `help(_:)` must not make a view
                // swallow gestures it did not have before.
                return false
            }
        }
        idBox.id = handlerID
        buffer.hitTestRegions += buffer.frameHitRegions(handlerID: handlerID)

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
            TooltipPopover.attach(
                text: text, to: &buffer, context: context, peerRank: tooltips.placementRank(of: text, owner: owner))
        } else if let showing = tooltips.resolved(nowNanos: context.environment.frameNowNanos),
            showing.style == .popover, showing.isPublished(by: owner, text: text)
        {
            TooltipPopover.attach(text: text, to: &buffer, context: context)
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
        return buffer
    }
}

/// A mutable cell for a handler id a closure needs before it exists.
private final class HandlerIDBox {
    var id: HitTestRegion.HandlerID?
}

// MARK: - Layoutable

@MainActor extension HelpModifier: Layoutable {
    /// Forwards measurement to the content — help text changes no layout. The
    /// child is measured with `helpText` set, so a control that reads it while
    /// measuring sees the same value it will render with.
    public func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        let text = resolvedText(in: context)
        let owner = "\(context.identity.path)#\(context.environmentApplicationDepth)"
        var childContext = context
        childContext.environmentApplicationDepth += 1
        childContext.environment.helpText = text
        childContext.environment.helpOwner = owner
        return measureChild(content, proposal: proposal, context: childContext)
    }
}

// MARK: - View Extension

extension View {
    /// Adds help text to this view, shown as a tooltip.
    ///
    /// The text appears when the pointer rests on the view for
    /// `View.tooltipDelay(_:)`, or when the view holds the keyboard focus and
    /// the reader presses the help key (`?` by default). It is presented either
    /// as a row in the status bar or as a popover attached to the control — the
    /// app's choice, through `View.tooltipStyle(_:)`.
    ///
    /// `View.tooltips(_:)` chooses when: ``TooltipTrigger/onFocus`` drops the
    /// help key requirement, so moving the focus through a page explains it.
    ///
    /// The view holding the focus is the control the help is written on or
    /// around, or a ``View/focusable(_:)`` view it is written inside or
    /// outside: `Canvas { … }.help("…").focusable()` shows its help for the
    /// help key as `.focusable().help("…")` does. Of a help on each side, the
    /// inner one shows, as under the pointer.
    ///
    /// ```swift
    /// Button("Rebuild") { rebuild() }
    ///     .help("Rebuild the index from scratch")
    /// ```
    ///
    /// > Note: `help(_:)` gives the view a hit region so the pointer can be
    /// > known to be over it. On a view that had none — a plain `Text` — that is
    /// > a small behavioural change to whatever sits underneath.
    ///
    /// - Parameter textKey: The key for the help text.
    nonisolated public func help(_ textKey: LocalizedStringKey) -> some View {
        HelpModifier(content: self, text: _LocalizedPlainText(textKey))
    }

    /// Adds help text to this view, displayed as written.
    ///
    /// Generic over `StringProtocol` AND disfavoured, both as SwiftUI declares
    /// it (`@_disfavoredOverload … help<S>(_ text: S) where S : StringProtocol`
    /// in the macOS SDK's interface): together they are what keeps a *literal*
    /// binding to the key overload above, so `.help("…")` is looked up as
    /// `Text("…")` is — see ``LocalizedStringKey``. Without the attribute the
    /// literal went to this overload and was shown as written, key and all.
    ///
    /// - Parameter text: The help text.
    @_disfavoredOverload
    nonisolated public func help<S: StringProtocol>(_ text: S) -> some View {
        HelpModifier(content: self, text: _LocalizedPlainText(String(text)))
    }

    /// Adds help text to this view, from a `Text`.
    ///
    /// SwiftUI's third overload. Only the string is used: a tooltip is drawn in
    /// the chrome's own styling in both presentations, so a `Text`'s colour or
    /// weight has nowhere to land.
    ///
    /// - Parameter text: The help text.
    nonisolated public func help(_ text: Text) -> some View {
        HelpModifier(content: self, text: _LocalizedPlainText(text.content, source: text.localization))
    }
}

// MARK: - Seeing Through the Wrapper (the READ direction)

/// Names its content so a container asking for a z-index or an alignment guide
/// can look through this wrapper instead of stopping at it. Read-only: it does
/// NOT conform to ``ContentRewrapping``, so nothing about it is distributed to
/// the members of multi-view content.
@MainActor extension HelpModifier: SingleContentWrapper {
    /// Its content's geometry is its own — its help text is published to its content, drawn as it is — so a guide
    /// inside it passes unmoved (``SingleContentWrapper/_keepsContentGeometry``).
    public static var _keepsContentGeometry: Bool { true }

    public var wrappedContent: Content { content }

    /// Its content's context: the help text it publishes (``SingleContentWrapper/wrappedContentContext(_:)``).
    public func wrappedContentContext(_ context: RenderContext) -> RenderContext? {
        let text = resolvedText(in: context)
        let owner = "\(context.identity.path)#\(context.environmentApplicationDepth)"
        var childContext = context
        childContext.environmentApplicationDepth += 1
        childContext.environment.helpText = text
        childContext.environment.helpOwner = owner
        return childContext
    }
}

/// Help on several views is each one's, as SwiftUI's modifier on a `Group`
/// reaches each member: hovering either member of `Group { a; b }.help("…")`
/// shows it, and an `HStack` lays the members side by side.
@MainActor extension HelpModifier: ContentRewrapping {
    public func rewrapping<V: View>(_ view: V) -> any View {
        HelpModifier<V>(content: view, text: text)
    }
}

/// Body deliberately empty: `ChildViewProvider` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension HelpModifier: ChildViewProvider where Content: ChildViewProvider {}

/// Help written on a form row is the help of the row the form lays out, which
/// keeps its place: SwiftUI's form keeps a row with help in it (measured).
@MainActor extension HelpModifier: FormRowRewrapping {
    package func rewrappingFormRow<V: View>(_ row: V) -> any View {
        HelpModifier<V>(content: row, text: text)
    }
}
