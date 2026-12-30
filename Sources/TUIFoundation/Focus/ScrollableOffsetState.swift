//  🖥️ TUI — A Terminal UI framework for Swift
//  ScrollableOffsetState.swift
//
//  Created by LAYERED.work
//  License: MIT

// MARK: - ScrollableOffsetState

/// The scroll-position arithmetic shared by
/// `ScrollViewHandler` and `ItemListHandler`.
///
/// The two handlers track the same shape of state — a scroll
/// offset, a viewport size, an extent that the offset is
/// clamped against — but measure that extent differently:
///
/// - `ScrollViewHandler` counts lines (`contentHeight`).
/// - `ItemListHandler` counts rows (`itemCount`).
///
/// This protocol abstracts over the difference by asking each
/// conformer to expose its extent via ``extent``. The
/// default-implementation members below — ``maxOffset``,
/// ``hasContentAbove``, ``hasContentBelow``, ``visibleRange``,
/// ``scroll(by:)``, ``clampScrollOffset()``,
/// ``handleWheelEvent(_:linesPerTick:)`` — then provide every
/// piece of scroll-offset behaviour both handlers were
/// previously open-coding. Conformers are class-typed because
/// both handlers are already classes (they conform to
/// ``Focusable``); the protocol inherits `AnyObject` so the
/// mutating default methods can write through `self` without
/// needing `mutating`.
package protocol ScrollableOffsetState: AnyObject {
    /// The first visible row (`ItemListHandler`) or line
    /// (`ScrollViewHandler`). Always in `0...maxOffset` after
    /// any of the helpers below have run.
    ///
    /// Not necessarily the offset the rows were DRAWN from — see
    /// ``drawnOffset``, and use that for anything the user is told or shown.
    var scrollOffset: Int { get set }

    /// How far one page-sized jump moves, in whatever unit this conformer's
    /// ``scrollFine(by:)`` steps in.
    ///
    /// **One screenful, no overlap**: the row that was one past the bottom
    /// becomes the top. Every pager in TUI uses this — the focused-scrollable
    /// keys, a `ScrollView`'s own keys, the List/Table focus cursor, and both
    /// mid-drag navigators. They are deliberately not allowed their own idea of
    /// a page; two of them once carried a `viewportHeight - 1` of their own and
    /// the only thing it produced was a Backlog that needed two Page Downs to
    /// cross six rows.
    ///
    /// Two traps live here, which is why this is a member rather than arithmetic
    /// at the call sites:
    ///
    /// - **Unit.** ``scrollFine(by:)`` steps ROWS under `.viewAligned` (whole-row
    ///   steps) and LINES otherwise. A page expressed in rows and handed to the line
    ///   stepper moves a fraction of a screen over multi-line rows. Conformers
    ///   answer in their own unit.
    /// - **Staleness.** `viewportHeight` is written during render, and the app
    ///   drains up to 128 input events between renders (see `App.swift`), so a
    ///   held Page Down sees one value for every repeat. The visible row count
    ///   is not constant — it shrinks by a line when an "▲ N more" indicator
    ///   appears — so a page measured from a stale viewport SKIPS a row on the
    ///   press that leaves the top edge. Conformers whose count varies must
    ///   compute it from the current offset, not read the last frame's.
    ///
    /// The default is ``viewportHeight``, which is correct for a conformer whose
    /// viewport does not change size as it scrolls — every one of them but
    /// `ItemListHandler`.
    var pageDistance: Int { get }

    /// The offset the viewport was last drawn FROM, which near the top edge is
    /// not always ``scrollOffset``.
    ///
    /// A viewport one line down from the top draws from the top anyway, because
    /// announcing that one hidden line ("▲ 1 more row above") costs the very
    /// line it reports. `ScrollWindowOrigin.absorbing` resolves that per frame
    /// without touching the offset, so offsets 0 and 1 can draw the SAME
    /// PICTURE. `ItemListHandler.settleRestingOffset` normally collapses the
    /// duplicate by snapping 1 down to 0 — but not while a drag is being
    /// steered, because stepping needs 1 to be a distinct position it can pass
    /// through (snapping it back stalled a mid-drag Down key at 0↔1 forever).
    ///
    /// So for the length of a drag, two offsets mean one picture, and anything
    /// derived from the offset must choose which it means:
    ///
    /// - **Counting and paging** describe what the user SEES → ``drawnOffset``.
    ///   See ``pageDelta(_:)``, and `ItemListHandler.rowsBelow`.
    /// - **Stepping** moves the position itself → ``scrollOffset``. A step
    ///   measured from the drawn origin could never leave the phantom.
    ///
    /// Defaults to ``scrollOffset`` for conformers that never absorb, which is
    /// every one of them but `ItemListHandler` — a `ScrollView` scrolls by
    /// line, so it has no whole row to hide in the first place.
    var drawnOffset: Int { get }

    /// The number of rows / lines visible in the viewport.
    var viewportHeight: Int { get }

    /// The total extent: row count for
    /// `ItemListHandler`, line count for
    /// `ScrollViewHandler`. Read by every predicate below.
    var extent: Int { get }

    /// While a scrollbar thumb is being dragged, the offset (in cells) of the grab
    /// point within the thumb; `nil` when no drag is in progress. Lives on the
    /// persistent handler so it survives the render between the press and the
    /// drag/release that the mouse dispatcher routes back to the same handler.
    var scrollbarDragGrab: Int? { get set }

    /// While a scrollbar arrow (or a `.page`-mode track) is held, the repeat action
    /// to apply on each tick; `nil` when nothing is held. Lives on the persistent
    /// handler so the bar's owner can drive it from the render loop across frames.
    var scrollbarRepeat: ScrollbarRepeat? { get set }

    /// Grace-period state for wheel chaining at this scroller's edges — see
    /// `WheelEdgeHold` and ``handleWheelEvent(_:linesPerTick:)``.
    var wheelEdgeHold: WheelEdgeHold { get set }

    /// How far past an edge this viewport is currently pushed, and the allowance
    /// bounding it. See ``TUI/View/scrollOverscroll(top:bottom:)``. Zero
    /// throughout unless an allowance is configured, so every scrollable that
    /// does not opt in behaves exactly as before.
    var overscrollState: ScrollOverscrollState { get set }

    /// The programmatic scroll this viewport is gliding through, or `nil` —
    /// always, unless a request was made inside an animation. A distance
    /// beside the offset, never a second offset: see `ScrollGlide`. Stepped
    /// once a frame by the render (`advanceGlide(viewport:context:)`), as the
    /// overscroll spring-back is.
    var glide: ScrollGlide? { get set }

    /// Whether drag auto-scroll is currently driving this viewport — set and
    /// cleared by `DragAndDropSession.driveAutoScroll(nowNanos:)`.
    ///
    /// A scroll position that is being *driven* is not a resting position, and
    /// views that tidy up where the viewport comes to rest have to leave it
    /// alone until the gesture ends (see `_ListCore`'s offset-1 snap).
    var isAutoScrolling: Bool { get set }

    /// Whether the **user** may move this viewport — `false` under
    /// ``TUI/View/scrollDisabled(_:)``, captured from the environment each
    /// render so event-time code can read it.
    ///
    /// It gates *gestures* only. Every programmatic move — a `scrollTo` seek, an
    /// anchor hold, the reveal that keeps a focused control on screen, the clamp
    /// that runs after the data shrank — goes through ``scroll(by:)`` /
    /// ``scrollOffset`` directly and is deliberately unaffected.
    var isScrollEnabled: Bool { get set }

    /// The scrollbar cell the pointer is over, bar-relative, or `nil` when it
    /// is elsewhere.
    ///
    /// Written by the bar's mouse handler and read by its renderer, so the
    /// arrow or thumb under the pointer can answer it. Lives on the scrollable
    /// rather than beside the bar because the bar is drawn fresh every frame
    /// and the pointer does not move with it.
    var hoveredBarCell: Int? { get set }

    /// The bound ``TUI/View/anchorPosition(_:)`` override, captured from the
    /// environment during render so a *user* scroll can release it at event
    /// time (when the environment is out of reach). `nil` when the app bound
    /// nothing. See ``releaseAnchorOnUserScroll()``.
    var anchorPositionBinding: Binding<ScrollAnchor<AnyHashable>?>? { get set }

    // The deferred question: "Scroll anchoring" §3.2.
    /// The edge this scrollable *declared* (`defaultScrollAnchor`), or `nil` when
    /// it declared none — Row and Window name no edge.
    ///
    /// Deliberately typed with the public ``ScrollAnchor`` rather than the
    /// resolved-policy enum, which stays internal until the deferred
    /// "read-only effective mode" question is actually asked. The shared
    /// user-scroll path needs only this much: whether an edge it is about to
    /// engage is the one already declared, in which case engaging means writing
    /// `nil` ("no departure") rather than the edge.
    var declaredEdgeAnchor: ScrollAnchor<AnyHashable>? { get }

    /// The largest valid ``scrollOffset`` for the current extent and viewport.
    ///
    /// A protocol *requirement* (with the obvious `extent - viewportHeight`
    /// default below) so a conformer whose rows and viewport are measured in
    /// different units can supply the exact bound — `ItemListHandler` counts
    /// its extent in rows but its viewport can be lines when rows span
    /// multiple lines, and the default's mixed-unit subtraction caps the
    /// offset far short of the true bottom. Every helper in the extension
    /// (``clampScrollOffset()``, wheel scrolling, the scrollbar arithmetic)
    /// dispatches through this requirement, so an override applies uniformly.
    var maxOffset: Int { get }

    /// ``maxOffset``, resolved precisely enough to clamp `offset`.
    ///
    /// A requirement for the one conformer whose bound is expensive to know
    /// exactly: `ItemListHandler` finds the last row-aligned top by walking
    /// real row heights back from the tail, and short-circuits to a cheap
    /// UNDER-estimate for any offset that could not reach it — so a *jump* has
    /// to say where it is going, or it is clamped by a bound computed for
    /// somewhere else and lands short of the bottom. (That was End and Page
    /// Down needing two presses to arrive.) Every other conformer's bound is
    /// arithmetic, and takes the default: ``maxOffset``, whatever was asked.
    ///
    /// A requirement rather than an extension method so it dispatches through
    /// `any ScrollableOffsetState` — the mid-drag navigators move whatever the
    /// pointer is over, which is resolved as an existential.
    func resolvedMaxOffset(reaching offset: Int) -> Int

    /// Moves the scroll position by `delta` *fine* steps — the unit a wheel
    /// tick or scrollbar arrow click moves — returning whether the viewport
    /// actually moved.
    ///
    /// A requirement (defaulted to ``scroll(by:)``, one row/line per step) so
    /// a conformer with a finer unit than its offset can interpose:
    /// `ItemListHandler` under ``ScrollGranularity/line`` (the default) steps by terminal
    /// LINES through multi-line rows — its row-based ``scrollOffset`` plus a
    /// top clip — while offset, extent and ``maxOffset`` stay row-based (an
    /// O(1) model even for 50k-row lists). The wheel path dispatches through
    /// this requirement, so the override applies to every wheel event.
    @discardableResult
    func scrollFine(by delta: Int) -> Bool

    /// Jumps to an absolute offset — the Home / End of a scrollable, and the
    /// only mover that must also discard any *partial* scroll within a row.
    ///
    /// A requirement rather than an extension method so it dispatches through
    /// `any ScrollableOffsetState`: mid-drag navigators move whatever the
    /// pointer is over, which is resolved as an existential.
    func scrollToOffset(_ offset: Int)

    // User-side restore: "Scroll anchoring" §1.3.
    /// A **user** jump to the very top — Home. Engages the top edge anchor
    /// (deliberately travelling to an edge is the clearest request to sit at
    /// it) and drops any overscroll excursion.
    ///
    /// A requirement (with the obvious default) so a conformer with extra
    /// tail state — `ScrollViewHandler`'s `seekingTail` — can interpose,
    /// and so it dispatches through `any ScrollableOffsetState`.
    func userScrollToTop()

    /// A **user** jump to the very bottom — End. Engages the bottom edge
    /// anchor and drops any overscroll excursion. See ``userScrollToTop()``.
    func userScrollToBottom()

    /// Hears that the person using the app scrolled this viewport — the wheel,
    /// the keys, the scrollbar, a drag's auto-scroll — as opposed to code.
    ///
    /// Called from the paths only a user scroll takes
    /// (``releaseAnchorOnUserScroll()``, the edge engage that Home, End and a
    /// push past an edge make, and the horizontal wheel), so a conformer that
    /// tells user scrolls from programmatic ones — `ScrollViewHandler`, for
    /// `ScrollPosition.isPositionedByUser` — hears all of them at one place.
    /// A requirement so it dispatches to that conformer; the default does
    /// nothing.
    func noteUserScroll()

    /// The step a user scroll of `delta` fine steps takes under this
    /// scrollable's scroll target behaviour (``TUI/View/scrollTargetBehavior(_:)``)
    /// — `delta` itself where there is none, which is every scrollable but one
    /// given a behaviour.
    ///
    /// Asked by ``userScrollFine(by:)``, the path every user step takes — the
    /// wheel, the arrow and page keys, the scrollbar's arrows, the "N more"
    /// lines — and by the horizontal wheel. A terminal's scroll gestures end
    /// at every step, so each is a gesture of its own: where it would land is
    /// the behaviour's proposed target, and where the behaviour puts it is
    /// where it lands. A requirement so it dispatches to the conformer that has
    /// a behaviour to ask.
    func userScrollStep(_ delta: Int) -> Int

    /// Settles a user scroll that ended where it is — a dragged scrollbar
    /// thumb released, a held page track let go — under this scrollable's
    /// scroll target behaviour, as a gesture with no velocity. The default
    /// does nothing.
    func settleUserScroll()

    /// The offset of this scrollable's OTHER axis, for a step to tell whether
    /// it moved: a scroll target behaviour lands a target on both axes, so a
    /// step along one (``userScrollStep(_:)``) can move the other — a two-axis
    /// `.paging` view settles its rows when a Left key pages its columns. Such
    /// a step is a scroll of this view, consumed and recorded like any other,
    /// though this axis did not move. The default, `0`, is a scrollable with
    /// one axis.
    var acrossScrollOffset: Int { get }
}

// MARK: - Generic single-axis scroll state

/// A plain one-axis scroll position, used for the *horizontal* axis of a
/// ``ScrollView`` (vertical scrolling lives on `ScrollViewHandler` itself).
///
/// `ScrollableOffsetState`'s vocabulary is vertical-leaning (`viewportHeight`,
/// `scrollOffset`) but axis-agnostic: for a horizontal axis read `viewportHeight`
/// as the viewport *width* and `extent` as the content *width*, both in columns.
/// Conforming gives the scrollbar renderer, the mouse interaction, and auto-repeat
/// to this axis for free.
package final class ScrollAxis: ScrollableOffsetState, ScrollbarDragExtentHolding {
    package var scrollOffset: Int = 0
    /// The viewport size along this axis (columns, for a horizontal axis).
    package var viewportHeight: Int = 0
    /// The content size along this axis (columns, for a horizontal axis).
    package var extent: Int = 0
    package var scrollbarDragGrab: Int?
    package var scrollbarDragExtent: Int?
    package var scrollbarDragStart: ScrollbarDragStart?
    package var scrollbarRepeat: ScrollbarRepeat?
    package var wheelEdgeHold = WheelEdgeHold()
    /// Overscroll excursion + allowance (`ScrollableOffsetState`).
    package var overscrollState = ScrollOverscrollState()
    /// The glide in flight (`ScrollableOffsetState`): a column `scrollTo`,
    /// or a ``ScrollPosition``'s `x` or leading or trailing edge, made inside
    /// an animation. Stepped by the owning scroll view's render.
    package var glide: ScrollGlide?
    /// Drag auto-scroll drive flag (`ScrollableOffsetState`).
    package var isAutoScrolling = false
    /// Whether the user may scroll this axis (`ScrollableOffsetState`).
    package var isScrollEnabled = true

    // See Documentation/Layout and scrolling/Scroll anchoring.md §6.
    /// The first row a pop-up menu showed where the person left it, kept apart
    /// from the row a smaller window forced while following the highlight, so
    /// a terminal shrunk and grown again under an open menu shows the same
    /// rows (`DropdownMenuRenderer.popup`). Unused
    /// on a scroll view's horizontal axis.
    package var chosenRows = ChosenPosition<HighlightedRowsChoice, Int>()

    /// The scrollbar cell under the pointer (`ScrollableOffsetState`).
    package var hoveredBarCell: Int?
    /// A horizontal axis is never anchored (anchoring is a vertical, row-wise
    /// notion), so this stays `nil`.
    package var anchorPositionBinding: Binding<ScrollAnchor<AnyHashable>?>?
    /// …and it therefore declares no edge either.
    package var declaredEdgeAnchor: ScrollAnchor<AnyHashable>? { nil }

    /// Who hears this axis's user scrolls: the owning `ScrollViewHandler`,
    /// whose own user-scroll record (``noteUserScroll()``) covers both of its
    /// axes, or a text editor's handler, which stops following its caret. Weakly
    /// held by the closure the handler installs.
    package var onUserScroll: (() -> Void)?

    /// Passes a user scroll of this axis on to the owning handler.
    package func noteUserScroll() { onUserScroll?() }

    /// Asks the owning handler, which holds the scroll target behaviour for
    /// both of its axes, where a step of this axis lands. Weakly held by the
    /// closure the handler installs, like ``onUserScroll``.
    var stepTargeting: ((Int) -> Int)?

    /// Asks the owning handler to settle both axes — see ``stepTargeting``.
    var settleTargeting: (() -> Void)?

    /// The step a user scroll of this axis takes (`ScrollableOffsetState`).
    package func userScrollStep(_ delta: Int) -> Int { stepTargeting?(delta) ?? delta }

    /// Settles a user scroll of this axis (`ScrollableOffsetState`).
    package func settleUserScroll() { settleTargeting?() }

    /// Reads the owning handler's vertical offset — see ``stepTargeting``.
    var acrossOffset: (() -> Int)?

    /// The owning handler's vertical offset (`ScrollableOffsetState`).
    package var acrossScrollOffset: Int { acrossOffset?() ?? 0 }

    /// A fresh axis: parked at offset 0, with no measurements yet.
    ///
    /// Every extent here is filled in by the owning ``ScrollView`` as it
    /// renders — a newly-made axis reports content that fits, so nothing
    /// scrolls and no bar is drawn until the first real measurement arrives.
    package init() {}
}

// MARK: - Wheel edge grace period

/// Per-scroller state for the wheel-chaining grace period.
///
/// Hitting a nested scroller's edge mid-scroll used to chain the very next
/// wheel tick to the parent — so finishing a scroll to the bottom of an inner
/// list would fling the whole page. Instead, the first blocked tick at an
/// edge starts a grace period (`delayNanos`, from the
/// ``View/scrollChainingDelay(_:)`` environment; default 2 seconds):
/// blocked ticks within it are consumed silently, and only once it expires do
/// they chain to the enclosing scroller. Any successful scroll re-arms the
/// grace for the next edge hit. A scroller with nothing to scroll never
/// traps the wheel at all.
package struct WheelEdgeHold {
    /// When the current run of blocked-at-edge wheel ticks began, or `nil`
    /// when the last wheel event moved the viewport.
    var arrivalNanos: UInt64?

    /// The grace duration in nanoseconds; 0 chains immediately (the original
    /// behaviour). Synced from the environment by the owning view each frame.
    package var delayNanos: UInt64 = EnvironmentValues.ScrollChainingDelayKey.defaultValue.clampedNanoseconds

    /// Monotonic clock, injectable for tests. The owning view sets it each
    /// frame to the clock wheel ticks arrive on (``adopt(_:)``).
    var nowNanos: () -> UInt64 = { MonotonicClock.nowNanoseconds }

    /// How many lines a tick scrolls: the person's setting
    /// (``EnvironmentValues/mouseWheelScrollLines``), as of the last frame.
    package var linesPerTick = ViewConstants.mouseWheelScrollLines

    /// A hold that has not yet seen a blocked tick, with the default grace.
    ///

    /// The owning view overwrites the grace period from
    /// ``View/scrollChainingDelay(_:)`` on every frame, so this initial value
    /// only governs a scroller rendered before any environment reaches it.
    package init() {}

    /// Takes this frame's grace period from ``View/scrollChainingDelay(_:)``,
    /// and the clock to time it on from the app's mouse event dispatcher: the
    /// clock a tick's arrival is read on. In a running app that is the
    /// monotonic clock this starts with; in a `TestApp` it is the test's own,
    /// which moves only when the test says. Timed on the real clock instead, a
    /// test could not chain the wheel out of a list at all, two seconds never
    /// passing between its ticks, and advancing its clock changed nothing.
    package mutating func adopt(_ environment: EnvironmentValues) {
        delayNanos = environment.scrollChainingDelay.clampedNanoseconds
        linesPerTick = environment.mouseWheelScrollLines
        if let dispatcher = environment.mouseEventDispatcher { nowNanos = dispatcher.nowNanos }
    }
}

// MARK: - Default arithmetic

extension ScrollableOffsetState {
    /// The scrollbar cell to draw lifted: ``hoveredBarCell``, or `nil` where
    /// the user may not scroll, as a bar that moves nothing is no control. The
    /// cell can outlast a `scrollDisabled(_:)` turned on under a pointer that
    /// has not moved since.
    package var liftedBarCell: Int? { isScrollEnabled ? hoveredBarCell : nil }

    /// The default ``maxOffset``: uniform units (rows-and-rows, or
    /// lines-and-lines). Zero when the content already fits entirely.
    package var maxOffset: Int {
        max(0, extent - viewportHeight)
    }

    /// The default ``resolvedMaxOffset(reaching:)``: the bound is arithmetic,
    /// so where the caller is headed makes no difference to it.
    package func resolvedMaxOffset(reaching offset: Int) -> Int { maxOffset }

    /// No one to tell: see the requirement.
    package func noteUserScroll() {}

    /// No behaviour: a step lands where it would. See the requirement.
    package func userScrollStep(_ delta: Int) -> Int { delta }

    /// No behaviour: nothing to settle. See the requirement.
    package func settleUserScroll() {}

    /// One axis: nothing across it to move. See the requirement.
    package var acrossScrollOffset: Int { 0 }

    /// ``maxOffset``, resolved exactly — the bottom, whatever it costs to find.
    ///
    /// What "scroll to the end" means, and the value to clamp against when a
    /// mover has no particular target short of the tail. On every conformer but
    /// `ItemListHandler` this is just ``maxOffset``.
    package var settledMaxOffset: Int { resolvedMaxOffset(reaching: .max) }

    /// Whether there is content above the visible viewport —
    /// equivalent to "is the up-arrow indicator warranted right
    /// now?".
    package var hasContentAbove: Bool {
        scrollOffset > 0
    }

    /// Whether there is content below the visible viewport.
    ///
    /// The "▼ N more" indicator's predicate, and an INDICATOR question: it is
    /// about the content, and `ItemListHandler` shadows it to count the data
    /// rather than the line a hovering drag borrowed. To ask whether the
    /// viewport may still MOVE, ask ``canScrollForward`` — the two are the same
    /// number only where every row is one unit tall.
    package var hasContentBelow: Bool {
        scrollOffset + viewportHeight < extent
    }

    // Commit 663d98cc took the mixed-unit subtraction out of `scroll(by:)`.
    /// Whether a forward step would move this viewport at all.
    ///
    /// **Not ``hasContentBelow``**, which is the indicator's question. This is
    /// the BOUND's, asked through ``resolvedMaxOffset(reaching:)`` — a protocol
    /// requirement, so a conformer that walks real row heights answers it, and a
    /// caller holding `any ScrollableOffsetState` gets that answer rather than
    /// the uniform-unit arithmetic.
    ///
    /// The distinction is not academic: `ItemListHandler.extent` counts ROWS
    /// while its ``viewportHeight`` counts the rows actually on screen, and the
    /// row straddling the bottom edge IS on screen — so `scrollOffset +
    /// viewportHeight < extent` reads `0 + 6 < 6` for six two-line rows in an
    /// 11-line area while ``maxOffset`` names an offset at which the last row is
    /// whole. ``scroll(by:)`` no longer makes that mixed-unit subtraction;
    /// the drag auto-scroller was asking it in a different
    /// spelling, and could not reach the tail or the landing slot past it.
    ///
    /// For every conformer but `ItemListHandler` the two expressions are
    /// literally equal (`maxOffset` is `extent - viewportHeight`), which is why
    /// this went unnoticed.
    package var canScrollForward: Bool { scrollOffset < maxOffset }

    /// The number of rows / lines above the visible viewport.
    /// Zero when ``hasContentAbove`` is `false`. Used to
    /// populate the count in the "N more above" indicator.
    package var rowsAbove: Int { scrollOffset }

    /// The number of rows / lines below the visible viewport.
    /// Zero when ``hasContentBelow`` is `false`. Used to
    /// populate the count in the "N more below" indicator.
    package var rowsBelow: Int {
        max(0, extent - (scrollOffset + viewportHeight))
    }

    /// The half-open range of indices currently visible — rows
    /// for `ItemListHandler`, lines for `ScrollViewHandler`.
    ///
    /// Total for ANY state, not just clamped state: the persistent
    /// ``scrollOffset`` outlives the data it was clamped against (rows can be
    /// added or removed between frames, and a measure pass deliberately skips
    /// the viewport-dependent clamp), so this must not assume
    /// `scrollOffset < extent`. A stale offset is bounded to the last
    /// row/line here — building `scrollOffset..<min(extent, …)` raw would
    /// construct an inverted range (e.g. `1300..<2`) and trap.
    package var visibleRange: Range<Int> {
        guard extent > 0 else { return 0..<0 }
        let start = max(0, min(scrollOffset, extent - 1))
        let end = min(extent, start + max(0, viewportHeight))
        return start..<end
    }

    /// Moves the scroll position by `delta`. Negative scrolls
    /// up, positive scrolls down. Clamped to `0...maxOffset`,
    /// no-op when the content already fits the viewport
    /// entirely.
    /// One screenful, in this conformer's own stepping unit. See the protocol
    /// requirement — overriding is for viewports that change size as they
    /// scroll, or that step lines rather than rows.
    package var pageDistance: Int { max(1, viewportHeight) }

    /// The offset the rows were drawn from — ``scrollOffset`` unless the
    /// conformer overrides it. See the protocol requirement for why they can
    /// differ.
    package var drawnOffset: Int { scrollOffset }

    /// Re-bases a **page-sized** delta on ``drawnOffset``, so a page moves the
    /// PICTURE by a page rather than the offset by a page.
    ///
    /// Near the top edge those differ. Offsets 0 and 1 can draw identically
    /// (see ``drawnOffset``), and during a drag both are reachable — Home lands
    /// on 0, Page Up lands on 1. Without this, one Page Down from a screen that
    /// LOOKS like the top went two rows or three depending on which key got you
    /// there, which is indistinguishable from a bug because the two screens are
    /// indistinguishable, full stop.
    ///
    /// `scrollOffset + pageDelta(d) == drawnOffset + d`, and outside the absorb
    /// window that is just `scrollOffset + d`.
    ///
    /// **Only for page-sized jumps.** A single step must NOT be re-based: from
    /// a phantom offset of 1 it would compute `0 + 1 = 1` and never move, which
    /// is precisely the stall that keeping 1 reachable exists to avoid. Home
    /// and End need it no more than steps do — they name absolute positions, so
    /// there is no departure point to re-base.
    package func pageDelta(_ delta: Int) -> Int {
        let rebased = delta + (drawnOffset - scrollOffset)
        // Never re-base a jump into a no-op or a reversal. In a viewport with
        // room for one row the page IS one, and subtracting the absorbed row
        // left zero — Page Down went dead one row from the top, forever. A
        // page that cannot be honoured exactly still has to move.
        return rebased.signum() == delta.signum() ? rebased : delta
    }

    /// Moves the viewport by `delta` lines, clamped to the scrollable range.
    ///
    /// Positive scrolls toward the end, negative toward the start. The clamp
    /// is applied at the *destination*, so a page-sized step lands exactly on
    /// the last screenful rather than stopping short of it — see
    /// ``pageDelta(_:)``, which relies on that to keep Page Down working one
    /// row from the top.
    ///
    /// Does nothing when there is nothing to scroll: a zero delta, an unmeasured
    /// viewport, or content that fits.
    ///
    /// "Content that fits" is ``maxOffset`` being zero — NOT
    /// `extent > viewportHeight`, which is what this asked until a row-granularity
    /// list went dead at the top. That subtraction mixes units on
    /// `ItemListHandler`: its ``viewportHeight`` counts the row STRADDLING the
    /// viewport's bottom edge as visible (the window rule admits it and the
    /// renderer clips its tail), so a list whose window covers every row reads
    /// `extent == viewportHeight` while ``maxOffset``, walked from real row
    /// heights, still names an offset at which that row is whole. Under
    /// `.viewAligned`'s whole-row steps — whose every step comes through here — the wheel,
    /// the scrollbar's arrows and its page-track were all dead at offset 0, and the
    /// clipped row's tail unreachable by pointer.
    ///
    /// Asking the bound is also the SAME spelling as every other "can this move?"
    /// test: ``userScrollFine(by:)``'s blocked case, `ItemListHandler.scrollFine(by:)`
    /// and the wheel's edge hold all ask `maxOffset > 0`. It is not free, and the
    /// tempting claim that it is would be wrong in the commonest case: for a list
    /// whose content fits, the cheap floor is 0 and the offset is 0, so the row
    /// walk runs on every tick that will end up chaining to the enclosing
    /// scroller. It is not a NEW cost, which is the actual argument — the
    /// line-granularity step already evaluates this bound unconditionally, so
    /// under the default granularity a fitting list already walks — and the walk
    /// is at most `contentHeight` `rowHeight` calls over rows the frame has
    /// already materialised.
    ///
    /// - Parameter delta: Lines to move by.
    package func scroll(by delta: Int) {
        guard delta != 0,
              viewportHeight > 0,
              maxOffset > 0
        else { return }
        // Clamped against the bound *at the destination*, not at the departure
        // — a page-sized step reaches the tail in one go, and asking about
        // where it started would stop it short of the bottom.
        let target = scrollOffset + delta
        scrollOffset = max(0, min(resolvedMaxOffset(reaching: target), target))
    }

    /// Jumps to an absolute offset, clamped to the valid range. A conformer
    /// with a sub-row scroll unit overrides this to discard it too.
    package func scrollToOffset(_ offset: Int) {
        scrollOffset = max(0, min(resolvedMaxOffset(reaching: offset), offset))
    }

    /// Clamps ``scrollOffset`` to the current valid range.
    ///
    /// Used by callers after mutating ``extent`` or
    /// ``viewportHeight`` so that, e.g., a search field that
    /// narrows the visible items doesn't leave the viewport
    /// pointing past the end of the new shorter list. This is
    /// a bounds check, not a focus-tracking clamp — see
    /// `ItemListHandler.ensureFocusedItemVisible()` for the
    /// focus-driven variant.
    package func clampScrollOffset() {
        scrollOffset = max(0, min(maxOffset, scrollOffset))
    }

    /// The default fine step: one offset unit, via ``scroll(by:)``.
    @discardableResult
    package func scrollFine(by delta: Int) -> Bool {
        let before = scrollOffset
        scroll(by: delta)
        return scrollOffset != before
    }

    // The shadow anchor and sticky edges: "Scroll anchoring" §1.2 and §1.3.
    /// A **user** fine step: like ``scrollFine(by:)``, but it also unwinds and
    /// extends the overscroll excursion (see
    /// ``TUI/View/scrollOverscroll(top:bottom:)``).
    ///
    /// Three cases, in order:
    ///
    /// 1. **Unwinding.** A step back toward the content returns from the
    ///    excursion before the content itself moves — so coming out of an
    ///    overscroll always lands on the edge, never skips past it. Any part of
    ///    the step left over after the excursion reaches zero scrolls normally.
    /// 2. **Ordinary movement**, unchanged.
    /// 3. **Blocked at an edge**, so the step is spent on the allowance there.
    ///
    /// The ordering is what gives sticky edges their graze-versus-push
    /// distinction for free: a step that merely *reaches* the edge is consumed by case 2, and
    /// only the next one — which case 2 can no longer satisfy — pushes past. A
    /// scroll that happens to land on the edge therefore never overscrolls, and
    /// pushing into the excursion is unambiguously deliberate.
    ///
    /// With no allowance configured (the default) case 3 moves nothing, so the
    /// *scrolling* here is exactly ``scrollFine(by:)``.
    ///
    /// This is also the one place that maintains the shadow anchor, so every
    /// user-scroll entry point gets the same rule and none can drift:
    /// ordinary movement **releases** to `.window`, and reaching case 3 —
    /// a step the content could not absorb — **engages** that edge (sticky
    /// edges). Case 3 is exactly the spec's "deliberate push": the step
    /// that merely reached the edge was spent by case 2, so a graze can never
    /// stick. Note the engage happens whether or not an overscroll allowance
    /// exists — being blocked at the edge is the signal, and the excursion is
    /// only how far the push is then allowed to show.
    ///
    /// - Returns: Whether the step was spent on this scrollable — it moved
    ///   (along this axis or, landed by a scroll target behaviour, across it),
    ///   it pushed into an allowance, or a behaviour held it short of an edge —
    ///   rather than blocked at an edge, which is what lets the wheel chain to
    ///   an enclosing scroller.
    @discardableResult
    package func userScrollFine(by delta: Int) -> Bool {
        guard delta != 0 else { return false }
        let excursion = overscrollState.excursion

        // 1. Returning from an excursion.
        if excursion != 0, (excursion < 0) == (delta > 0) {
            let unwind = min(abs(delta), abs(excursion))
            overscrollState.excursion = excursion + (delta > 0 ? unwind : -unwind)
            // Still scrolling: a sprung bounce waits until the steps stop.
            overscrollState.notePush()
            let leftover = delta > 0 ? delta - unwind : delta + unwind
            if leftover != 0 { scrollFine(by: leftover) }
            releaseAnchorOnUserScroll()
            return true
        }

        // 2. Ordinary movement, landed where the scroll target behaviour puts
        //    it — on this axis, and maybe across it.
        let across = acrossScrollOffset
        let step = userScrollStep(delta)
        if step != 0, scrollFine(by: step) {
            releaseAnchorOnUserScroll()
            return true
        }
        // Moved across only: a scroll of this view all the same, and spent here.
        // This axis did not leave its edge or its anchor, so neither is touched.
        if acrossScrollOffset != across {
            noteUserScroll()
            return true
        }
        // A behaviour that held the view, short of the edge the step was moving
        // toward, moved nothing and pushed nothing: there is no edge to engage
        // or overscroll there. The step is spent here all the same — the view
        // is not at an edge, so it is not one for an enclosing scroller to take
        // over. With no behaviour the step is `delta`, and this is not asked.
        if heldShortOfEdge(step: step, delta: delta) { return true }

        // 3. Blocked: a deliberate push. Stick to that edge — but only if there
        //    IS one to speak of. A view whose content fits sits at its top and
        //    its bottom at once, so "pushing past the bottom" of it names
        //    nothing, and engaging an edge there would drop an anchor the user
        //    never departed from. Sticking and overscrolling are separable: a
        //    fitting view may still be pushed (owner's decision), it just has no
        //    edge to become anchored to.
        if maxOffset > 0 { engageEdgeAnchor(delta < 0 ? .top : .bottom) }
        guard overscrollState.isAllowed else { return false }
        // A push, or one held against the limit: a sprung bounce (B31) waits
        // until the steps stop, whether or not this one moved it.
        overscrollState.notePush()
        let limit = delta < 0 ? -overscrollState.top : overscrollState.bottom
        let target = excursion + delta
        let clamped = delta < 0 ? max(limit, target) : min(limit, target)
        guard clamped != excursion else { return false }
        overscrollState.excursion = clamped
        return true
    }

    /// Whether a scroll target behaviour turned a step of `delta` into `step`
    /// and so kept the view short of the edge `delta` was moving toward —
    /// spent here, but no push against an edge.
    func heldShortOfEdge(step: Int, delta: Int) -> Bool {
        step != delta && (delta < 0 ? scrollOffset > 0 : canScrollForward)
    }

    /// The default user Home jump: engage, land row-aligned at the top, drop
    /// any excursion. See the requirement's doc.
    package func userScrollToTop() {
        engageEdgeAnchor(.top)
        scrollToOffset(0)
        clearOverscroll()
    }

    /// The default user End jump — the bottom-edge counterpart.
    package func userScrollToBottom() {
        engageEdgeAnchor(.bottom)
        scrollToOffset(settledMaxOffset)
        clearOverscroll()
    }

    /// Drops any overscroll excursion, putting the content back against its
    /// edges.
    ///
    /// Called wherever the viewport is moved *programmatically* — a `scrollTo`
    /// seek, a `.scrollPosition` request, the reveal that keeps a focused
    /// control on screen (when the excursion would hide it). Not by a written
    /// edge anchor: a push past an edge writes that binding itself, so adopting
    /// the write would cancel the push that made it.
    /// Those position the content precisely; leaving a leftover excursion under
    /// them would offset the very row they just aimed at.
    package func clearOverscroll() {
        overscrollState.excursion = 0
    }

    /// Routes a mouse event through the wheel-scroll path.
    ///
    /// Returns `true` only if the event was a wheel event that
    /// actually moved the viewport. Returns `false` for non-wheel
    /// events (letting the caller continue with click / drag /
    /// hover handling) **and** for a wheel event that couldn't
    /// scroll — already at the top scrolling up, at the bottom
    /// scrolling down, or content that fits entirely so there is
    /// nothing to scroll.
    ///
    /// That "no-op ⇒ not consumed" rule is what gives nested
    /// scrollers **scroll chaining**: the dispatcher bubbles a
    /// wheel event to the next (enclosing) region only when a
    /// handler returns `false`, so a child list that has hit its
    /// limit passes the wheel up to its parent `ScrollView`
    /// instead of swallowing it — the behaviour every desktop UI
    /// (browsers, Finder, AppKit, SwiftUI) has. Returning `true`
    /// unconditionally — the previous behaviour — trapped the
    /// wheel in whichever scroller the cursor happened to be over,
    /// making the parent's lower content unreachable by wheel.
    /// A wheel tick that hits the scroller's edge does not chain immediately:
    /// see `WheelEdgeHold` for the grace-period model.
    ///
    /// `linesPerTick` is the person's setting unless given
    /// (``EnvironmentValues/mouseWheelScrollLines``).
    ///
    /// Under ``TUI/View/scrollDisabled(_:)`` a tick is *not consumed*, so it
    /// chains straight to the enclosing scroller — a pinned inner pane must not
    /// trap the wheel over the page behind it, which is the same reasoning that
    /// makes a scroller with nothing to scroll pass ticks through.
    @discardableResult
    package func handleWheelEvent(
        _ event: MouseEvent,
        linesPerTick: Int? = nil
    ) -> Bool {
        guard isScrollEnabled else { return false }
        let linesPerTick = linesPerTick ?? wheelEdgeHold.linesPerTick
        switch event.button {
        case .scrollUp:
            // The anchor rule (release, or stick at an edge) lives inside
            // `userScrollFine` so every entry point shares it.
            return resolveWheelOutcome(moved: userScrollFine(by: -linesPerTick))
        case .scrollDown:
            return resolveWheelOutcome(moved: userScrollFine(by: linesPerTick))
        default:
            return false
        }
    }

    // The spec's shadow-switch: "Scroll anchoring" §1.2.
    /// Records that the **user** moved this viewport, releasing a bound anchor
    /// to ``ScrollAnchor/window`` ("Scrolling → shadow-switches to Window").
    ///
    /// Only genuine user input may call this. A programmatic move — a
    /// `scrollTo` seek, a focus-driven reveal, a clamp after the data shrank —
    /// must NOT, or an app would appear to have "scrolled away" from its own
    /// declared anchor without the user touching anything.
    ///
    /// Writing `.window` (rather than clearing to `nil`) is what keeps
    /// "released" distinguishable from "never departed" — see
    /// ``TUI/View/anchorPosition(_:)``. Idempotent: a second release while
    /// already `.window` writes nothing, so a held wheel doesn't churn `@State`.
    package func releaseAnchorOnUserScroll() {
        noteUserScroll()
        guard let binding = anchorPositionBinding, binding.wrappedValue != .window else {
            return
        }
        binding.wrappedValue = .window
    }

    // User-side restore: "Scroll anchoring" §1.3.
    /// Records that this viewport is now anchored to `edge` — the user-side
    /// restore ("**Home** restores an anchor-to-top default; **End** restores
    /// anchor-to-bottom"), and the counterpart of
    /// ``releaseAnchorOnUserScroll()``.
    ///
    /// Writes **`nil` when the view's own declaration already names that edge**,
    /// and the explicit edge otherwise. That is not a micro-optimisation: `nil`
    /// means *no departure from the declaration*, so pressing End on a
    /// `.defaultScrollAnchor(.bottom)` log must restore `nil`, or the app's
    /// "am I still following the log?" test (`anchor == nil`) would answer no
    /// while the view demonstrably is. Departing to an edge the view did not
    /// declare is a real departure, and says so.
    ///
    /// A no-op when nothing is bound: an unbound scrollable has no shadow state
    /// to keep, and its edge behaviour is positional already.
    ///
    /// Internal (not `public` like its sibling) because the shadow-anchor model
    /// is not yet public surface — see ``declaredEdgeAnchor``, which exists so
    /// this can compare against the declaration without exposing the internal
    /// resolved-policy enum.
    func engageEdgeAnchor(_ edge: ScrollAnchor<AnyHashable>) {
        noteUserScroll()
        guard let binding = anchorPositionBinding else { return }
        let engaged: ScrollAnchor<AnyHashable>? = edge == declaredEdgeAnchor ? nil : edge
        // Idempotent: a held End key must not churn `@State` every repeat.
        if binding.wrappedValue != engaged { binding.wrappedValue = engaged }
    }

    /// Maps "did the wheel move the viewport" onto "is the event consumed",
    /// inserting the edge grace period: a moved event is consumed and re-arms
    /// the grace; a blocked event is consumed while the grace runs and chains
    /// (returns `false`) once it expires. A scroller with no overflow never
    /// consumes a blocked event — the user can only mean the parent.
    private func resolveWheelOutcome(moved: Bool) -> Bool {
        if moved {
            wheelEdgeHold.arrivalNanos = nil
            return true
        }
        guard maxOffset > 0, wheelEdgeHold.delayNanos > 0 else { return false }
        let now = wheelEdgeHold.nowNanos()
        if let arrival = wheelEdgeHold.arrivalNanos {
            return now &- arrival < wheelEdgeHold.delayNanos
        }
        wheelEdgeHold.arrivalNanos = now
        return true
    }

    /// Like ``handleWheelEvent(_:linesPerTick:)`` but for a *horizontal* axis:
    /// responds to `.scrollLeft` / `.scrollRight` wheel events. Call it on a
    /// horizontal `ScrollAxis` (a native horizontal wheel, or a shift+wheel the
    /// caller has translated, drives it).
    package func handleHorizontalWheelEvent(
        _ event: MouseEvent,
        columnsPerTick: Int? = nil
    ) -> Bool {
        guard isScrollEnabled else { return false }
        let columnsPerTick = columnsPerTick ?? wheelEdgeHold.linesPerTick
        switch event.button {
        case .scrollLeft: return resolveWheelOutcome(moved: userHorizontalStep(-columnsPerTick))
        case .scrollRight: return resolveWheelOutcome(moved: userHorizontalStep(columnsPerTick))
        default: return false
        }
    }

    /// A user step of a horizontal axis by `delta` columns, landed where the
    /// scroll target behaviour puts it: whether it was spent here — it moved
    /// this axis or the other (``acrossScrollOffset``), or a behaviour held it
    /// short of an edge. Recorded as a user scroll when anything moved.
    ///
    /// The horizontal wheel's and the Left and Right keys' one path. It has no
    /// overscroll or edge anchor to keep, which is all that sets
    /// ``userScrollFine(by:)`` apart.
    func userHorizontalStep(_ delta: Int) -> Bool {
        let before = scrollOffset
        let across = acrossScrollOffset
        let step = userScrollStep(delta)
        scroll(by: step)
        let moved = scrollOffset != before || acrossScrollOffset != across
        if moved { noteUserScroll() }
        return moved || heldShortOfEdge(step: step, delta: delta)
    }
}

// MARK: - Environment

extension EnvironmentValues {
    // Made `@usableFromInline` in module split step A3.
    /// `@usableFromInline`, so internal rather than `private`, with its default: the
    /// `@inlinable` accessor reads it.
    @usableFromInline
    struct ScrollChainingDelayKey: EnvironmentKey {
        // Two seconds. 500 ms let blocked ticks spill to the enclosing scroller too
        // soon in use: a scroll that reached a nested list's edge went on to move the
        // page. The window is counted from the first blocked tick; a tick that moves
        // the content re-arms it. `WheelEdgeHold.delayNanos` starts from this value.
        @usableFromInline static let defaultValue: Duration = .seconds(2)
    }

    // Not public. The value behind the modifier of the same name, and public when that is.
    /// How long a nested scroller holds blocked wheel ticks at its edge
    /// before they chain to the enclosing scroller.
    @inlinable
    package var scrollChainingDelay: Duration {
        get { self[ScrollChainingDelayKey.self] }
        set { self[ScrollChainingDelayKey.self] = newValue }
    }

    // Made `@usableFromInline` in module split step A3.
    /// `@usableFromInline`, so internal rather than `private`, with its default: the
    /// `@inlinable` accessor reads it.
    @usableFromInline
    struct DragAutoScrollDelayKey: EnvironmentKey {
        // One second. 300 ms read as trigger-happy in use: crossing the edge region
        // on the way to a drop target that is already visible would start scrolling
        // before the user arrived, so the target moved out from under them. Dwell is
        // a deliberate gesture — it should take deliberately long.
        @usableFromInline static let defaultValue: Duration = .seconds(1)
    }

    /// How long the drag cursor must dwell near a scrollable's edge before it
    /// starts auto-scrolling toward an off-screen drop target.
    @inlinable
    package var dragAutoScrollDelay: Duration {
        get { self[DragAutoScrollDelayKey.self] }
        set { self[DragAutoScrollDelayKey.self] = newValue }
    }
}

extension View {
    // Not public. Could be public if an app needs to change this delay.
    /// Sets the grace period a nested scroller (List, Table, ScrollView, both
    /// axes) holds blocked wheel ticks at its edge before they chain to the
    /// enclosing scroller — so momentum finishing a scroll inside a child
    /// doesn't immediately fling the parent. `.zero` chains immediately.
    /// The default is 2 seconds.
    nonisolated package func scrollChainingDelay(_ delay: Duration) -> some View {
        environment(\.scrollChainingDelay, delay)
    }

    /// Sets how long the drag cursor must dwell near a scrollable's edge before
    /// that scrollable begins auto-scrolling to bring an off-screen drop target
    /// into view (macOS's drag auto-scroll). The rate then ramps with how far
    /// past the edge the cursor is dragged. `.zero` scrolls immediately; the
    /// default is 1 second.
    ///
    /// Only scrollables the drag could actually land in ever move: one holding
    /// a `dropDestination` that accepts the payload, or the one the gesture
    /// began in (a row reorder can only land in its own list). A page that
    /// scrolled away under a payload it would refuse is just the view running
    /// off — there is nothing there to reveal.
    nonisolated package func dragAutoScrollDelay(_ delay: Duration) -> some View {
        environment(\.dragAutoScrollDelay, delay)
    }
}

extension Duration {
    // Hunt 11-20, DND-11.
    /// This duration as whole nanoseconds, clamped at zero.
    ///
    /// Saturating at `UInt64.max` (584 years), which is "never": a
    /// `.dragAutoScrollDelay(.seconds(Int64.max))` WRAPPED to a second short of
    /// 2^64, and the deadline it was added to wrapped again to a second ago, so
    /// the delay meant as never fired on the next frame.
    package var clampedNanoseconds: UInt64 {
        guard self > .zero else { return 0 }
        let (seconds, overflow) = UInt64(components.seconds).multipliedReportingOverflow(by: 1_000_000_000)
        let (total, carry) = seconds.addingReportingOverflow(UInt64(components.attoseconds / 1_000_000_000))
        return overflow || carry ? .max : total
    }

    /// `start` plus `delay` nanoseconds, or `UInt64.max` — never — past the
    /// clock's end, where `&+` wrapped to an instant in the past.
    package static func deadline(_ start: UInt64, plus delay: UInt64) -> UInt64 {
        let (sum, overflow) = start.addingReportingOverflow(delay)
        return overflow ? .max : sum
    }
}

// SCROLL-FIT design 2b.
/// A scroll state that holds, while its scrollbar's thumb is dragged, the
/// `ScrollableOffsetState/extent` the drag grabbed it at: the drag maps the
/// pointer through it until release, so a total that an estimate refines
/// under the drag (rows of varying height a pulled stack has not measured)
/// does not move the row under the pointer back and
/// forth. Apart from `ScrollableOffsetState` so that the public protocol
/// gains no requirement for it.
///
/// It holds where the drag began too: a cell of the track stands for many
/// lines of a long page, so the thumb held where it was taken is at the line
/// it was taken at, not at the line its cell maps to.
package protocol ScrollbarDragExtentHolding: AnyObject {
    /// The extent the drag in progress grabbed the thumb at, or `nil`.
    var scrollbarDragExtent: Int? { get set }

    /// Where the drag in progress took hold of the thumb, or `nil`.
    var scrollbarDragStart: ScrollbarDragStart? { get set }
}

/// Where a drag took hold of a scrollbar's thumb: the cell of the track its
/// top was at, and the offset the view was at.
package struct ScrollbarDragStart {
    var topCell: Int
    var offset: Int
}
