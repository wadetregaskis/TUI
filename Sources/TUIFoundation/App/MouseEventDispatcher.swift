//  🖥️ TUI — A Terminal UI framework for Swift
//  MouseEventDispatcher.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUICore
import TUIView

// MARK: - Mouse Feature

/// A single mouse feature that view modifiers can ask for on a
/// per-frame basis (see `MouseEventDispatcher.requestFeature(_:)`).
package enum MouseFeature: Sendable {
    case clicks
    case scrolling
    case drag
    case motion
    case subCellLocations
}

// MARK: - Mouse Event Dispatcher

// `@usableFromInline`: module split step A3.
/// Routes terminal mouse events to the view tree using hit-test
/// regions emitted by `.onMouseEvent` modifiers.
///
/// The dispatcher resets its state at the start of every render pass.
/// During render, modifiers register their handlers and the
/// `RenderLoop` collects the absolute-coordinate
/// ``HitTestRegion``s from the root buffer. When a mouse event arrives
/// the dispatcher looks up the topmost region containing the cursor's
/// position and forwards the event to its handler.
///
/// Drags are tracked too: the dispatcher remembers which handler
/// received the press for each button, and routes the subsequent
/// `.dragged` and `.released` events to that same handler regardless of
/// where the cursor ended up — exactly the way GUI toolkits treat a
/// drag once it has captured a control.
/// `@usableFromInline`: the type of an `@inlinable` environment accessor.
@usableFromInline
package final class MouseEventDispatcher {
    /// The app's drag-and-drop session, when one is wired (see
    /// ``TUIContext``). The dispatcher stamps it with every press / drag /
    /// release event in ABSOLUTE coordinates before routing — a drag-captured
    /// handler only ever sees region-relative coordinates, but drop targeting
    /// needs the on-screen cursor position.
    weak var dragAndDropSession: DragAndDropSession?

    /// The app's selection of what is on the screen (``ScreenSelection``), when
    /// one is wired: a drag that no control uses makes it, and any left press
    /// clears it.
    weak var screenSelection: ScreenSelection?

    /// The app's tooltips (``TooltipState``), when wired: told when the
    /// pointer moves to another cell, which is what ends a tooltip held while
    /// the status bar's own rows moved the page under a resting pointer.
    weak var tooltipState: TooltipState? { didSet { tooltipState?.cutTextFinder = self } }

    /// The texts on screen that were cut to fit (`CutText.swift`).
    var cutTexts = CutTexts()

    /// The focus manager a bare pointer move offers the focus to, while the
    /// focus follows the pointer (`Scene.focusFollowsPointer(_:)`,
    /// `TUI_FOCUS_FOLLOWS_POINTER=1`), and `nil` otherwise: set by the render
    /// loop each frame. While it is set, motion is reported wherever clicks
    /// are (``effectiveSupport(baseConfig:)``). See
    /// `MouseEventDispatcher+FocusFollowsPointer.swift`.
    package weak var pointerFocusManager: FocusManager?

    /// Per-frame handlers keyed by ``HitTestRegion/HandlerID``.
    ///
    /// `RenderLoop.beginRenderPass()` clears the table at the start of
    /// every frame; modifiers register their handlers again as their
    /// content renders.
    var handlers: [HitTestRegion.HandlerID: MouseHandler] = [:]

    // REPLAY-EFFECTS, 2026-11-29.
    /// A handler as the table holds it: the closure in a struct, not the bare
    /// closure.
    ///
    /// A dictionary holds its values at the most general abstraction, so a
    /// closure stored in one as itself was wrapped in a thunk going in, an
    /// allocation for every handler on every frame, and in another coming out.
    /// A struct holding the closure is stored as it is. On `kitchensink`'s
    /// still frames, served whole from the root's memo and so registering only
    /// by replay, the allocations were 1.7% of the main thread.
    struct MouseHandler {
        let handle: (MouseEvent) -> Bool

        /// Hands `event` to the handler, as calling the closure would.
        func callAsFunction(_ event: MouseEvent) -> Bool { handle(event) }
    }

    /// Tracks the in-progress press for each button: the handler that
    /// claimed the press, plus the offset of the region it claimed it
    /// from. The offset lets us keep delivering coordinates relative
    /// to the original region even when the cursor wanders elsewhere
    /// during the drag.
    struct PressCapture {
        /// The handler that claimed the press — captured directly, NOT by id.
        /// `pressedHandlers` spans frames (a press and its release can straddle
        /// one or more renders), and while an id now names the same control
        /// across them, the table of CLOSURES does not survive: every walk
        /// clears it and re-registers what renders. A control that stops
        /// rendering mid-gesture — the row of a menu the press closed — leaves
        /// its id resolving to nothing, and a render between press and release
        /// is routine, since a consumed press requests one. Holding the closure
        /// keeps the release/drag bound to the exact handler that took the
        /// press, which is the whole point of drag capture. (It was load-bearing
        /// against a sharper failure when ids were positional and a re-render
        /// renumbered every control: the first menu click always activated item
        /// 0.)
        let handler: (MouseEvent) -> Bool
        let regionOffsetX: Int
        let regionOffsetY: Int

        /// The id of the region the press was taken in, or `nil` for a press
        /// the dispatcher holds itself (``HeldPress``).
        var handlerID: HitTestRegion.HandlerID?

        /// The control's click recogniser, as filed at the press — captured
        /// with the closure, for the same reason — or `nil` for a control
        /// that files none (``ClickRecognizer``).
        var recognizer: ClickRecognizer?

        /// Whether the handler is the app's own closure (an `onMouseEvent`),
        /// which hears a held button's moves within a cell while the terminal
        /// reports them, as it hears moves with no button down
        /// (``saysOnlyWhereInTheCell(_:)``). A control hears only a drag to
        /// another cell.
        var hearsWhereInTheCell = false
    }

    /// The handler that most recently consumed a button-down event for
    /// each tracked button. Populated when a `.pressed` arrives, used
    /// to route subsequent `.dragged` / `.released` events for the
    /// same button to the original handler, and cleared on
    /// `.released`.
    var pressedHandlers: [MouseButton: PressCapture] = [:]

    /// Set by a captured drag handler when the current `.dragged` event made
    /// no visual change, so ``routeAgainstItsPress(_:)`` answers `false` and
    /// withholds the automatic render request.
    private var capturedDragDeclinedFrame = false

    /// Notes that the captured drag event currently being delivered made no
    /// visual change, so the dispatcher does not ask for a frame on its own.
    /// Any `@State` or `@Observable` write, scroll, or animation started by the
    /// same handler still schedules its own frame.
    package func suppressFrameForCurrentDrag(unless changed: Bool = false) {
        if !changed { capturedDragDeclinedFrame = true }
    }

    /// What the control holding the left button does if the release never
    /// comes (``holdLeftPress(lost:)``).
    var leftPressLost: (@MainActor () -> Void)?

    /// How many left presses have come, for ``leftPressHeld``.
    var leftPressCount: UInt64 = 0

    /// The support in force at the END of the previous frame — what the
    /// terminal's reporting mode was actually set to. The mid-gesture
    /// downgrade in `setActiveSupport` compares frame-final against
    /// frame-final: the render pass transiently sets the scene BASE mid-frame
    /// (before per-frame feature requests are collected), and comparing
    /// against that would fire the unwind every frame a dialog elevates
    /// clicks above the base. And the mode a reshape asks whether motion is
    /// reported (`reconciled`), which runs mid-frame too: a lane it enters
    /// from nothing is left again only by a reported move.
    var frameFinalSupport: MouseSupport = .disabled

    /// Set by the handler currently taking a `.pressed` event to say it wants
    /// no drag capture — see ``handOffGesture()``. Read (and cleared) around
    /// each handler call, so it can only ever speak for that one press.
    private var gestureHandedOff = false

    /// The list of hit-test regions in absolute screen coordinates for
    /// the current frame.
    ///
    /// Populated by ``RenderLoop`` from the root buffer's
    /// ``FrameBuffer/hitTestRegions`` after compositing. Cleared on
    /// `beginRenderPass`.
    var regions: [HitTestRegion] = [] {
        didSet { carriesClickShields = regions.contains(where: \.isClickShield) }
    }

    /// Whether ``regions`` holds a click shield
    /// (`HitTestRegion.HandlerID.clickShield(over:)`), so a click's matching
    /// asks which controls are shielded only on a frame that has one.
    private var carriesClickShields = false

    /// Where handler ids come from: interned per `(identity, slot)` so a
    /// control keeps its own id while it renders, and minted fresh for a
    /// registration with no view identity behind it. See
    /// ``MouseHandlerIDTable``, whose file also holds the registration entry
    /// points a render walk uses.
    let handlerIDs = MouseHandlerIDTable()

    /// Where geometry markers' ids come from: interned exactly as handler ids
    /// are, from a mint that starts at the geometry bit so the two can never
    /// meet. See ``geometryMarkerID(in:)``.
    let geometryMarkerIDs = MouseHandlerIDTable(firstRaw: HitTestRegion.HandlerID.geometryMarkerBit)

    /// What the views that stamp geometry markers asked, and what their
    /// owners found — see ``GeometryCoordinator``. Here because the markers'
    /// ids are, and because a dispatcher is wired wherever a frame is drawn.
    package let geometry = GeometryCoordinator()

    /// The control under the pointer: the innermost region that is NOT a hover
    /// observer.
    var hover = HoverSlot()

    /// The hover observers — `.onHover`, `help(_:)` — in front of that
    /// control, outermost first, each on a lane of its own so the control
    /// keeps its hover and every observer whose region holds the pointer
    /// hears it, as each nested `.onHover` does in SwiftUI.
    var observedHovers: [HoverSlot] = []

    // One control per lane was lane BUGS13; every control since the last
    // input is decisions-BUGS13 B-BUGS13-2.
    /// The controls a reshape has taken a hover lane off since the last
    /// input (``noteInput()``), by their ids, which are their own across
    /// frames (interned per view): no reshape enters one of them again until
    /// an input is dispatched, the pointer's moves included — and one resting
    /// under the pointer, not until the pointer moves onto it.
    ///
    /// A hover whose change moves its own view out from under a resting
    /// pointer — `.onHover` showing a line of details above its row —
    /// flickered for ever without it: entered, moved away and exited, moved
    /// back and entered again, a frame each, and the app never idled. One
    /// control per lane, kept until the pointer moved, stopped that, but not
    /// a loop through two hover views, one whose change
    /// puts another under the pointer and takes it away as it leaves: each
    /// reshape moved the lane from one to the other. Every control left
    /// since the last input, forgotten at the next one, stops both, and
    /// lets a row the keyboard scrolls away and back light again without
    /// waiting for the pointer to move.
    var leftByReshape: Set<HitTestRegion.HandlerID> = []

    /// The handlers registered as hover observers this frame, cleared with the
    /// handler table.
    var hoverObserverIDs: Set<HitTestRegion.HandlerID> = []

    /// The hover observers registered this frame that a reshape may enter
    /// again under the resting pointer, whatever ``leftByReshape`` holds,
    /// cleared with the handler table — see
    /// ``registerHoverObserver(in:reentersAfterReshape:_:)``.
    var reenteredAfterReshapeIDs: Set<HitTestRegion.HandlerID> = []

    /// The regions `.pointerStyle(_:)` filed this frame, by id, with the shape
    /// each asks for: no handler, never offered an event, cleared with the
    /// handler table. See ``registerPointerStyle(_:over:in:)``.
    var pointerStyleRegions: [HitTestRegion.HandlerID: PointerShape] = [:]

    /// The shapes controls filed for their own regions this frame — the
    /// I-beam over a text field — cleared with the handler table. See
    /// ``fileControlPointerShape(_:for:in:)``.
    var controlPointerShapes: [HitTestRegion.HandlerID: PointerShape] = [:]

    /// The controls this frame that move a cursor of their own to the pointer
    /// when the focus follows it — a `List`'s row — by the id of the region
    /// carrying their focus id, cleared with the handler table. See
    /// ``filePointerFocusFollower(for:in:_:)``.
    var pointerFocusFollowers: [HitTestRegion.HandlerID: (MouseEvent) -> Bool] = [:]

    /// The regions this frame that name a control for the focus following the
    /// pointer without carrying its focus id — a control's label
    /// (`_LabelledControlRow`) — with the focus id each names, cleared with
    /// the handler table. See ``filePointerFocusName(_:for:in:)``.
    var pointerFocusNames: [HitTestRegion.HandlerID: String] = [:]

    /// The regions this frame that a left press focuses a view through —
    /// `.focusable()`'s, with `.edit` among its interactions — with the view
    /// each focuses, cleared with the handler table. See
    /// ``fileClickFocus(_:manager:for:in:)``.
    var clickFocusTargets: [HitTestRegion.HandlerID: ClickFocusTarget] = [:]

    /// For each region the pointer's shape is read from, the styles and the
    /// see-through wrappers whose views it is inside, this frame, cleared with
    /// the handler table: what tells a region nested in another from one that
    /// merely overlaps it, which the order of the regions cannot
    /// (``resolvePointerShape(at:y:)``).
    var pointerShapeEnclosures: [HitTestRegion.HandlerID: [HitTestRegion.HandlerID]] = [:]

    /// The controls this frame whose regions cover their content without
    /// hiding its pointer shapes — `.draggable`, `.onMouseEvent` — where the
    /// content holds one, cleared with the handler table. See
    /// ``fileSeeThroughPointerShapes(for:over:in:)``.
    var pointerShapeWrappers: Set<HitTestRegion.HandlerID> = []

    /// The shape under the pointer as last resolved, and whether the pointer
    /// or the regions have moved since (``pointerShapeUnderPointer()``).
    var resolvedPointerShape: PointerShape?
    var pointerShapeIsStale = false

    /// The handlers registered as taking no plain left press this frame
    /// (``registerPassive(in:_:)``), cleared with the handler table.
    private var passiveIDs: Set<HitTestRegion.HandlerID> = []

    /// The handlers the app wrote, registered this frame
    /// (``registerApplicationHandler(in:_:)``), cleared with the handler
    /// table. Read by the hover machine, which treats them as observers.
    private(set) var applicationHandlerIDs: Set<HitTestRegion.HandlerID> = []

    /// The handlers registered to hear the wheel alone this frame
    /// (``registerWheelHandler(in:_:)``), cleared with the handler table.
    var wheelHandlerIDs: Set<HitTestRegion.HandlerID> = []

    /// Where the cursor last reported motion, so a reshaped tree can be
    /// re-resolved against a RESTING cursor, and a report from the cell it
    /// was already on told from a move.
    var lastMotionPosition: (x: Int, y: Int)?

    /// Where the pointer rests while that is known: the cell of the last
    /// report of its motion — a move, or a drag's, which arrives as
    /// `.dragged` and never as `.moved` — or `nil` from when the terminal may
    /// have stopped reporting where it goes until it next does.
    ///
    /// Not a press's cell, a release's or a wheel tick's. While motion is
    /// reported the terminal reports the move to that cell first, so they add
    /// nothing; and a press reported with no move before it — a script's
    /// right-click — made its cell where the pointer rests for the reshape the
    /// press itself caused, which entered the row of the context menu it
    /// opened under the pointer, a pointer-opened menu with its first item
    /// highlighted (the Stress menus session).
    ///
    /// But one reported at ANOTHER cell forgets it: the pointer has left the
    /// cell it rested on without a report of the way (a script, a terminal
    /// that dropped the moves), and kept, that cell went on counting as under
    /// the pointer. A menu dragged from and then clicked open again from its
    /// trigger lit, as it opened, the row the drag had ended on, so Down went
    /// to the row below it (the Stress menus session again, at step 181).
    ///
    /// Forgotten when the terminal's reporting stops covering motion (a
    /// frame-final support without it, ``setActiveSupport(_:isFrameFinal:)``)
    /// and when it stops reporting the pointer at all (a suspend,
    /// ``pointerLeft()``): the pointer can go anywhere unheard after
    /// either, and ``lastMotionPosition`` goes on naming the cell it left.
    /// A reshape enters only what it slides under a position known here
    /// (``reconciled(_:to:at:entering:)``). The reason:
    /// once a lane resting on nothing entered what a reshape put under the
    /// pointer in an app that declares no motion of its own, a page that asks
    /// none, a Ctrl-Z, or a drag reported as `.dragged` left the last `.moved`
    /// behind, and a later reshape entered the view it slid under that cell
    /// — a help shown for a view the pointer was not on.
    ///
    /// The cell the pointer's shape is resolved at, too, so a change marks
    /// that answer stale (``pointerShapeUnderPointer()``).
    var restingPosition: (x: Int, y: Int)? {
        didSet { pointerShapeIsStale = true }
    }

    /// Where the pointer rests, in the screen's coordinates, while that is
    /// known: see ``restingPosition``. `nil` before it has reported any.
    package var restingPointer: (x: Int, y: Int)? { restingPosition }

    /// How many times the pointer has been reported moving to a cell other
    /// than the one it rested on (``restingPosition``): a move or a drag
    /// reported anywhere else, or anywhere at all while where it rests is not
    /// known. A report at the cell it rests on is not motion.
    ///
    /// What a menu the keyboard opened compares against the count it took as
    /// it opened, to know whether the pointer has moved since
    /// (``pointerHasMoved(since:)``, `MenuHighlight.pointerStillSince(in:)`).
    package private(set) var pointerMoves = 0

    /// Whether the pointer has moved since ``pointerMoves`` was `count`;
    /// `true` when there is no count to compare with.
    package func pointerHasMoved(since count: Int?) -> Bool {
        count.map { $0 != pointerMoves } ?? true
    }

    /// Per-frame feature requests posted by view modifiers that
    /// genuinely need a higher mouse-tracking level than the base
    /// configuration provides (e.g. an ``.onHover`` modifier asks
    /// for motion). Cleared every `beginRenderPass`; the AppRunner
    /// merges this with the base ``MouseSupport`` configuration to
    /// decide which terminal tracking mode to apply.
    private var requestedFeatures: MouseSupport = .disabled

    /// An optional view-level override of the entire ``MouseSupport``
    /// configuration. Set via the ``View/mouseSupport(_:)`` modifier
    /// during a render pass; replaces (rather than unions) the
    /// scene-level base config for that frame. Cleared every
    /// `beginRenderPass`. The latest setter wins — innermost
    /// `.mouseSupport(...)` in the view tree takes effect.
    private var configOverride: MouseSupport?

    /// The effective ``MouseSupport`` configuration in force for the
    /// dispatching of incoming events. Set by the AppRunner each
    /// frame before processing input. Determines which kinds of
    /// events the dispatcher will forward to handlers — for example
    /// if `clicks` is false, click events arriving from the
    /// terminal are silently dropped.
    private var activeSupport: MouseSupport = .standard

    /// A recorded button press, used to synthesise ``MouseEvent/clickCount``
    /// for the matching release and to carry the press's modifier state onto
    /// it (some terminals drop the SGR modifier bits on the release report).
    private struct LastClick {
        var button: MouseButton
        var x: Int
        var y: Int
        var timeNanos: UInt64
        var count: Int
        var shift: Bool
        var ctrl: Bool
        var meta: Bool
        /// Whether the press is still awaiting its matching release. Only an
        /// in-flight press donates its count/modifiers to a release — a stray
        /// release arriving long after (terminal quirk, or a press filtered by
        /// a mid-click config change) must not inherit stale state and read as
        /// a phantom modifier-click.
        var inFlight = true
    }

    /// The most recent button press. A press within ``multiClickWindow``
    /// of the previous one, on the same button and (near) the same cell,
    /// increments the count.
    private var lastClick: LastClick?

    /// The cell the button currently down was pressed on, or `nil` when no
    /// press is in flight. Only the ORIGIN is kept: what a held gesture needs
    /// to know is whether it has moved at all, not how far.
    private var pressOrigin: (x: Int, y: Int)?

    /// Whether the cursor has left the cell it was pressed on, for the gesture
    /// currently in flight. See ``endsHeldGesture(_:)``.
    private(set) var pointerMovedSincePress = false

    /// The last press or drag report the controls were told of.
    private var lastDragReport: MouseEvent?

    /// The region the held gesture's last drag was hit-tested to, while a
    /// press handed back to live hit-testing (``handOffGesture()``) is held —
    /// what ``redeliverHeldDrag()`` compares a reshaped frame against.
    private var heldDragTarget: HitTestRegion.HandlerID?

    /// The pop-up menu the press in flight opened, or `nil` when it opened
    /// none — see ``pressOpenedPopup(_:)``. Unlike ``gestureHandedOff`` this
    /// stands for the whole gesture, not for one handler call, because the
    /// question it answers is asked by a *different* handler on the release.
    private var pressPopup: OpenedPopup?

    /// Whether a render pass has begun since the press in flight opened its
    /// pop-up (``pressOpenedPopup(_:)``) — not since the press: the gesture
    /// arena can hold a press back over frames and hand it to the control
    /// that opens the pop-up only partway through its drag.
    private var renderedSincePopupOpened = false

    /// Buttons whose press was handed back to live hit-testing rather than
    /// captured — see ``handOffGesture()``.
    ///
    /// These are the only presses whose release legitimately arrives with no
    /// capture to route it, and the release has somewhere real to go: the menu
    /// the press opened. Everything else that reaches a release with no capture
    /// is a release whose press went somewhere this control never heard about.
    var handedOffPresses: Set<MouseButton> = []

    /// The gestures attached this frame (``View/gesture(_:including:)`` and
    /// its siblings), by the handler id of the region each filed. Cleared with
    /// the handler table. See ``GestureArena``.
    var gestureRoles: [HitTestRegion.HandlerID: GestureRole] = [:]

    // Given up at the disable: decisions B-F2-2.
    /// The gestures a disabled view kept from an earlier frame, by
    /// participant: filed by the walk so an arena can give them up at the
    /// disable (``fileDisabledGesture(_:in:)``). Cleared
    /// with the handler table.
    var disabledGestureParticipants: Set<ObjectIdentifier> = []

    /// The regions that take a left press only for its click, by handler id —
    /// see ``PressRole``. Cleared with the handler table, refiled by every walk
    /// (and every memo replay) that registers them.
    var pressRoles: [HitTestRegion.HandlerID: PressRole] = [:]

    /// The controls whose press is a recogniser, by handler id — see
    /// ``ClickRecognizer``. Cleared with the handler table, refiled by every
    /// walk (and every memo replay) that registers them.
    var clickRecognizers: [HitTestRegion.HandlerID: ClickRecognizer] = [:]

    /// The surfaces a drag starts from, by handler id: each takes a press to
    /// learn whether it becomes a drag (``fileDragHandle(_:in:)``). Cleared
    /// and refiled as ``clickRecognizers`` is.
    var dragHandles: Set<HitTestRegion.HandlerID> = []

    /// What is hovered inside the drag handle under the pointer, which is one
    /// region to the hover lanes. Kept here, as the handle's closure is made
    /// again by the very frame that draws a child lit.
    var hoveredInDragHandle: Set<HitTestRegion.HandlerID> = []

    /// The selection scopes on screen — a ``View/textSelection(_:)``'s, and a
    /// bordered container's interior — by the handler id of the region each
    /// filed. Cleared with the handler table.
    private(set) var selectionScopes: [HitTestRegion.HandlerID: SelectionScope] = [:]

    /// Whether an enabled ``View/textSelection(_:)`` scope has been filed this
    /// walk: what a `List` or a `Table` asks, after drawing its rows, to learn
    /// whether a row's own text is selectable (`Text(name).textSelection(.enabled)`
    /// in a row) — the rows' environment never reaches the list. One flag,
    /// so a list in an app with no enabled scope pays one read.
    package var hasEnabledSelectionScope: Bool { enabledSelectionScopeCount > 0 }

    /// How many enabled ``View/textSelection(_:)`` scopes have been filed this
    /// walk — read before and after a `Table` draws its cells, to learn whether
    /// they filed any.
    package var enabledSelectionScopeCount: Int { _enabledSelectionScopeCount }

    /// ``enabledSelectionScopeCount``'s storage: private, under the `package` accessor
    /// (CONTRIBUTING.md, "Crossing a module boundary").
    private var _enabledSelectionScopeCount = 0

    /// Files a scope's answer for the region whose handler `id` names: the
    /// registration's, and its replay's from a memo's journal.
    /// The scope the region whose handler `id` names files, if any: a
    /// bordered container's interior by its reserved id, the rest as filed.
    func selectionScope(of id: HitTestRegion.HandlerID) -> SelectionScope? {
        id == .selectionInterior ? .interior : selectionScopes[id]
    }

    func fileSelectionScope(_ scope: SelectionScope, for id: HitTestRegion.HandlerID) {
        selectionScopes[id] = scope
        if scope == .enabled { _enabledSelectionScopeCount += 1 }
    }

    /// The gestures contending for the left button, an arena per press,
    /// oldest first: built at a press that lands on a gesture, kept until
    /// every one of them has decided — which can be after the release, for a
    /// tap waiting on its next click, and after later presses, which do not
    /// give a waiting gesture up (``GestureArena``). The last is the current
    /// press's while its button is down.
    var gestureArenas: [GestureArena] = []

    /// Whether a walk has filed gestures since the arenas last asked which
    /// of theirs the frame on screen still files: set as a walk begins, and
    /// cleared by the first arena input after it, so the question is asked
    /// once per walk, and only while an arena exists.
    var gestureFilingsUnread = false

    /// TUI's own longest gap between successive clicks for them to count as
    /// one multi-click sequence: 400 ms, a common desktop double-click
    /// threshold.
    package static let standardMultiClickWindow = Duration.milliseconds(400)

    /// The longest gap between successive clicks for them to count as one
    /// multi-click sequence: the host's double-click speed where the app runner
    /// read one where the user is at the machine (Windows's, 500 ms by
    /// default), else ``standardMultiClickWindow``.
    package var multiClickWindow = MouseEventDispatcher.standardMultiClickWindow

    /// Monotonic time source (nanoseconds): the clock an event's arrival is
    /// read on, both for a press's place in a multi-click sequence and for the
    /// hover that starts a tooltip's delay (`HelpModifier`). Defaults to the
    /// same clock the run loop uses; injectable for tests, and a `HeadlessApp`
    /// runs it on its caller's time.
    package var nowNanos: () -> UInt64 { get { _nowNanos } set { _nowNanos = newValue } }

    /// ``nowNanos``'s storage: private, under the `package` accessor
    /// (CONTRIBUTING.md, "Crossing a module boundary").
    private var _nowNanos: () -> UInt64 = { MonotonicClock.nowNanoseconds }

    init() {}
}

// MARK: - Internal API

extension MouseEventDispatcher {
    /// Resets the dispatcher's per-frame state.
    ///
    /// Called by ``RenderLoop`` at the start of every render pass. The
    /// drag-capture map (`pressedHandlers`) is intentionally *not*
    /// cleared here — captures span multiple frames, ended only by the
    /// matching `.released`.
    package func beginRenderPass() {
        // Retain each lane's hovered closure before the table dies — see
        // `HoverSlot.pendingExit`.
        if let exit = retainedExit(for: hover) { hover.pendingExit = exit }
        for index in observedHovers.indices {
            if let exit = retainedExit(for: observedHovers[index]) { observedHovers[index].pendingExit = exit }
        }
        renderedSincePopupOpened = true
        handlers.removeAll(keepingCapacity: true)
        hoverObserverIDs.removeAll(keepingCapacity: true)
        reenteredAfterReshapeIDs.removeAll(keepingCapacity: true)
        pointerStyleRegions.removeAll(keepingCapacity: true)
        controlPointerShapes.removeAll(keepingCapacity: true)
        pointerFocusFollowers.removeAll(keepingCapacity: true)
        pointerFocusNames.removeAll(keepingCapacity: true)
        clickFocusTargets.removeAll(keepingCapacity: true)
        pointerShapeEnclosures.removeAll(keepingCapacity: true)
        pointerShapeWrappers.removeAll(keepingCapacity: true)
        passiveIDs.removeAll(keepingCapacity: true)
        applicationHandlerIDs.removeAll(keepingCapacity: true)
        wheelHandlerIDs.removeAll(keepingCapacity: true)
        gestureRoles.removeAll(keepingCapacity: true)
        disabledGestureParticipants.removeAll(keepingCapacity: true)
        pressRoles.removeAll(keepingCapacity: true)
        clickRecognizers.removeAll(keepingCapacity: true)
        dragHandles.removeAll(keepingCapacity: true)
        selectionScopes.removeAll(keepingCapacity: true)
        _enabledSelectionScopeCount = 0
        gestureFilingsUnread = true
        regions.removeAll(keepingCapacity: true)
        cutTexts.sources.removeAll(keepingCapacity: true)
        cutTexts.onScreen = false
        // The interned ids survive this: only the per-identity slot counters
        // restart, because this runs once per WALK of the scene.
        handlerIDs.beginWalk()
        geometryMarkerIDs.beginWalk()
        geometry.beginWalk()
        requestedFeatures = .disabled
        configOverride = nil
    }

    /// Records that the rendering view tree wants `feature` reported
    /// for the current frame, on top of whatever the base scene-level
    /// ``MouseSupport`` configuration provides.
    ///
    /// Typical caller: an `.onHover` modifier asks for motion so it
    /// can highlight while the cursor is over its content. The
    /// modifier calls this every frame the view is rendered; the
    /// AppRunner takes the union with the base config when deciding
    /// which terminal tracking mode to apply.
    ///
    /// A render walk asks through ``requestFeature(_:in:)``, which also records
    /// the request for the memo that may serve the subtree; this bare form is
    /// what both that and a replay file through.
    func requestFeature(_ feature: MouseFeature) {
        switch feature {
        case .clicks: requestedFeatures.clicks = true
        case .scrolling: requestedFeatures.scrolling = true
        case .drag: requestedFeatures.drag = true
        case .motion: requestedFeatures.motion = true
        case .subCellLocations: requestedFeatures.subCellLocations = true
        }
    }

    /// Asks for `feature` on behalf of the control `context` is rendering.
    ///
    /// The request is per-frame state exactly as the handler table is — emptied
    /// before every walk, refilled by whatever renders — so a control served
    /// from a value memo would stop asking. A page whose only control that
    /// lifts under the pointer is memoised would then be told nothing about
    /// where the pointer is, and its hover would die on the first frame the
    /// cache answered. So this declares a replayable effect and records the
    /// request beside the handler registration it accompanies.
    ///
    /// Required of every render-walk caller rather than defaulted, so the
    /// compiler asks the question of the next control somebody writes: the
    /// silent version of this is a control that stops hearing the pointer on
    /// the frames it is served.
    @MainActor
    package func requestFeature(_ feature: MouseFeature, in context: RenderContext) {
        requestFeature(feature)
        guard !context.isMeasuring else { return }
        context.environment.volatileReadTracker?.recordReplayableEffect()
        guard let journal = context.recordingEffectJournal else { return }
        journal.append(
            EffectJournal.Entry(
                kind: MouseHandlerRegistrar.featureKind,
                channelToken: context.environment.keyChannelToken
            ) { replay in
                MouseHandlerRegistrar.requestFeature(feature, context: replay)
            })
    }

    /// Returns the effective ``MouseSupport`` for the current frame.
    ///
    /// Resolution order:
    /// 1. If a view-level override was posted this frame (via
    ///    ``setConfigOverride(_:)``), it replaces the scene base.
    /// 2. Otherwise, the scene base is used.
    /// 3. Either way, per-frame feature requests are unioned on top,
    ///    so a modifier that needs `motion` always gets it
    ///    regardless of which level set the base.
    package func effectiveSupport(baseConfig: MouseSupport) -> MouseSupport {
        let base = configOverride ?? baseConfig
        var support = base.union(with: requestedFeatures)
        // The focus following the pointer hears every move, but never turns
        // reporting on where the app left the clicks to the terminal.
        // Nor does a text cut to fit, whose tooltip the pointer asks for.
        if pointerFocusManager != nil || cutTexts.onScreen, support.clicks { support.motion = true }
        return support
    }

    /// Replaces the per-frame ``MouseSupport`` configuration with
    /// `support`. Called by the ``View/mouseSupport(_:)`` view
    /// modifier during render. Last setter wins; cleared at the
    /// start of every render pass.
    func setConfigOverride(_ support: MouseSupport) {
        configOverride = support
    }

    /// Updates the effective configuration used to filter incoming events.
    ///
    /// Two callers: the render pass sets the scene BASE mid-frame (so events
    /// queued from the previous frame filter against the right floor), and
    /// the AppRunner sets the frame-final effective (base ∪ per-frame feature
    /// requests) after the render — `isFrameFinal: true`, the value the
    /// terminal's reporting mode is actually switched to.
    @MainActor
    package func setActiveSupport(_ support: MouseSupport, isFrameFinal: Bool = false) {
        // A frame-final downgrade below clicks turns the terminal's button
        // reporting off — mid-gesture (a page with `.mouseSupport(.disabled)`
        // reached by keyboard while a button is held), the release that would
        // unwind the gesture will never arrive. Without this the press
        // captures stayed stranded forever — routing every later event for
        // that button to a dead frame's closure once reporting came back —
        // and an armed drag auto-scroll kept scrolling a list under a button
        // nobody was holding. There is no real release to deliver, so cancel
        // what is in flight and forget the captures.
        //
        // Frame-final ONLY: the mid-frame base set is a filtering floor, not
        // a terminal mode change — treating it as a downgrade cancelled the
        // gesture every frame whenever a dialog's per-frame request elevated
        // clicks above a click-less scene base (base → effective → base…).
        if isFrameFinal {
            if frameFinalSupport.clicks, !support.clicks { cancelForLostReporting() }
            // Unreported from here, the pointer's moves leave its last report
            // behind (`restingPosition`).
            if !support.motion { restingPosition = nil }
            frameFinalSupport = support
        }
        activeSupport = support
    }

    /// Returns whether an event of the given phase should be
    /// forwarded to handlers, given the currently active
    /// ``MouseSupport`` configuration.
    private func eventIsAllowed(_ event: MouseEvent) -> Bool {
        switch event.phase {
        case .scrolled: return activeSupport.scrolling
        case .pressed, .released: return activeSupport.clicks
        case .dragged: return activeSupport.drag
        case .moved: return activeSupport.motion
        case .entered, .exited:
            // Synthetic phases — generated internally by the
            // dispatcher, never coming from the terminal. They
            // ride alongside the underlying `.moved` event's
            // permission.
            return activeSupport.motion
        }
    }

    /// Records the hit-test regions extracted from the root buffer
    /// after compositing.
    ///
    /// The regions arrive in registration order (outer-most first).
    /// The dispatcher reverses that during dispatch so the innermost
    /// matching handler wins — same intuition as a tap dispatched in a
    /// SwiftUI / AppKit view tree.
    ///
    /// - Returns: What the reshape did under the pointer that the next frame
    ///   has to draw: a held drag delivered again (``redeliverHeldDrag()``),
    ///   a hover transition a handler said meant something
    ///   (``reconcileHoverAfterReshape()``), or a drag in flight moved to
    ///   another drop destination (``DragAndDropSession/retargetAfterReshape()``).
    @discardableResult
    package func setRegions(_ regions: [HitTestRegion]) -> ReshapeOutcome {
        self.regions = regions
        pointerShapeIsStale = true
        var outcome: ReshapeOutcome = []
        if reconcileHoverAfterReshape() { outcome.insert(.movedHover) }
        if redeliverHeldDrag() { outcome.insert(.redeliveredHeldDrag) }
        // A payload in hand: the destination under the pointer is asked again
        // here, where this frame's targets and rectangles both are, and not at
        // the top of the next frame, which still has the last frame's.
        // A drop held for the frame that gathers a list's selection is made
        // once that frame is drawn, which this is.
        if dragAndDropSession?.dropHeldRelease() == true { outcome.insert(.droppedHeldRelease) }
        if dragAndDropSession?.retargetAfterReshape() == true { outcome.insert(.retargetedDrag) }
        return outcome
    }

    /// Hands a held gesture's drag again to a region the reshape put under
    /// the pointer.
    ///
    /// A menu row is lit by the held pointer's drags (a terminal reports a
    /// held move as a drag, never as motion, so the hover lanes above never
    /// see it), and a drag arrives only when the pointer moves. The keyboard
    /// can move the rows without it: Home, End or a Page key scrolls a menu
    /// still held open, and the pointer is then on another option — the one
    /// the release will choose — while the highlight stayed where the key put
    /// it. The wheel re-lights the row itself, from inside the menu; a key
    /// reaches the menu before the rows move, so it falls to here.
    ///
    /// Only for a press handed back to live hit-testing, the menus' gestures:
    /// a captured press hears every drag at its own handler wherever the
    /// pointer is, and nothing slides under it. And only once that gesture
    /// has dragged somewhere (``heldDragTarget``), and only when the region
    /// now under the pointer is another control — a menu's rows are filed per
    /// OPTION, so a row scrolled into the pointer's cell is one — so a frame
    /// that moved nothing delivers nothing, and asks for no frame after it.
    ///
    /// A press that opened a menu and has not moved since has dragged nowhere,
    /// and its pointer rests on whatever row the menu drew under it. That row
    /// is taken as where it is — a baseline, delivered nothing — on the first
    /// frame the menu is on screen, so a key that then scrolls another row
    /// under the unmoved pointer lights that one, as it does for a pointer that
    /// had dragged. (Not from the press itself: the menu arriving under the
    /// pointer would then count as a row sliding under it, and a plain click
    /// would light, and its release choose, whatever row it opened under.)
    private func redeliverHeldDrag() -> Bool {
        // Where the pointer rests, or — a press not moved since, in a terminal
        // that reports no plain motion — where it pressed. Only for this: a
        // press counted as where the pointer rests for the hover too would
        // light the row a context menu opened under it, which a menu the
        // pointer opened must not do until the pointer moves.
        guard let position = restingPosition ?? (pointerMovedSincePress ? nil : pressOrigin),
            let button = handedOffPresses.first(where: { pressedHandlers[$0] == nil })
        else { return false }
        let matching = matchingRegions(at: position.x, y: position.y, click: true)
        guard let target = heldDragTarget else {
            if pressPopup != nil, pressPopupIsOnScreen { heldDragTarget = matching.first?.handlerID }
            return false
        }
        guard let under = matching.first, under.handlerID != target else { return false }
        let drag = MouseEvent(button: button, phase: .dragged, x: position.x, y: position.y)
        heldDragTarget = under.handlerID
        for region in matching where offer(drag, to: region) != .declined {
            heldDragTarget = region.handlerID
            return true
        }
        return false
    }

    /// Registers `handler` under a fresh id that names no control.
    ///
    /// The mint for a registration with no view identity to intern against: a
    /// test driving the dispatcher directly. Everything a render walk registers
    /// goes through ``register(in:_:)`` instead, so that its id is the
    /// control's own rather than its position in the walk.
    func register(_ handler: @escaping (MouseEvent) -> Bool) -> HitTestRegion.HandlerID {
        register(id: handlerIDs.freshID(), handler)
    }

    /// Files `handler` under `id`: the one write of the handler table, so the
    /// interned and the fresh paths cannot drift apart.
    func register(
        id: HitTestRegion.HandlerID, _ handler: @escaping (MouseEvent) -> Bool
    ) -> HitTestRegion.HandlerID {
        handlers[id] = MouseHandler(handle: handler)
        return id
    }

    /// Records that `id`'s handler watches the pointer rather than being the
    /// control under it — see ``registerHoverObserver(in:_:)``.
    func noteHoverObserver(_ id: HitTestRegion.HandlerID) {
        hoverObserverIDs.insert(id)
    }

    /// Records that `id`'s handler never takes a plain left press — see
    /// ``registerPassive(in:_:)``.
    func notePassive(_ id: HitTestRegion.HandlerID) {
        passiveIDs.insert(id)
    }

    /// Records that `id`'s handler is the app's own closure — see
    /// ``registerApplicationHandler(in:_:)``.
    func noteApplicationHandler(_ id: HitTestRegion.HandlerID) {
        applicationHandlerIDs.insert(id)
    }

    /// Whether the region `id` names is the app's own closure, whose answer
    /// to a plain left press TUI learns only by offering it one
    /// (``registerApplicationHandler(in:_:)``).
    func isApplicationHandler(_ id: HitTestRegion.HandlerID) -> Bool {
        applicationHandlerIDs.contains(id)
    }

    /// Whether the region `id` names is known to take no plain left press:
    /// a hover observer (a ``View/textSelection(_:)`` scope, `.onHover`,
    /// `help(_:)`, a gesture's region, which hears the pointer through its
    /// arena), a passive region (``registerPassive(in:_:)``), or one with no
    /// handler. Anything else may be a control, and is taken for one — but
    /// the app's own closure (``isApplicationHandler(_:)``), which can be
    /// asked only by being offered the press.
    func takesNoPlainLeftPress(_ id: HitTestRegion.HandlerID) -> Bool {
        handlers[id] == nil || hoverObserverIDs.contains(id) || passiveIDs.contains(id)
    }

    /// Records that `id`'s handler hears the wheel and nothing else — see
    /// ``registerWheelHandler(in:_:)``.
    func noteWheelHandler(_ id: HitTestRegion.HandlerID) {
        wheelHandlerIDs.insert(id)
    }

    /// Whether `id`'s handler hears the wheel and nothing else — see
    /// ``registerWheelHandler(in:_:)``.
    func isWheelHandler(_ id: HitTestRegion.HandlerID) -> Bool {
        wheelHandlerIDs.contains(id)
    }

    /// How many handlers this walk has registered so far.
    ///
    /// For the headless bench (`HeadlessInputChannels`), which otherwise has no
    /// way to see whether the tree it rendered registered anything at all — the
    /// failure mode being a bench that measures controls with their pointer half
    /// missing and says nothing about it.
    var handlerCount: Int { handlers.count }

    /// The handler registered under `id` this frame, if any.
    ///
    /// Lets a wrapping modifier forward events to its content's handlers —
    /// ``DraggableModifier`` resolves its content's regions to closures at
    /// render time (an id outlives the walk but its entry in this table does
    /// not, and a control that stops rendering leaves nothing to look up — the
    /// same reasoning as `PressCapture`) so a click or hover on the draggable
    /// surface can reach the interactive children beneath it.
    func handler(for id: HitTestRegion.HandlerID) -> ((MouseEvent) -> Bool)? {
        handlers[id]?.handle
    }

    /// The view the handler `id` names was registered for, which an event it
    /// takes is dispatched from (``StateRegistration/dispatchingIdentity``).
    func owner(of id: HitTestRegion.HandlerID) -> ViewIdentity? {
        handlerIDs.owners[id]
    }

    /// Called by a handler *while it is consuming a press* to give the rest of
    /// the gesture away: the `.dragged` / `.released` events that follow are
    /// hit-tested live, against whatever is on screen by then, instead of being
    /// routed back here by drag capture.
    ///
    /// This is how a pop-up button tracks like a Mac menu. The press opens the
    /// menu, and from that moment the gesture belongs to the MENU — dragging
    /// highlights the row under the pointer and releasing over one chooses it.
    /// Capture is exactly wrong for that: it would send every later event back
    /// to the button, which is no longer the control the user is pointing at.
    ///
    /// The ordinary press keeps its capture, and should: it is what lets you
    /// press a button, slide off it, and release to cancel.
    ///
    /// A press that hands off says too that it opened a pop-up
    /// (``pressOpenedPopup(_:)``), and until a render pass has begun since
    /// then, or once its opener says it is closed, there is nothing of it on
    /// screen to hit-test against: the dispatcher spends those drags and that
    /// release itself.
    package func handOffGesture() {
        gestureHandedOff = true
    }

    /// A pop-up a press opened, as the dispatcher holds it for the rest of
    /// that press's gesture — see ``pressOpenedPopup(_:)``.
    ///
    /// A class, not a struct of its two closures, for the menu trigger that
    /// carries one (``Button/menuTrigger(_:)``): every `Button` stores the
    /// optional, and an optional reference is one word, `nil` for a plain
    /// button and read by the measure memo's value hash as plain bytes — where
    /// the closures' optional was four words and a typed step in every
    /// button's hash. The pop-up states that hand one out build it once
    /// (``MenuPopupState/openedPopup``).
    package final class OpenedPopup {
        /// Whether the pop-up is still open — which the dispatcher takes to
        /// mean drawn, once a render pass has begun since it opened, so an
        /// opener must never say open while it draws nothing (a `Picker` with
        /// no options closes itself on its frame). One that closed — a row menu
        /// that built nothing does on the frame after its press, Escape closes
        /// any with the button still held — is not on screen to take the rest
        /// of the gesture, though a frame has gone by.
        let isOpen: () -> Bool

        /// Closes the pop-up, without choosing anything. Idempotent.
        let close: () -> Void

        package init(isOpen: @escaping () -> Bool, close: @escaping () -> Void) {
            self.isOpen = isOpen
            self.close = close
        }
    }

    /// Called by a handler *while it is consuming a press* to say that press
    /// OPENED a pop-up menu, so the release ending the same click is already
    /// spoken for. See ``endsPopupOpeningClick(_:)``.
    ///
    /// Until a render pass has begun since this call, and once the pop-up's
    /// `isOpen` says it is closed, the dispatcher spends the drags and the
    /// release of the gesture itself (``routeAgainstItsPress(_:)``):
    /// hit-tested live, they would land on whatever lies where the pop-up is
    /// not — on a control that never saw a press. Since this call, not since
    /// the press: a press the gesture arena held back (a tap ranked ahead of
    /// the control) reaches its opener only when a drag fails the tap, frames
    /// after it went down.
    ///
    /// - Parameter popup: The pop-up: whether it is open, and how to close it
    ///   if the gesture ends in a held release (``endsHeldGesture(_:)``)
    ///   while it is not on screen. Drawn, a pop-up closes on such a release
    ///   itself, wherever it lands: the dismiss backdrop closes it, its chrome
    ///   does, and a row it lands on runs and closes it. Undrawn — the press
    ///   and its release came in one input batch — the dispatcher spends the
    ///   release and closes it, without choosing anything: the user let go
    ///   before the menu was there to see.
    package func pressOpenedPopup(_ popup: OpenedPopup) {
        pressPopup = popup
        renderedSincePopupOpened = false
    }

    /// Whether the pop-up the press in flight opened is on screen to take the
    /// rest of its gesture: a render pass has begun since it opened, and its
    /// opener says it is still open (``OpenedPopup/isOpen``).
    private var pressPopupIsOnScreen: Bool {
        renderedSincePopupOpened && pressPopup?.isOpen() != false
    }

    /// Whether `event` is a button-release that ends a press-and-**hold** rather
    /// than one that merely completes a click.
    ///
    /// The distinction an open menu lives on. A menu opened by a press owns the
    /// rest of that gesture — drag down the rows, release on one to run it — so
    /// letting the button up is the user's answer, and away from every row the
    /// answer is "never mind": the menu goes. But a menu opened by a plain CLICK
    /// is sticky, staying up to be picked from at leisure, and the release that
    /// ends *that* click also lands away from every row (on the trigger, or on
    /// the menu's own top border, which is where a context menu anchors itself).
    /// Closing on that one would make a quick click open and shut the menu in a
    /// single gesture.
    ///
    /// Nothing in the event stream separates the two except whether the pointer
    /// moved, which only the dispatcher sees whole: a terminal reports a held
    /// move as a `.dragged` at the new cell, and the handler that would ask has
    /// no memory across the frames a gesture spans. So the bookkeeping lives
    /// here, beside the drag capture and the click count.
    ///
    /// A hold that never moves therefore reads as a click. That is the right way
    /// round: there is no clock in the event stream either, and treating a
    /// motionless gesture as a click leaves the menu up, which is recoverable —
    /// treating it as a hold would shut the menu under a user who was still
    /// deciding.
    func endsHeldGesture(_ event: MouseEvent) -> Bool {
        event.phase == .released && !event.button.isWheel && pointerMovedSincePress
    }

    /// Whether `event` is the release that merely ends the CLICK which opened a
    /// pop-up menu — the other half of ``endsHeldGesture(_:)``.
    ///
    /// A menu may be placed over the control that opened it: a drop-down taller
    /// than the space below it covers its own pop-up button, exactly as it does
    /// on a Mac, so the release ending the opening click lands on a menu ROW.
    /// That release must not choose it. The press was spent on opening the menu;
    /// only a release that went somewhere first (``endsHeldGesture(_:)``) is the
    /// user answering the menu they were just shown.
    ///
    /// - Precondition: the opening handler said so, via
    ///   ``pressOpenedPopup(_:)``. Without that this cannot be
    ///   distinguished from an ordinary click on a row of a menu that was
    ///   already open, which of course *does* choose it.
    func endsPopupOpeningClick(_ event: MouseEvent) -> Bool {
        event.phase == .released && !event.button.isWheel
            && pressPopup != nil && !pointerMovedSincePress
    }

    /// Updates where the pointer rests (``restingPosition``) from any report:
    /// every report of its motion says where it is, a dropped one too — a
    /// drag's moves arrive as `.dragged`, never as `.moved`. A press, a release
    /// or a wheel tick at another cell is not motion, but it says the pointer
    /// has left the cell it rested on, unreported: from there it rests nowhere
    /// known. A report of motion at another cell counts as a move
    /// (``pointerMoves``).
    private func notePointerReport(_ event: MouseEvent) {
        if event.phase == .moved || event.phase == .dragged {
            if restingPosition.map({ $0.x != event.x || $0.y != event.y }) ?? true { pointerMoves &+= 1 }
            restingPosition = (event.x, event.y)
        } else if let resting = restingPosition, resting.x != event.x || resting.y != event.y {
            restingPosition = nil
        }
    }

    /// Updates the press-and-hold bookkeeping ``endsHeldGesture(_:)`` reads.
    ///
    /// Called for every event the dispatcher accepts, before any routing, so the
    /// record covers the whole gesture however it is routed — captured, handed
    /// off, or consumed by nobody at all.
    private func trackHeldGesture(_ event: MouseEvent) {
        switch event.phase {
        case .pressed:
            if event.button == .left { leftPressCount &+= 1 }
            pressOrigin = (event.x, event.y)
            lastDragReport = event
            pointerMovedSincePress = false
            heldDragTarget = nil
            // Cleared before the press is routed, so the handler about to
            // consume it can set it (see ``pressOpenedPopup(_:)``, which
            // starts the render count with it).
            pressPopup = nil
            // A new press supersedes any record of the last one, whose release
            // evidently never arrived (a lost release, a mouse-mode change
            // mid-gesture). Otherwise that record would let one later unpaired
            // release through.
            handedOffPresses.remove(event.button)
        case .dragged:
            guard let origin = pressOrigin else { return }
            if origin.x != event.x || origin.y != event.y { pointerMovedSincePress = true }
        default:
            break
        }
    }

    // The drag left in flight was found in hunt DND-3.
    /// Ends a pointer drag whose release never arrived, as a left press comes
    /// in with it still in flight: the button came up where nothing reported
    /// it (outside the window, behind a multiplexer), and this press is a new
    /// gesture.
    ///
    /// Before it was told nobody, as ``trackHeldGesture(_:)`` forgets the
    /// last press silently, and the drag stayed in flight for good: the source
    /// drawn blank, the destination targeted, the focus path's keys dead, the
    /// paging keys scrolling whatever the pointer had last pressed on — and a
    /// pointer drag answers no cancel key, so nothing but another drag ended
    /// it. It ends now as a release over nothing would, the
    /// picture walking home, through ``DragAndDropSession/cancelForLostMouseReporting()``,
    /// which unwinds a row reorder too and arms no latch to swallow this
    /// press's own release — unless its release did arrive and waits for the
    /// frame that gathers a list's selection, which drops first
    /// (``DragAndDropSession/supersedeLostRelease()``). The press that began the drag is given up, as a
    /// gesture arena gives up a press a new one supersedes: its click
    /// recogniser cancelled and its capture let go, so the new press is routed
    /// as any other.
    ///
    /// Not for a carry, which the keyboard holds and a click does not end.
    @MainActor
    func supersedeLostDrag() {
        endLostLeftPress()
        guard let session = dragAndDropSession, session.active != nil, session.carry == nil else { return }
        session.supersedeLostRelease()
        pressedHandlers.removeValue(forKey: .left)?.recognizer?.cancel()
    }

    /// Whether `event` is a drag report that says nothing but where in the cell
    /// the pointer is: pixel reporting sends them, for a gesture to read, which
    /// ``dispatch(_:)`` has given it by now. A control hears what it would hear
    /// from a terminal reporting cells, where a press that wobbles by a pixel has
    /// not been dragged. A change of modifiers is news at any place.
    ///
    /// The app's own closure that took the press hears it, where the pointer
    /// moved within the cell while the terminal is asked where in the cell it
    /// is (``PressCapture/hearsWhereInTheCell``): it reads `MouseEvent/preciseX`
    /// as a gesture reads a location, and hears a move with no button down
    /// within a cell already.
    private func saysOnlyWhereInTheCell(_ event: MouseEvent) -> Bool {
        guard event.phase == .dragged else { return false }
        defer { lastDragReport = event }
        guard let last = lastDragReport,
            last.x == event.x && last.y == event.y && last.shift == event.shift && last.ctrl == event.ctrl
                && last.meta == event.meta
        else { return false }
        let movedWithin = activeSupport.subCellLocations
            && (last.subcellX != event.subcellX || last.subcellY != event.subcellY)
        return !(movedWithin && pressedHandlers[event.button]?.hearsWhereInTheCell == true)
    }

    /// Dispatches one mouse event to the appropriate handler.
    ///
    /// Coordinates in the event passed to the handler are **localised
    /// to the hit region** — `(0, 0)` is the region's top-left corner,
    /// matching SwiftUI's tap-gesture convention. For drag-captured
    /// handlers the same translation is applied (using the original
    /// region's offset) so a drag that leaves the source view simply
    /// produces negative or out-of-bounds local coordinates rather
    /// than re-binding to a different region.
    ///
    /// - Returns: `true` if a handler consumed the event.
    @discardableResult
    @MainActor
    package func dispatch(_ event: MouseEvent) -> Bool {
        // Diagnostic (TUI_DEBUG_FOCUS=1): log every press/release
        // with the click coords (in content-area space), the
        // registered regions, and which — if any — matched. Used to
        // diagnose "I clicked the field but no focus event fired"
        // bugs: tells us whether the click ever reached the
        // dispatcher, whether its category is allowed, and whether
        // any region's geometry covers it. The outer guard is the
        // hot-path branch — when debug is off this is a single
        // global-Bool load and one comparison.
        if FocusDebugLog.isEnabled, event.phase == .pressed || event.phase == .released {
            let regionLines = regions.enumerated().map { index, region in
                let matches = region.contains(x: event.x, y: event.y)
                return "    [\(index)] handler=\(region.handlerID.raw) "
                    + "x=\(region.offsetX)..<\(region.offsetX + region.width) "
                    + "y=\(region.offsetY)..<\(region.offsetY + region.height)"
                    + (matches ? " ← MATCHES" : "")
            }
            FocusDebugLog.write("""
                dispatch \(event.phase) \(event.button)
                  click at (x=\(event.x), y=\(event.y))
                  activeSupport: \(activeSupport)
                  eventIsAllowed: \(eventIsAllowed(event))
                  regions (\(regions.count)):
                \(regionLines.joined(separator: "\n"))
                """)
        }

        notePointerReport(event)
        noteInput()

        // Honour the active MouseSupport configuration: drop events
        // whose category isn't enabled. The terminal may still send
        // them (e.g. wheel events arrive even in click-only mode),
        // but the user asked us not to surface them.
        guard eventIsAllowed(event) else { return false }

        // Synthesise the click count before any routing so every handler —
        // including a drag-captured one — sees the double-click.
        let event = stampClickCount(event)

        // Likewise the press-and-hold record: it has to be up to date before
        // any handler runs, and stay readable *through* the release that ends
        // the gesture, so it is cleared only once that release is fully routed.
        trackHeldGesture(event)
        defer {
            if event.phase == .released {
                // After routing, so whatever the release landed on could ask
                // about the gesture (``endsHeldGesture(_:)``,
                // ``endsPopupOpeningClick(_:)``).
                pressOrigin = nil
                pointerMovedSincePress = false
                heldDragTarget = nil
                pressPopup = nil
            }
        }

        if event.button == .left { settleLostRelease(at: event.phase) }

        // Give the drag-and-drop session the absolute cursor before any
        // localisation (drop targeting hit-tests screen coordinates).
        if event.phase == .pressed || event.phase == .dragged || event.phase == .released {
            dragAndDropSession?.lastAbsoluteEvent = event
        }

        // Bare cursor motion drives the hover state machine —
        // not the normal click routing. See dispatchMotion for
        // the rationale on why we route `.moved` separately.
        if event.phase == .moved {
            return dispatchMotion(event)
        }

        // A left press focuses the `.focusable()` view it lands on before
        // anything inside that view hears it, so a tap gesture or a mouse
        // handler inside the view that takes the press doesn't keep the view
        // from the focus (``focusPressedView(_:)``).
        focusPressedView(event)

        // A press on an attached gesture, and the rest of the button's
        // gesture after one, are ranked in the gesture arena — controls under
        // the press included, which it hands the press when the gestures
        // ahead of them give up. Everything else is ordinary dispatch.
        if let settled = routeThroughGestures(event, matching: { matchingRegions(at: event.x, y: event.y, click: true) }) {
            return settled
        }

        if saysOnlyWhereInTheCell(event) { return false }

        // Drag capture: when a button is currently held, route every
        // subsequent event for that button to the handler that took
        // the press, regardless of where the cursor sits now.
        if event.phase == .dragged || event.phase == .released,
            let settled = routeAgainstItsPress(event)
        {
            return settled
        }
        // Find the matching regions outside-in (innermost first
        // = last-registered first; the dispatcher's contract is
        // that views register in render order, so the inner-
        // most modifier's region is appended last). For click /
        // drag events we hand the event to the innermost match
        // and stop; for wheel events we
        // let the dispatch fall through to the next region when
        // a handler returns false. That's what makes a List or
        // ScrollView scroll even when the cursor lands on top of
        // a Button or TextField inside it — those children don't
        // handle wheel events, so the wheel bubbles past them to
        // the surrounding scroller.
        let matching = matchingRegions(
            at: event.x, y: event.y, includingWheelOnly: event.phase == .scrolled, click: event.phase != .scrolled)
        // A left press a pane's background would take for its click is held
        // until it shows whether it is a click — see ``PressRole`` — and one
        // that nothing takes may start a selection. Any left press ends the
        // selection there was, wherever it lands, as a click does on a Mac.
        // A right press — or a Control-click, where a terminal swallows the
        // right button — on the highlight opens the selection's own menu
        // (Copy); anywhere else it is the app's, as always.
        if event.phase == .pressed, event.button == .right || (event.button == .left && event.ctrl),
            let selection = screenSelection,
            selection.openMenu(at: ScreenSelection.Point(x: event.x, y: event.y))
        {
            // The bookkeeping `.contextMenu`'s opening press does through
            // `handOffGesture()` and `pressOpenedPopup(_:)`: the held drag and
            // the release are the menu's — hit-tested live against its rows
            // once a frame has drawn it, spent here until then — and the
            // release ending a plain click leaves it up. Without it a held drag
            // had nothing captured and was dropped, so the menu's highlight
            // never followed the pointer.
            handedOffPresses.insert(event.button)
            pressOpenedPopup(selection.openedPopup)
            return true
        }
        if event.phase == .pressed, event.button == .left {
            screenSelection?.notePress()
            if !pressRoles.isEmpty || screenSelection != nil {
                return dispatchLeftPress(event, matching: matching)
            }
        }
        guard !matching.isEmpty else { return false }

        // Fall through when the handler declined: `false` means "not mine" for
        // every button, the way it always did for the wheel and the right
        // button (which is what lets a `.contextMenu` on a container open when
        // you right-click a child with no context action of its own). The left
        // button used to STOP at the first matching region regardless — so a
        // decline-everything wrapper region, `.onHover`'s, sat over its own
        // content and made every hover-wrapped control unclickable. A region
        // that wants to BLOCK what is beneath it consumes (returns true), as
        // the dimmed backdrops do.
        for region in matching where offer(event, to: region) != .declined {
            // A handed-off gesture's drag, hit-tested live: where it went is
            // what a reshape is compared against (``redeliverHeldDrag()``).
            if event.phase == .dragged { heldDragTarget = region.handlerID }
            return true
        }
        return false
    }

    /// What a region's handler did with an event offered to it.
    enum Offer: Equatable {
        /// Not its event: offer it to the next region.
        case declined

        /// Consumed. A press is captured, so the rest of its gesture comes
        /// back to the same handler.
        case captured

        /// Consumed, and — a press only — handed back to live hit-testing
        /// (``handOffGesture()``).
        case handedOff
    }

    /// Offers `event` to `region`'s handler, in the region's own coordinates,
    /// and records what consuming a press commits the rest of its gesture to.
    func offer(_ event: MouseEvent, to region: HitTestRegion) -> Offer {
        guard let handler = handlers[region.handlerID] else { return .declined }
        let localized = localize(
            event, byOffsetX: region.localOriginX, offsetY: region.localOriginY)
        gestureHandedOff = false
        guard StateRegistration.dispatching(from: owner(of: region.handlerID), { handler(localized) }) else {
            return .declined
        }
        // A press captures the rest of the gesture — unless the handler handed
        // it off (``handOffGesture()``), which a menu-opening press does so the
        // drag and release find the open menu. That hand-off is recorded,
        // because it is what entitles the release to be hit-tested live with
        // nothing captured.
        guard event.phase == .pressed else { return .captured }
        if gestureHandedOff {
            handedOffPresses.insert(event.button)
            return .handedOff
        }
        pressedHandlers[event.button] = PressCapture(
            handler: handler.handle,
            regionOffsetX: region.localOriginX,
            regionOffsetY: region.localOriginY,
            handlerID: region.handlerID,
            recognizer: event.button == .left ? clickRecognizers[region.handlerID] : nil,
            hearsWhereInTheCell: applicationHandlerIDs.contains(region.handlerID)
        )
        return .captured
    }

    /// Runs `body` — a click given whole, its press and its release, to a
    /// control a gesture arena held back until after the button came up —
    /// with the left button's capture set aside, so that a press under way
    /// meanwhile keeps the control that took it.
    func settingCaptureAside<T>(_ body: () -> T) -> T {
        let underWay = pressedHandlers.removeValue(forKey: .left)
        defer { if let underWay { pressedHandlers[.left] = underWay } }
        return body()
    }

    /// Settles a drag or release against the press that began the gesture.
    ///
    /// - Returns: the dispatch result when the press itself decides the
    ///   event's fate — routed to a live capture, to the legacy-release
    ///   fallback, spent for a pop-up that is not on screen, or dropped for
    ///   having no press behind it at all — and `nil` when the event should go
    ///   on to ordinary live hit-testing.
    @MainActor
    func routeAgainstItsPress(_ event: MouseEvent) -> Bool? {
        // When a button is held, every subsequent event for it goes to the
        // handler that took the press, wherever the cursor sits now.
        if let capture = pressedHandlers[event.button] {
            let previous = capturedDragDeclinedFrame
            capturedDragDeclinedFrame = false
            defer { capturedDragDeclinedFrame = previous }
            // A control whose press is a recognizer: a release off it fails
            // it, and acts on nothing (decisions B89).
            if let recognizer = capture.recognizer {
                routeRecognizedClick(event, to: capture, recognizer: recognizer)
            } else {
                deliver(event, to: capture)
            }
            if event.phase == .released {
                pressedHandlers[event.button] = nil
            }
            return event.phase == .dragged && capturedDragDeclinedFrame ? false : true
        }

        // The drags and the release a pop-up-opening press handed off, while
        // the pop-up is not on screen: before a render pass has begun since it
        // opened — the opening and they came in one input batch — or once its
        // opener says it is closed, as a row menu that built nothing does on
        // the frame after its press.
        // Hit-tested live they land on whatever lies where the pop-up is not,
        // which got a gesture it was never pressed for: a `Toggle` acting on
        // the release toggled, a text field selected to the drag, a row was
        // clicked. Drawn, the pop-up's backdrop takes them. So otherwise the
        // dispatcher spends them itself, as the backdrop would: a held release
        // closes the pop-up, a click's release leaves it up.
        if event.phase == .dragged || event.phase == .released, let pressPopup, !pressPopupIsOnScreen,
            handedOffPresses.contains(event.button)
        {
            if event.phase == .released {
                handedOffPresses.remove(event.button)
                if endsHeldGesture(event) { pressPopup.close() }
            }
            return true
        }

        // A DRAG with nothing captured is the same broken gesture as an
        // unpaired release, and was the one the guard below forgot: the press
        // landed somewhere no control took it (the app header, blank status
        // bar, a dialog's dimmed backdrop, any page background not wrapped in a
        // ScrollView), and every `.dragged` since then is being hit-tested live
        // and handed to whatever the pointer now sits over — a control that
        // never saw a press. `DialogDrag` is the visible victim: it applies the
        // motion from a never-begun anchor, so sweeping a held pointer across a
        // dialog's title row teleports the dialog by the cursor's region-local
        // coordinate.
        //
        // The hand-off is PEEKED, not consumed: a menu-opening press hands the
        // gesture to the menu, which must still see the drags AND the release
        // that follows them.
        // Every button, not only the left: an uncaptured right/middle drag
        // fell through this guard and was hit-tested LIVE, delivered to
        // whatever the pointer crossed — a TextField's .dragged arm assumes
        // its press was claimed and moved its own cursor for a gesture that
        // never touched it.
        if event.phase == .dragged {
            return handedOffPresses.contains(event.button) ? nil : false
        }

        guard event.phase == .released, event.button == .left else { return nil }

        // X10 legacy releases don't identify the button — the parser defaults
        // them to `.left`. If the press arrived as an SGR right/middle report
        // but its release fell back to legacy (which Terminal.app does on some
        // events), the capture for the REAL button would never clear, routing
        // every later event for that button to a stale closure from an old
        // frame. When a left release has no left capture and exactly ONE other
        // capture is in flight, treat it as that press's release. (A stray left
        // release while another button is genuinely held is far rarer than the
        // legacy fallback.)
        if pressedHandlers.count == 1, let (capturedButton, capture) = pressedHandlers.first {
            let localized = localize(
                event, byOffsetX: capture.regionOffsetX, offsetY: capture.regionOffsetY)
            _ = StateRegistration.dispatching(from: capture.handlerID.flatMap(owner(of:))) {
                capture.handler(localized)
            }
            pressedHandlers[capturedButton] = nil
            return true
        }

        // Nothing captured: this is a release whose press the frame's controls
        // never saw — it landed on the page background, or on something that
        // declined it — and the pointer has since travelled over whatever is
        // about to be handed a "click" it was never pressed for. Every control
        // that consumes a left press captures it, so the one legitimate way
        // here is a press that deliberately handed the gesture back: a
        // menu-opening press, whose release belongs to the menu now on screen.
        //
        // Left only. A right press is meant to bubble undeclined (that is how a
        // container's `.contextMenu` catches a right-click on a child), so a
        // right release routinely and correctly arrives with nothing captured —
        // hence the `.left` guard above.
        return handedOffPresses.remove(.left) == nil ? false : nil
    }

    // The click shield: owner ruling O-10 (a), 2026-11-21.
    /// Returns every region containing the given point, ordered
    /// innermost-first (last-registered first). Used by
    /// ``dispatch`` to implement wheel-event fall-through.
    ///
    /// A wheel handler's region (``registerWheelHandler(in:_:)``) is left out
    /// unless `includingWheelOnly`, which only a wheel event's dispatch asks
    /// for: hover, clicks and drop targeting never see it.
    ///
    /// A pointer style's region (``registerPointerStyle(_:over:in:)``) is never
    /// one: it hears nothing, and is read only for the pointer's shape.
    ///
    /// For a `click` — a press, and a drag or release hit-tested live — a
    /// control a later layer is drawn over at the point is left out too: the
    /// layer takes the click there, as it does in SwiftUI
    /// (`HitTestRegion.HandlerID.clickShield(over:)`). Hover, the wheel and
    /// drop targeting still find it.
    func matchingRegions(
        at x: Int, y: Int, includingWheelOnly: Bool = false, click: Bool = false
    ) -> [HitTestRegion] {
        // A geometry marker has no area, so `contains` already refuses it; the
        // explicit test says so, and keeps a marker inert if one ever grows a
        // size (`HitTestRegion.geometryMarker(_:)`). A text's frame has one,
        // and is no target either: it is read by the screen selection alone
        // (`HitTestRegion.HandlerID.textFrame`); nor are a click shield and a
        // click passage, which name no handler.
        var shielded: Set<HitTestRegion.HandlerID>?
        if click, carriesClickShields {
            for region in regions where region.isClickShield && region.contains(x: x, y: y) {
                if shielded == nil { shielded = [] }
                shielded?.insert(region.handlerID.shieldedHandler)
            }
        }
        let hasPointerStyles = !pointerStyleRegions.isEmpty
        let skipWheelOnly = !includingWheelOnly && !wheelHandlerIDs.isEmpty
        var matching: [HitTestRegion] = []
        for region in regions.reversed() {
            guard !region.namesNoHandler, region.contains(x: x, y: y) else { continue }
            let id = region.handlerID
            if let shielded, shielded.contains(id) { continue }
            if hasPointerStyles, pointerStyleRegions[id] != nil { continue }
            if skipWheelOnly, wheelHandlerIDs.contains(id) { continue }
            matching.append(region)
        }
        return matching
    }

    /// The handler ids of every region containing the given (absolute)
    /// point, innermost-first. Drop targeting matches these against the
    /// frame's registered drop targets.
    package func handlerIDs(at x: Int, y: Int) -> [HitTestRegion.HandlerID] {
        matchingRegions(at: x, y: y).map(\.handlerID)
    }

    /// Delivers a click — a synthetic press, then its release — to the
    /// front-most region **behind** `handlerID`, and reports whether anything
    /// took it. `event` is in `handlerID`'s own local space, as the handler
    /// received it.
    ///
    /// For a handler that claimed the press *speculatively*. `.draggable` has
    /// to take the press to find out whether it becomes a drag; when it does
    /// not, the click was never its to keep and belongs to whatever it is
    /// sitting on. A `List` whose rows are draggable could otherwise not be
    /// selected with the mouse at all — every click on a row was swallowed by
    /// that row's own drag handle, which had no use for it.
    ///
    /// Both halves go to the same handler, and only if it takes the press: a
    /// region that declines is skipped and the search continues behind it, so
    /// an inert backdrop between the handle and the real target — a drop
    /// zone's fronted region, a container's fallback — cannot strand the click.
    @discardableResult
    func passClickThrough(from handlerID: HitTestRegion.HandlerID, event: MouseEvent) -> Bool {
        guard let origin = regionOffset(for: handlerID) else { return false }
        let (x, y) = (event.x + origin.x, event.y + origin.y)
        var reachedSelf = false
        for region in matchingRegions(at: x, y: y, click: true) {
            guard reachedSelf else {
                reachedSelf = region.handlerID == handlerID
                continue
            }
            guard let handler = handlers[region.handlerID] else { continue }
            func synthesised(_ phase: MousePhase) -> MouseEvent {
                MouseEvent(
                    button: event.button, phase: phase,
                    x: x - region.localOriginX, y: y - region.localOriginY,
                    shift: event.shift, ctrl: event.ctrl, meta: event.meta,
                    clickCount: event.clickCount, subcellX: event.subcellX, subcellY: event.subcellY)
            }
            guard StateRegistration.dispatching(from: owner(of: region.handlerID), { handler(synthesised(.pressed)) })
            else { continue }
            _ = StateRegistration.dispatching(from: owner(of: region.handlerID)) { handler(synthesised(.released)) }
            return true
        }
        return false
    }

    /// The absolute top-left offset of the region registered with `id`, or
    /// `nil` when no current region carries it. Lets a drop destination
    /// translate an absolute drop point into its local space.
    func regionOffset(for id: HitTestRegion.HandlerID) -> (x: Int, y: Int)? {
        guard let region = regions.first(where: { $0.handlerID == id }) else { return nil }
        return (region.localOriginX, region.localOriginY)
    }

    /// The full absolute rectangle of the region registered with `id`, or `nil`
    /// when no current region carries it. Unlike ``regionOffset(for:)`` this
    /// carries the size too — the drag auto-scroll driver compares the cursor
    /// against a scrollable's *edges*, which needs its width/height, not just
    /// its top-left.
    ///
    /// The **largest** region wins, because one handler may own several. A
    /// `List` stamps an extra one-row region over its cursor row with the
    /// container's own handler id (so an enclosing `ScrollView` can find the
    /// row to reveal), and it sits ahead of the container in the array — so
    /// taking the *first* match measured the list's edges as that single row.
    /// Everything below the cursor row then read as "dragged past the bottom",
    /// which armed auto-scroll from the middle of a list whose cursor was still
    /// at its top.
    package func regionRect(for id: HitTestRegion.HandlerID) -> HitTestRegion? {
        if id.isHoveredCutText { return region(ofHoveredCutText: id) }
        return regions.filter { $0.handlerID == id }.max { $0.width * $0.height < $1.width * $1.height }
    }

    /// Ends the multi-click sequence in flight, so the next press starts
    /// counting from one again.
    ///
    /// For a handler that has just ACTED on a multi-click — a `List` or `Table`
    /// row opening on its double-click. The count is otherwise cumulative for
    /// as long as the clicks keep coming, because every press extends the
    /// window from itself: a fifth click 100 ms after the fourth is still one
    /// sequence. Since "was this a double-click?" is asked as *two or more*,
    /// drumming a second double-click onto a row inside that window opened it
    /// again on every click, and a file browser dug two or three levels from
    /// what the user made as one gesture.
    ///
    /// Not done for the handler, on the release of any consumed double-click,
    /// because only the handler knows whether the gesture was spent — and an
    /// automatic reset would put ``View/onTapGesture(count:perform:)``
    /// with a count of three out of reach, its third click always arriving as
    /// the first of a new sequence.
    package func endMultiClickSequence() {
        lastClick = nil
    }

    /// Translates the event's coordinates from absolute screen-space
    /// into the local coordinate space of a hit region.
    func localize(_ event: MouseEvent, byOffsetX dx: Int, offsetY dy: Int) -> MouseEvent {
        MouseEvent(
            button: event.button,
            phase: event.phase,
            x: event.x - dx,
            y: event.y - dy,
            shift: event.shift,
            ctrl: event.ctrl,
            meta: event.meta,
            clickCount: event.clickCount,
            subcellX: event.subcellX,
            subcellY: event.subcellY
        )
    }

    // Measured: `Documentation/Terminals/Terminal compatibility survey.md`.
    /// Stamps a button press/release with the synthesised ``MouseEvent/clickCount``
    /// and carries the press's modifier state onto its matching release.
    ///
    /// A `.pressed` within the multi-click window of the previous press, on the
    /// same button and within one cell of it, advances the count; anything else
    /// resets it to 1. The matching `.released` carries the same count so a
    /// handler acting on release (the tap convention) sees the double-click.
    /// Motion / drag / wheel events are left at count 1.
    ///
    /// The release also inherits the modifier bits the press was reported with
    /// (unioned with its own). A click gesture's modifiers are fixed at press
    /// time, but a terminal could report the SGR modifier bits only on the
    /// press (`M`) and drop them on the release (`m`) — a handler that acts on
    /// release (List/Table selection, tap gestures) would then see a bare
    /// click and, for example, replace a multi-selection instead of toggling
    /// one row into it. Both macOS terminals byte-captured so far report
    /// symmetrically, making this a no-op there; the union stays as free defence-in-depth for
    /// unmeasured terminals.
    private func stampClickCount(_ event: MouseEvent) -> MouseEvent {
        switch event.phase {
        case .pressed:
            let now = nowNanos()
            let count: Int
            if let last = lastClick,
                last.button == event.button,
                abs(last.x - event.x) <= 1,
                abs(last.y - event.y) <= 1,
                now &- last.timeNanos <= multiClickWindow.clampedNanoseconds
            {
                count = last.count + 1
            } else {
                count = 1
            }
            lastClick = LastClick(
                button: event.button, x: event.x, y: event.y, timeNanos: now,
                count: count, shift: event.shift, ctrl: event.ctrl, meta: event.meta)
            return event.withClickCount(count)
        case .released:
            // Carry the in-flight press's count AND modifiers (if this release
            // matches it), so a terminal that drops modifier bits on the
            // release report doesn't strip the gesture's Shift/Ctrl/Option.
            // Only ONE release inherits per press: after it, the press is no
            // longer in flight, so a stray duplicate release can't pick up
            // stale modifiers from a long-finished click.
            if let last = lastClick, last.button == event.button, last.inFlight {
                lastClick?.inFlight = false
                return event.withClick(
                    count: last.count,
                    shift: event.shift || last.shift,
                    ctrl: event.ctrl || last.ctrl,
                    meta: event.meta || last.meta)
            }
            return event
        default:
            return event
        }
    }
}
