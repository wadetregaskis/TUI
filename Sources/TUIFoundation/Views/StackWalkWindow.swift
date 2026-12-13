//  🖥️ TUI — A Terminal UI framework for Swift
//  StackWalkWindow.swift
//
//  The rows around where a long walk for the focus ring stopped, kept in the
//  render cache. A walk past a long run of rows with nothing to focus
//  (`StackFocusReach.swift`, `StackEdgeFocusStop.swift`) draws every row it
//  passes only to look at it, and keeps none of them: kept, a Tab past
//  100,000 rows left 60,000 buffers for the next frame to free. But the few
//  rows just before the row it stops at, and a screen past it, are the ones
//  on screen when Tab lands there, and a short scroll away after. Those are
//  drawn once more, properly, and kept while the focus stands at either end
//  of the walk, so the frame Tab lands and a scroll of a screen either way
//  serve them.
//
//  Drawn again rather than kept from the walk, as the walk's drawing is not
//  the drawing the stack's band makes. It draws with no pointer dispatcher,
//  so a row with a tap or a drop target draws no region and files no
//  handler, yet nothing in it says not to store it: kept, it was served on
//  screen with its taps dead. It draws at the viewport's height, where the
//  band draws a row at its own, so its buffer would not be served to the
//  band anyway. And it keeps none of the state its rows made.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

// LAZY-WINDOW (owner, 2026-12-12, Q12): keep a screen or two either side of
// where the walk stops, drop the rest as it passes; no slicing the walk over
// frames.
/// The rows around where one walk for the focus ring stopped.
struct WalkWindow {
    /// The walk a window is of: a continuation past the probe's reach from
    /// the focused row (+1 down, −1 up), or the walk in from an edge.
    enum Source: Hashable {
        case far(Int)
        case edge(VerticalEdge)
    }

    /// A window's place among a stack's: its walk and where that set out
    /// from. Not the walk alone: the walk on from where Tab landed goes the
    /// same way, and the window of the walk that found where it landed is the
    /// one on screen.
    struct Key: Hashable {
        let source: Source
        let origin: Int?
    }

    /// The row the walk set out from, the focused row: kept while the focus
    /// is there or at ``stop``. `nil` for a walk in from an edge, whose focus
    /// was outside the stack.
    let origin: Int?
    /// The row before the first the walk looked at: the focused row, or one
    /// past an edge (−1, or the rows' count).
    let from: Int
    /// +1 for a walk down, −1 for one up.
    let direction: Int
    /// The row the walk stopped at, the one with something to focus.
    let stop: Int
    /// The identities of the rows kept, once drawn; `nil` until then.
    var rows: [ViewIdentity]?
    /// The stack's width and a row's height when the rows were drawn. A row
    /// is cached at the size it was drawn at, so a stack that has grown
    /// wider since (a wider row came into view) or whose rows are now another
    /// height draws them again.
    var drawnAt: (width: Int, extent: Int)?

    init(origin: Int?, from: Int, direction: Int, stop: Int) {
        self.origin = origin
        self.from = from
        self.direction = direction
        self.stop = stop
    }

    /// Whether the rows are worth keeping with the focus at `focused` (`nil`,
    /// outside the stack): at the walk's start, the next Tab goes to
    /// ``stop``, and at ``stop``, they are what is on screen or a scroll away.
    func isKept(focused: Int?) -> Bool {
        focused == stop || focused == origin
    }

    /// The rows kept, in order: up to `behind` of the rows the walk passed
    /// just before ``stop``, and up to `ahead` past it, within `count`.
    func ordinals(count: Int, behind: Int, ahead: Int) -> [Int] {
        if direction > 0 {
            let passed = max(from + 1, stop - behind, 0)..<stop
            let beyond = (stop + 1)..<max(stop + 1, min(count, stop + 1 + ahead))
            return Array(passed) + Array(beyond)
        }
        let beyond = max(0, stop - ahead)..<stop
        let passed = (stop + 1)..<max(stop + 1, min(from, stop + 1 + behind, count))
        return Array(beyond) + Array(passed)
    }
}

@MainActor extension _VStackCore {
    /// Notes the window of a walk just made for `source` from the focus at
    /// `origin` (`stop` `nil`: it found nothing, so there is none). A walk
    /// from the focus also lets go of the windows the focus there is at
    /// neither end of: here as well as where they are kept, so a stack that
    /// never keeps them, its rows not all one height, holds only a few. A
    /// walk in from an edge has no focus to go by, and there are only two
    /// edges.
    func noteWalkWindow(
        _ source: WalkWindow.Source, origin: Int?, from: Int, direction: Int, stop: Int?, state: StackWindowState
    ) {
        if let origin { state.walkWindows = state.walkWindows.filter { $0.value.isKept(focused: origin) } }
        state.walkWindows[WalkWindow.Key(source: source, origin: origin)] =
            stop.map { WalkWindow(origin: origin, from: from, direction: direction, stop: $0) }
    }

    /// Keeps the rows of this stack's walk windows (``StackWindowState/walkWindows``)
    /// in the render cache while the focus stands at either end of their
    /// walk: a window not yet drawn, or drawn at another size, is drawn now,
    /// each row the frame has not drawn already by `draw`, and every row of a
    /// drawn one is declared live, as a served row is, so the frame's prune
    /// keeps what is cached of it. The rows of a window the focus has left
    /// both ends of go at the frame's end, and the window with the next walk
    /// from the focus (``noteWalkWindow(_:origin:from:direction:stop:state:)``):
    /// not here, as a stack is drawn for more than the screen (a scroll view
    /// sizing its bars, a picture of where it was), and the focus such a
    /// drawing sees is not always the one on screen.
    ///
    /// - Parameters:
    ///   - focus: The focused row and the row the focus is on its way to, of
    ///     those in the stack: a key that moves the focus far off screen
    ///     names the row it goes to before the row has it.
    ///   - rows: How many rows the stack holds, and how many the viewport
    ///     shows: two screens of the rows the walk passed are kept, and one
    ///     past where it stopped.
    ///   - size: The stack's width and a row's height this frame.
    ///   - isDrawn: Whether the frame draws a row anyway.
    ///   - identity: A row's identity.
    ///   - draw: Draws a row so its buffer is stored as the band's would be.
    func keepWalkWindows(
        state: StackWindowState, focus: [Int], rows: (count: Int, perScreen: Int), size: (width: Int, extent: Int),
        isDrawn: (Int) -> Bool, identity: (Int) -> ViewIdentity, draw: (Int) -> Void, context: RenderContext
    ) {
        guard !state.walkWindows.isEmpty, let cache = context.renderCache, !context.isMeasuring,
            // Inside a draw nobody keeps, nothing drawn here could be stored.
            context.stateStorage?.isDrawingThrowaway != true
        else { return }
        for (key, var window) in state.walkWindows {
            // A walk of a screen or less, such as Tab into the stack from
            // above, passed no more rows than the screen the focus lands on
            // shows: its window would only add the screen past the stop,
            // drawn ahead of a scroll, which a stack does nowhere else.
            guard abs(window.stop - window.from) > rows.perScreen,
                focus.contains(where: { window.isKept(focused: $0) })
            else { continue }
            if let kept = window.rows, let drawnAt = window.drawnAt, drawnAt == size {
                for row in kept {
                    cache.markActive(row)
                    cache.retainSubtree(row)
                }
                continue
            }
            let ordinals = window.ordinals(count: rows.count, behind: 2 * rows.perScreen, ahead: rows.perScreen)
            for ordinal in ordinals where !isDrawn(ordinal) { draw(ordinal) }
            window.rows = ordinals.map(identity)
            window.drawnAt = size
            state.walkWindows[key] = window
        }
    }

    /// The context a walk window's row is drawn in: one whose buffer is the
    /// band's, but which registers nothing live but its pointer handlers. The
    /// row is drawn off screen, where nothing hits its regions. Its key
    /// handlers, its toolbar items and its `onAppear` go to throwaways
    /// instead, as a walk's do (``probeContext(_:)``), and a scratch focus
    /// manager hears any control in it, which keeps that row from being
    /// stored (`FocusRegistration.declareRegistration`): drawn there, it would
    /// show no focus.
    func walkWindowContext(_ context: RenderContext) -> RenderContext {
        var isolated = context.withThrowawayKeyChannels().withThrowawayLifecycle()
        let scratch = FocusManager()
        scratch.suppressesAutoFocus = true
        isolated.environment.focusManager = scratch
        isolated.environment.windowChrome = WindowChromeState()
        return isolated
    }

    /// The uniform path's walk windows
    /// (``keepWalkWindows(state:focus:rows:size:isDrawn:identity:draw:context:)``):
    /// each row the band and its grafts (`drawn`) did not draw is drawn as
    /// the band draws one, at its slot's extent and placed in the content's
    /// ramp, so its buffer is the one the band asks the cache for when it
    /// comes on screen. The context it is drawn in is made on the frame a
    /// window is drawn, not on each frame one is kept.
    func keepUniformWalkWindows(
        state: StackWindowState, focused: Int?, children: ChildViewCollection,
        drawn: (band: [UniformBandRow], grafted: [UniformBandRow]),
        geometry: (extent: Int, pitch: Int, width: Int, viewportHeight: Int, totalHeight: Int),
        proposal: ProposedViewSize, context: RenderContext
    ) {
        guard !state.walkWindows.isEmpty else { return }
        let (extent, pitch, width, viewportHeight, totalHeight) = geometry
        let pending = targetOrdinal(
            for: context.environment.focusManager?.pendingFocusID, children: children, state: state, context: context)
        var placement: ((Int, Int) -> RenderContext)?
        keepWalkWindows(
            state: state, focus: [focused, pending].compactMap { $0 },
            rows: (children.count, max(1, (viewportHeight + pitch - 1) / pitch)), size: (width, extent),
            isDrawn: { ordinal in
                drawn.band.contains { $0.ordinal == ordinal } || drawn.grafted.contains { $0.ordinal == ordinal }
            },
            identity: { children[$0].identity(under: context) },
            draw: { ordinal in
                let child = children[ordinal]
                let rowWidth =
                    context.placesChildren ? child.measure(proposal: proposal, context: context).width : width
                let place =
                    placement
                    ?? uniformRowPlacement(
                        walkWindowContext(context), width: width, pitch: pitch, totalHeight: totalHeight)
                placement = place
                // Under a tracker of its own, as the ring's probe is: this
                // drawing is not the stack's, and its scratch focus manager's
                // registrations, which keep a control's row unstored, must not
                // keep the memos above the stack from storing what it drew.
                _ = place(ordinal, rowWidth).withOffViewportFrameDemand { offViewport in
                    offViewport.withVolatileReadTracker(VolatileReadTracker()) {
                        uniformRowSlot(child, extent: extent, width: width, viewportHeight: viewportHeight, context: $0)
                    }
                }
            },
            context: context)
    }
}
