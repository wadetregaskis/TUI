//  🖥️ TUI — A Terminal UI framework for Swift
//  ScrollViewHandler.swift
//
//  Created by LAYERED.work
//  License: MIT

// MARK: - ScrollViewHandler

/// A focus handler for ``ScrollView``.
///
/// `ScrollViewHandler` owns the scroll-position state and the
/// keyboard-driven scroll navigation for a `ScrollView`. It is a
/// peer of `ItemListHandler` for the no-selection,
/// no-row-structure case: there is just a viewport over a taller
/// content area, and the keys and the wheel move where that
/// viewport lands.
///
/// # Interaction model
///
/// - **Mouse wheel** scrolls by ``ViewConstants/mouseWheelScrollLines``
///   lines per tick. Wheel scrolling is independent of focus —
///   the wheel works whether or not the scroll view itself has
///   focus, matching the rest of TUI (see `ItemListHandler`).
/// - **Arrow keys** scroll by one line at a time. **Page Up** /
///   **Page Down** scroll by one viewport height. **Home** /
///   **End** jump to the very top / bottom. All keyboard
///   scrolling requires the scroll view to have focus.
///
/// The handler does not track selection — there is no
/// "currently focused row" concept in a generic scroll view.
///
/// > Note: Like `ItemListHandler` and `TextFieldHandler`,
///   `ScrollViewHandler` isn't marked `@MainActor`. The
///   framework guarantees handlers are only touched from the
///   render loop / event dispatch (both `@MainActor`), so the
///   nonisolated class conforms cleanly to the nonisolated
///   `Focusable` protocol without crossing an isolation
///   boundary.
package final class ScrollViewHandler: PersistedFocusable, ScrollableOffsetState, ScrollbarDragExtentHolding {

    /// The offset the reveal's last snap SETTLED on, or `nil` when no reveal
    /// pursuit is in flight.
    ///
    /// The reveal's convergence memory: a focus jump to a far-off row scrolls
    /// to the row's grafted region, whose position is an ESTIMATE — ordinal
    /// distance times the running pitch average — so the hop can land short.
    /// Focus being unchanged, nothing used to re-check, and the viewport
    /// parked one band away from the row it was sent to. While this matches
    /// `scrollOffset` (nobody else has scrolled — a wheel peek clears it, so
    /// peek mode still wins) and the target's region is still outside the
    /// visible band, the snap keeps pursuing; a hop that no longer moves ends
    /// it. See `snapViewportToFocusedControl` / `settleRevealPursuit`.
    ///
    /// Lives here rather than in a `StateStorage` box because this class is
    /// already in hand every frame: the box lookup it replaced was a
    /// measurable slice of the smallest scenarios' frames.
    var revealPursuitOffset: Int?

    /// The vertical scrollbar drawn last time, with everything it was drawn
    /// from — see `_ScrollViewCore.appendVerticalScrollbar`. A focused bar
    /// pulses, and its animated runs are one scrollbar render PER PULSE FRAME,
    /// on every frame: 15.6% of a live `dashboard` frame for a bar whose
    /// inputs had not moved. Compared, not hashed, since one entry is all
    /// there is.
    var verticalScrollbarMemo: ScrollbarMemo<ClaimingColumn>?

    /// How many times ``verticalScrollbarMemo`` answered — for the test that
    /// pins it answering.
    var verticalScrollbarMemoHits = 0

    /// The horizontal scrollbar drawn last time — the same memo, for the same
    /// reason (`_ScrollViewCore.appendHorizontalScrollbar`).
    var horizontalScrollbarMemo: ScrollbarMemo<ClaimingRow>?

    /// How many times ``horizontalScrollbarMemo`` answered.
    var horizontalScrollbarMemoHits = 0

    /// When this view first drew, for a flash of its indicators on appearing
    /// (`scrollIndicatorsFlash`).
    var indicatorFlash = ScrollIndicatorFlash()

    /// Spends the opening frame (``hasOpened``) on a render pass at `nanos` on
    /// the frame clock, the first time noting it as when the view appeared.
    /// An autoclosure, so the frames after the first read no clock.
    func open(atNanos nanos: @autoclosure () -> Int64) {
        if !hasOpened { indicatorFlash.noteAppearance(atNanos: nanos()) }
        hasOpened = true
    }

    /// The unique focus identifier for this scroll view.
    package var focusID: String

    /// ``PersistedFocusable``: answers to `focusID` from now on.
    package func repoint(focusID: String) { self.focusID = focusID }

    /// Whether this scroll view can currently receive focus.
    ///
    /// Disabled scroll views still scroll on wheel input (clicks
    /// reach them via the hit-test region), but cannot become
    /// the keyboard focus.
    package var canBeFocused: Bool

    /// The current scroll position, measured in lines from the
    /// top of the content. Always in `0...max(0, contentHeight -
    /// viewportHeight)`.
    package var scrollOffset: Int = 0

    // SCROLL-FIT design B-SCROLLFIT-11.
    /// The scroll position as a place in the content: the row at the
    /// viewport's top and the lines of it above the top, which a windowed
    /// stack at the content's origin walks to ``scrollOffset`` and moves
    /// (``ScrollContentAnchor``). Handed down
    /// in the request (``ScrollContentWindow/anchor``) on every render.
    let contentAnchor = ScrollContentAnchor()

    /// One line per edge when the "N more" text indicators are what occupies
    /// the viewport's first and last line, `0` under a bar or hidden
    /// indicators. Published by the render, consumed by ``pageDistance``.
    var textIndicatorInset = 0

    /// How many columns across the viewport the frame draws content narrower
    /// than it — the alignment anchor's `x` of the room
    /// (`_ScrollViewCore.horizontalAlignmentShift(contentWidth:viewportHeight:context:)`).
    /// Published by the render with the chrome, read by everything that maps
    /// the content's columns to the viewport's.
    var horizontalAlignmentShift = 0

    /// The `.scrollPosition` freshness memory: the request last read from the
    /// binding, and the row id last written back. On the HANDLER — which persists
    /// across frames — and not on the environment box that carries the
    /// binding: that box is rebuilt with every body evaluation, and freshness
    /// that resets every frame treats a standing target as a brand-new
    /// request each render, undoing the user's scroll on the very next frame.
    var positionTracking = ScrollPositionTracking()

    /// Whether the user has scrolled either axis since the last render pass
    /// read it — set by ``noteUserScroll()``, consumed by the render, which
    /// tells a bound `ScrollPosition` (`settleUserPositioning`). A flag rather
    /// than a write at event time because the binding is only in reach during
    /// a render.
    var userScrolledSinceRender = false

    /// The value each `onScrollGeometryChange` observer last derived, by its
    /// place among the observers this view reports to — what a change is
    /// judged against. `nil` until the first report, which acts with the
    /// first value as old and new.
    var geometryObserverValues: [Any?] = []

    /// The ids each `onScrollTargetVisibilityChange` observer was last told
    /// of, by its place among the observers this view reports to; `nil` until
    /// the first report.
    var targetVisibilityValues: [[AnyHashable]?] = []

    /// The rows or columns the content's stack reported for the visibility
    /// observers on the frame's last drawing, and how to name them — measured
    /// against the viewport once the frame's offset is final.
    var targetVisibility: ScrollTargetVisibilityReport?

    /// What the view's scrolling is doing — see ``ScrollPhase``. Set to
    /// `.interacting` by ``noteUserScroll()``, and returned to `.idle` by a
    /// render once the scrolling has been quiet long enough, which a render
    /// does only for a view an `onScrollPhaseChange` observes. `.animating`
    /// from the frame a ``glide`` starts on to the one it lands on.
    package var phase: ScrollPhase = .idle

    /// When the user last scrolled, on ``phaseNow``'s clock.
    package var lastUserScrollNanos: UInt64 = 0

    /// The phase each `onScrollPhaseChange` observer was last told, by its
    /// place among the observers this view reports to; `nil` before the first.
    package var reportedPhases: [ScrollPhase?] = []

    /// The clock the phase is timed on: the app's event clock
    /// (`TUIContext.eventClock`), which the view sets each frame — the
    /// monotonic clock in a running app, and a `TestApp`'s own, so its
    /// `advance(by:)` is what lets a scroll go quiet. The monotonic clock
    /// until a frame sets it. On the machine's clock in a test, a scroll then
    /// `advance(by: .seconds(1))` found only the microseconds its frames took
    /// and ended interacting, unless the machine was slow.
    package var phaseNow: () -> UInt64 = { MonotonicClock.nowNanoseconds }

    /// One screenful of READABLE lines (`ScrollableOffsetState`
    /// requirement). Under the text indicators the viewport's first and last
    /// line are chrome — "▲ N more" / "▼ N more" — so the protocol's
    /// full-height default skipped the two content lines hidden beneath them
    /// at every boundary: two lines of the document never shown at any point
    /// while paging through it. Where only one indicator happens to show,
    /// this overlaps by a line instead, which is the safe direction.
    package var pageDistance: Int { max(1, viewportHeight - 2 * textIndicatorInset) }

    /// Grab point within the thumb during a scrollbar drag (`ScrollableOffsetState`).
    package var scrollbarDragGrab: Int?

    /// The extent a scrollbar drag grabbed the thumb at (``ScrollbarDragExtentHolding``).
    package var scrollbarDragExtent: Int?

    /// Where a scrollbar drag took hold of the thumb (``ScrollbarDragExtentHolding``).
    package var scrollbarDragStart: ScrollbarDragStart?

    /// Held arrow/track auto-repeat action (`ScrollableOffsetState`).
    package var scrollbarRepeat: ScrollbarRepeat?

    /// Wheel-chaining grace state (`ScrollableOffsetState`).
    package var wheelEdgeHold = WheelEdgeHold()

    /// Overscroll excursion + allowance (`ScrollableOffsetState`), resolved
    /// from the environment each render.
    package var overscrollState = ScrollOverscrollState()

    /// The programmatic scroll gliding this view's rows (`ScrollableOffsetState`),
    /// started by a `scrollTo` or a ``ScrollPosition`` request made inside an
    /// animation and stepped by each render — see `ScrollGlide`.
    package var glide: ScrollGlide? {
        get { _glide }
        set { _glide = newValue }
    }

    /// ``glide``'s storage: private, under the public accessor
    /// (CONTRIBUTING.md, "Crossing a module boundary").
    private var _glide: ScrollGlide?

    /// The animation Page Up/Down and Home/End glide with, or `nil` to jump:
    /// `scrollKeyboardAnimation(_:)`, captured at render because event time
    /// has no environment — `nil` under reduce motion and with no scheduler.
    var keyboardAnimation: Animation?

    /// Drag auto-scroll drive flag (`ScrollableOffsetState`).
    package var isAutoScrolling = false

    /// Whether the user may scroll (`ScrollableOffsetState`), synced from
    /// `environment.isScrollEnabled` each render.
    package var isScrollEnabled = true

    /// The scrollbar cell under the pointer (`ScrollableOffsetState`).
    package var hoveredBarCell: Int?
    /// Bound `.anchorPosition` override, captured each render so a USER scroll
    /// can release it to `.window` at event time. See
    /// `ScrollableOffsetState.releaseAnchorOnUserScroll()`.
    package var anchorPositionBinding: Binding<ScrollAnchor<AnyHashable>?>?

    /// The anchor the view DECLARED (`defaultScrollAnchor`), synced each render
    /// so Home / End can tell "restored the declaration" (write `nil`) from
    /// "departed to the other edge" (write that edge). Mirrors
    /// `ItemListHandler.declaredAnchorMode`.
    var declaredAnchorMode: ScrollAnchorMode = .window

    /// The anchor mode the view declared for the OPENING frame (from
    /// `defaultScrollAnchor(_:for: .initialOffset)`), synced each render beside
    /// ``declaredAnchorMode``.
    ///
    /// `nil` means none was stated, and then the opening frame uses
    /// ``declaredAnchorMode`` like every frame after it — which is exactly what
    /// a view using the unlabelled modifier gets, and what makes the role split
    /// inert for everything written before it.
    var declaredOpeningAnchorMode: ScrollAnchorMode?

    /// Whether this scrollable has rendered a frame yet.
    ///
    /// The opening frame is placed by ``declaredOpeningAnchorMode`` and every
    /// frame after it by ``declaredAnchorMode`` — see
    /// ``ScrollAnchorMode/governing(opening:standing:hasOpened:)``. Set on
    /// render passes only: a measure must not spend the opening frame.
    var hasOpened = false

    /// ``maxOffset`` as it stood when the last frame was done: the tail as
    /// the user last saw it.
    ///
    /// The bottom glue asks whether the offset is at the tail, and has to ask
    /// of the frame the user is looking at. Asked of the live ``maxOffset``,
    /// whose viewport half is already THIS frame's, a terminal that shrank
    /// made the tail the user was at look short of the new one, and a view
    /// following its end let go of it. `ItemListHandler.bottomFollowBound` is
    /// the same record, for the same reason. Set at the end of each render
    /// pass, never by a measure.
    var tailAsLastDrawn = 0

    /// The ``ScrollWindowHold`` the last frame was drawn under: a frame that
    /// takes up ``ScrollWindowHold/topRow`` after one that did not only keeps
    /// track of the row at the top — the content may have moved under a row
    /// remembered before then (`_ScrollViewCore.topRowHold`).
    var lastWindowHold = ScrollWindowHold.offset

    /// The declared anchor as an EDGE, for the shared user-scroll path
    /// (`ScrollableOffsetState/declaredEdgeAnchor`). Row and Window name no
    /// edge, so they answer `nil`.
    package var declaredEdgeAnchor: ScrollAnchor<AnyHashable>? {
        switch declaredAnchorMode {
        case .top: return .top
        case .bottom: return .bottom
        case .row, .window: return nil
        }
    }

    // Writing an edge is `anchor(to:)` of "Scroll anchoring" §3.2.
    /// The bound anchor as of the last render, so a *change* can be detected
    /// and adopted. The outer optional is "never seen yet"; the inner is the
    /// binding's own `nil` ("no departure from the declaration"). Writing
    /// `.top`/`.bottom` into the binding anchors to that edge, and it is the
    /// CHANGE that jumps — thereafter the edge is held positionally, so the
    /// user can still scroll away from it.
    var lastBoundAnchor: ScrollAnchor<AnyHashable>??

    /// The horizontal scroll axis, used when the ScrollView's `axes` include
    /// `.horizontal`. The handler itself is the vertical axis; this carries the
    /// horizontal offset, content width, and viewport width (plus its own drag /
    /// repeat state) so the same scrollbar machinery serves both axes.
    package let horizontal = ScrollAxis()

    /// Whether the pointer is over the view: its indicators are drawn over the
    /// content while it is, under `.scrollIndicatorPlacement(.overContent)`,
    /// unless the view holds the focus (then they are beside the content).
    package var isPointerOver = false

    /// A parked ``ScrollViewProxy/scrollTo(_:anchor:)`` request, set at event
    /// time (or from an async context) and consumed — one-shot — by the next
    /// render pass, which carries it to the content via the scroll-window
    /// handshake and adopts the offset the content answers with. Cleared
    /// whether or not the key was found: an unknown id is a no-op, as in
    /// SwiftUI, not a standing intent.
    ///
    /// Setting it clears ``pendingScrollToIsLanding``: a new request is never a
    /// glide's landing, and an app's `scrollTo` made over a parked landing
    /// replaces it whole. The landing marks itself after setting the request
    /// (`parkLandingSeek`).
    package var pendingScrollTo: ScrollToRequest? {
        get { _pendingScrollTo }
        set {
            _pendingScrollTo = newValue
            pendingScrollToIsLanding = false
        }
    }

    /// ``pendingScrollTo``'s storage: private, under the `package` accessor
    /// (CONTRIBUTING.md, "Crossing a module boundary").
    private var _pendingScrollTo: ScrollToRequest?

    /// Whether ``pendingScrollTo`` is a glide's landing (`ScrollGlide/Landing/seek(_:)`)
    /// rather than a request: sought again to correct where the glide ended,
    /// and so jumped to whatever the frame's transaction says. One-shot, spent
    /// by the frame that consumes the request.
    var pendingScrollToIsLanding = false

    /// The total natural height of the scroll view's content,
    /// computed during the layout pass.
    ///
    /// Shrinking the content immediately re-bounds ``scrollOffset`` to the
    /// last line — the viewport-independent half of the scroll clamp, safe on
    /// any pass (the full ``clampScrollOffset()`` is render-gated because its
    /// `maxOffset` depends on the offered viewport). Mirrors
    /// `ItemListHandler.itemCount`.
    package var contentHeight: Int = 0 {
        didSet {
            let bound = max(0, contentHeight - 1)
            if scrollOffset > bound {
                scrollOffset = bound
            }
        }
    }

    /// The visible height of the scroll view's viewport.
    package var viewportHeight: Int = 0

    /// Whether ``contentHeight`` came from ESTIMATED geometry (a windowed
    /// stack's unmeasured remainder). The "N more above/below" indicators
    /// read this to present their counts approximately ("~200M") instead of
    /// with false precision. Re-synced every render pass.
    var contentHeightIsEstimate = false

    // See Documentation/Layout and scrolling/Scroll anchoring.md §6.
    /// The offset the person scrolled to, kept apart from one a size forced
    /// on the view — the clamp of a taller viewport, the reveal of the focused
    /// control on a shorter one — so a terminal shrunk and grown again shows
    /// it again
    /// (`_ScrollViewCore.resumingChosenPosition(seek:handler:viewport:contentWidth:placed:context:)`).
    var chosenPosition = ChosenPosition<ScrollViewChoice, CellSize>()

    /// The content's width and height as the frame that chose
    /// ``chosenPosition`` drew it: what its offset means.
    var chosenExtent: ScrollViewChoiceExtent?

    /// Whether this frame starts from the chosen offset, back at the width it
    /// was chosen at, which places the frame as a seek does: neither the
    /// top-row hold nor the reflow of drawn-whole content moves it.
    var placedByChosenPosition = false

    /// The width the content was last drawn at on a render pass: what tells a
    /// reflow — the viewport narrowed or widened — from content that changed
    /// (`_ScrollViewCore.recordContentHeight`).
    var lastContentWidth: Int?

    /// A one-shot "seek to the very bottom" intent (End key, scrollbar
    /// bottom jump, `scrollToBottom()`). Against an ESTIMATED content
    /// height, assigning `maxOffset` once can strand the view short: the
    /// next render's reply refines the total, and the clamp only ever pulls
    /// the offset DOWN. The ScrollView treats this flag like one frame of
    /// bottom glue — re-asserting `maxOffset` after the refinement, whose
    /// tail totals are exact — then clears it.
    var seekingTail = false

    /// The scroll target behaviour in force, as the render captured it, or
    /// `nil` when there is none — see ``ScrollViewTargeting``.
    var scrollTargeting: ScrollViewTargeting?

    /// How many lines/columns a Shift-accelerated arrow press scrolls. Set from
    /// `environment.shiftStepMultiplier` during render (default 5); a plain arrow
    /// always scrolls one. See ``View/shiftStepMultiplier(_:)``.
    package var shiftStepMultiplier: Int = 5

    /// Creates a scroll-view handler.
    ///
    /// - Parameters:
    ///   - focusID: The unique focus identifier.
    ///   - canBeFocused: Whether the handler can receive focus.
    package init(focusID: String, canBeFocused: Bool = true) {
        self.focusID = focusID
        self.canBeFocused = canBeFocused
        // The horizontal axis is a scrollable of its own (its scrollbar and
        // wheel drive it directly), so its user scrolls are passed up here,
        // where both axes' are recorded as one.
        horizontal.onUserScroll = { [weak self] in self?.noteUserScroll() }
        // And the scroll target behaviour is held here for both axes.
        horizontal.stepTargeting = { [weak self] delta in self?.horizontalUserScrollStep(delta) ?? delta }
        horizontal.settleTargeting = { [weak self] in self?.settleUserScroll() }
        horizontal.acrossOffset = { [weak self] in self?.scrollOffset ?? 0 }
    }

    /// Records that the user scrolled this view (`ScrollableOffsetState`).
    ///
    /// A user's scroll stops a programmatic glide where it stands, as a
    /// gesture interrupts an animated scroll in SwiftUI: the wheel, a key, the
    /// scrollbar or a drag's auto-scroll acts from the line the glide was drawn
    /// on, and the phase goes from ``ScrollPhase/animating`` straight to
    /// ``ScrollPhase/interacting``. Both axes' glides: a scroll of either is
    /// the user taking the view over.
    package func noteUserScroll() {
        userScrolledSinceRender = true
        // Moved up again before the frame that End waited for: End is undone.
        // A push at the bottom, or a scroll across, leaves it to pin the tail.
        if scrollOffset < maxOffset { seekingTail = false }
        glide = nil
        horizontal.glide = nil
        phase = .interacting
        lastUserScrollNanos = phaseNow()
    }
}

// MARK: - ScrollableOffsetState conformance

extension ScrollViewHandler {

    /// The extent that `ScrollableOffsetState` measures
    /// against. For `ScrollViewHandler` that's
    /// ``contentHeight`` — total natural lines.
    package var extent: Int { contentHeight }
}

// MARK: - Convenience

extension ScrollViewHandler {

    /// Jumps to the top of the content.
    ///
    /// Cancels any pending tail seek. `scrollToBottom` arms one so an End
    /// pressed while content is still streaming in pins to the tail rather
    /// than to wherever the tail happened to be — but the flag outlived the
    /// intent: a Home straight after an End set the offset to 0 and the seek,
    /// still armed, pulled it back to the bottom on the next frame.
    package func scrollToTop() {
        scrollOffset = 0
        seekingTail = false
        clearOverscroll()
    }

    /// Jumps to the bottom of the content.
    package func scrollToBottom() {
        scrollOffset = maxOffset
        seekingTail = true
        clearOverscroll()
    }

    /// Lands the viewport on `offset` for a programmatic request — a `scrollTo`
    /// seek's resolved offset, or a bound `ScrollPosition`'s edge or row offset —
    /// written as given, since the caller has already resolved or clamped it.
    ///
    /// Like ``scrollToTop()`` and ``scrollToBottom()``, and for the same reason,
    /// it drops any overscroll excursion: a request aims a row at an exact line,
    /// and the slide drawn afterwards would move that row by the push, landing
    /// the request short by exactly that much.
    func jumpProgrammatically(to offset: Int) {
        scrollOffset = offset
        clearOverscroll()
    }

    /// The protocol's user End jump, interposed to keep `seekingTail`: an End
    /// pressed while content is still streaming in must pin to the tail, not
    /// to the offset the tail happened to be at.
    package func userScrollToBottom() {
        engageEdgeAnchor(.bottom)
        scrollToBottom()
    }

    /// The protocol's user Home jump, interposed for the same reason its
    /// bottom twin is: the edge anchor has to be engaged deliberately, and the
    /// tail seek cancelled, before the offset moves.
    package func userScrollToTop() {
        engageEdgeAnchor(.top)
        scrollToTop()
    }
}

// MARK: - Key Event Handling

extension ScrollViewHandler {

    /// Handles a key event while the scroll view has focus.
    /// Up / Down scroll one line; Page Up / Page Down scroll one
    /// viewport; Home / End jump to top / bottom. Other keys are
    /// not consumed.
    ///
    /// Under ``TUI/View/scrollDisabled(_:)`` none of them are consumed, so
    /// they bubble on to whatever else might want them — a scroll view that
    /// cannot scroll must not silently swallow Home, End or the arrows.
    ///
    /// - Parameter event: The incoming key event.
    /// - Returns: `true` if the key was a scroll command.
    package func handleKeyEvent(_ event: KeyEvent) -> Bool {
        guard isScrollEnabled else { return false }
        // A plain arrow steps one line/column; Shift accelerates by the
        // (env-configured) multiplier. Page/Home/End are already large jumps and
        // ignore Shift.
        let step = event.shift ? max(1, shiftStepMultiplier) : 1
        switch event.key {
        // A key's glide in flight (`scrollKeyboardAnimation(_:)`) lands before
        // an arrow steps, so the arrow steps from where the key was going.
        case .up:
            landKeyboardGlide()
            return userScroll(by: -step)
        case .down:
            landKeyboardGlide()
            return userScroll(by: step)
        // `pageDistance` rather than `viewportHeight` directly: same value
        // here (a ScrollView scrolls by line, and its viewport is lines), but
        // a page has exactly one definition — see `ScrollableOffsetState`.
        // Under `scrollKeyboardAnimation(_:)` the four keys glide to where
        // they land (`glideKey`).
        case .pageUp:
            glideKey(with: keyboardAnimation, landing: .distance) { _ = userScroll(by: -pageDistance) }
            return true
        case .pageDown:
            glideKey(with: keyboardAnimation, landing: .distance) { _ = userScroll(by: pageDistance) }
            return true
        case .home:
            // §1.3: Home restores the anchor-to-top default (and End
            // anchor-to-bottom). Note this ENGAGES an edge rather than
            // releasing to `.window` as an ordinary scroll does — jumping
            // deliberately to an edge is the clearest statement a user can make
            // that they want to sit at it.
            glideKey(with: keyboardAnimation, landing: .top) { userScrollToTop() }
            return true
        case .end:
            glideKey(with: keyboardAnimation, landing: .bottom) { userScrollToBottom() }
            // Gliding, the tail seek waits for the landing, which raises it:
            // raised now, the next frame would pin the view to the tail.
            if glide != nil { seekingTail = false }
            return true
        case .left:
            // Scroll the horizontal axis (Shift-accelerated). Returns false (not
            // consumed) when nothing moves — no horizontal axis, or already at
            // the edge — so the key still bubbles to whatever else might handle
            // Left/Right; a step a scroll target behaviour lands on the rows
            // instead, or holds short of the edge, is this view's.
            landKeyboardGlide()
            return horizontal.userHorizontalStep(-step)
        case .right:
            landKeyboardGlide()
            return horizontal.userHorizontalStep(step)
        default:
            return false
        }
    }

    // The release is the shadow-switch of "Scroll anchoring" §1.2.
    /// A keyboard scroll by `delta` lines that behaves like a *user* scroll: it
    /// releases a bound anchor whenever it actually moves
    /// the viewport, exactly as a wheel tick does. Without the release, an
    /// anchored view re-derives its offset from the anchor every render, so the
    /// arrow key changed `scrollOffset` for one instant and the next frame
    /// pulled it straight back — the keys appeared dead. Always consumed (it is
    /// a scroll command either way), so an at-the-edge press doesn't bubble.
    private func userScroll(by delta: Int) -> Bool {
        // `userScrollFine` rather than `scroll(by:)`: an arrow at the edge should
        // push into an overscroll allowance — and stick to that edge — exactly
        // as a wheel tick does. It owns the anchor bookkeeping too.
        userScrollFine(by: delta)
        return true
    }
}

// A scroll view's focus shows in its scrollbar alone — see the protocol.
extension ScrollViewHandler: FocusDrawnOnlyAtItself {}

// Its indicators drawn over the content follow the pointer — see the protocol.
extension ScrollViewHandler: ScrollIndicatorPointerTracking {}
