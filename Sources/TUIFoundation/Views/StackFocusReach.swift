//  🖥️ TUI — A Terminal UI framework for Swift
//  StackFocusReach.swift
//
//  Ring continuation past non-focusable rows for the windowed stack paths.
//  The focus ring holds exactly what REGISTERED this pass, in render order,
//  and a windowed stack renders only the band plus the focused row's
//  immediate neighbours — so when a neighbour renders without registering
//  (a disabled control, a plain-text row), the ring simply ends at the
//  focused row and Tab wraps back into the band instead of advancing: every
//  row beyond the non-focusable run is unreachable by keyboard.
//
//  Whether a row registers is only observable by rendering it (disabled-ness
//  lives in the row's own content and environment), and the ring's order is
//  registration order — so the next focusable row must be found BEFORE the
//  main render sweep and injected into it at its ascending position. The
//  probe below renders candidate rows against a scratch FocusManager (real
//  state, no ring side effects) and throwaway key channels (no input side
//  effects either) until one registers.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

@MainActor extension _VStackCore {
    // Uncapped past the reach, synchronous rather than a slice a frame, and
    // walked again only on a frame a key may have changed the rows: LAZY-1206
    // D (2026-12-07 and 12-08), as the walk in from an edge was by LAZY-EDGE
    // (owner, 2026-11-17). A cost on the frame a key is pressed is fine; one
    // on every frame is not. Capped at 64, a run of 65 rows with nothing to
    // focus stopped Tab at the run and wrapped it. The probe within the reach
    // ran on every frame until LAZY-1206 D2 (2026-12-08): 0.16 ms a frame
    // nobody touched, +28% on lazy-tab-10k.
    /// How far past the focused row the continuation probe reaches, per
    /// direction, when the focus is IN the stack. The probe runs again only
    /// on a frame something changed (``nearFocusContinuation(focused:direction:count:state:rows:keys:changes:walk:)``).
    /// Past it, a run of rows with nothing to focus is walked to its end,
    /// however long, once, and the answer kept until the focus moves, the rows
    /// change or, where they carry no data signature, a key is pressed
    /// (``farFocusContinuation(from:focused:direction:count:state:rows:keys:walk:)``),
    /// so the frames the focus stays put walk no further than this. The walk
    /// in from an edge, when the focus stands just outside the stack, has no
    /// cap either (``edgeFocusStop(_:count:child:width:rowHeight:state:rows:context:)``).
    static var focusReachProbeCap: Int { 64 }

    /// The nearest row beyond `origin` in `direction` (+1 down, −1 up) that
    /// registers a focusable when rendered, within `cap` rows — the focus
    /// ring's required next stop. Probing renders rows against a scratch
    /// `FocusManager` over `isolated` (``probeContext(_:)``), whose key
    /// channels and lifecycle are already throwaways and whose mouse
    /// dispatcher is gone — built once per walk by its callers (the
    /// continuations here, the edge walk in `StackEdgeFocusStop.swift` and a
    /// pulled column's entry walk in `StackPulledFocusEntry.swift`), not once
    /// per row. A row the walk passes keeps none of the state its drawing
    /// made (``StateStorage/beginThrowawayDraw()``), and the row it stops at
    /// keeps its state as a drawn row does; neither the real ring nor any live
    /// input service is touched, and no `onAppear` runs.
    ///
    /// Each row is drawn at `rowHeight`, the height the frame draws it at:
    /// a row the band or a graft draws too, the focused row's neighbour
    /// above all, which is asked again on every frame, is then served from
    /// the entry that drawing stored, rather than built again at another
    /// size.
    /// Returns `nil` when nothing within `cap` rows registers; with no cap,
    /// the walk goes on to the end of `rows`.
    func nearestFocusableRow(
        from origin: Int, direction: Int, within rows: Range<Int>, cap: Int?,
        child: (Int) -> ChildView, width: Int, rowHeight: (Int) -> Int,
        isolated: RenderContext
    ) -> Int? {
        var probe = origin + direction
        guard rows.contains(probe) else { return nil }
        // One scratch manager for the walk, not one per row. The scratch
        // manager must not FOCUS anything. It is throwaway, but the rows it
        // registers are not: the probe shares the live `StateStorage`, so each
        // one resolves the app's real persisted `Focusable` — and `register`
        // auto-focuses the first focusable element on an empty manager, which
        // called `onFocusReceived()` on a row nobody had focused, every frame,
        // for as many rows as the probe walked. A `TextField` reached that way
        // began editing.
        //
        // Shared, because a manager per row was an environment per row: each
        // row's memo stamps the environment it renders in
        // (`EnvironmentStamps.stamp(of:)`), and a new environment storage is a
        // walk of all its keys against the pass's anchor, where one storage
        // for the whole walk is answered by the last one asked. That was half
        // of a walk over 1,000 rows of text (TitledLoopTopRowHoldTests). It
        // answers as one per row did: the walk stops at the first row that
        // registers something focusable, so every row before it registered
        // none, and "anything focusable registered yet" is "did this row".
        let scratch = FocusManager()
        scratch.suppressesAutoFocus = true
        var probeContext = isolated
        probeContext.environment.focusManager = scratch
        var steps = 0
        return probeContext.withVolatileReadTracker(VolatileReadTracker()) { probeContext in
            // The first 16 steps keep normal memo storage so immediate focusable
            // neighbours and short leaf runs (e.g. an open outline branch) are
            // served from RenderCache when the band/graft draws them moments later.
            var rowContext = probeContext
            while rows.contains(probe), steps < cap ?? Int.max {
                if steps == 16 { rowContext.isFocusWalkProbe = true }
                let registered = scratch.registrationCount
                // A row looked at only to see whether Tab can stop at it keeps
                // none of the state its drawing made, unless it is the stop: a walk
                // over a long run of a lazy stack's rows left the state of every
                // row it passed, which nothing prunes from a lazy stack.
                isolated.stateStorage?.beginThrowawayDraw(cache: isolated.renderCache)
                isolated.environment.focusManager?.noteFocusWalkRow()
                _ = child(probe).render(
                    width: width, height: rowHeight(probe), context: rowContext)
                // Asked directly now, rather than inferred from the side effect of
                // an auto-focus. A disabled control still REGISTERS (with
                // `canBeFocused` false — the ring filters it at move time), so
                // "registered anything" would be the wrong question; a row that
                // registered nothing needs no asking.
                let stops = scratch.registrationCount != registered && scratch.hasFocusableElement
                isolated.stateStorage?.endThrowawayDraw(keeping: stops, cache: isolated.renderCache)
                if stops { return probe }
                probe += direction
                steps += 1
            }
            return nil
        }
    }

    /// The focused row's continuation stops in both directions — the rows
    /// the render sweep must include (at their ascending positions) so the
    /// ring continues past any non-focusable run adjacent to focus.
    func focusRingContinuations(
        focusedOrdinal: Int?, count: Int,
        child: (Int) -> ChildView, width: Int, rowHeight: (Int) -> Int,
        state: StackWindowState, rows: AnyEquatableBox?, context: RenderContext
    ) -> [Int] {
        guard let focused = focusedOrdinal else { return [] }
        let isolated = probeContext(context)
        /// The walk from `origin` in `direction` within `rows`, as far as
        /// `cap` rows.
        func walk(_ origin: Int, _ direction: Int, _ rows: Range<Int>, _ cap: Int?) -> Int? {
            nearestFocusableRow(
                from: origin, direction: direction, within: rows, cap: cap,
                child: child, width: width, rowHeight: rowHeight, isolated: isolated)
        }
        // Read only where the rows carry no signature: a key that changes
        // rows that carry one changes their version.
        let keys = rows == nil ? context.environment.focusManager?.keyGeneration ?? 0 : 0
        let changes = context.renderCache?.invalidationGeneration
        var stops: [Int] = []
        for direction in [-1, 1] {
            // The rows within reach are asked again on any frame that changed
            // something, as one there that comes to hold a control (a toggle
            // beside it enables it) must be the next stop at once; past them,
            // the walk is kept until the rows change.
            let near = nearFocusContinuation(
                focused: focused, direction: direction, count: count, state: state, rows: rows, keys: keys,
                changes: changes, walk: walk)
            // A stop within reach is on screen or nearly: the long walk's
            // window, if one was kept, is of a walk Tab no longer makes.
            if near != nil { state.walkWindows[WalkWindow.Key(source: .far(direction), origin: focused)] = nil }
            if let stop = near
                ?? farFocusContinuation(
                    from: focused + direction * Self.focusReachProbeCap, focused: focused, direction: direction,
                    count: count, state: state, rows: rows, keys: keys, walk: walk)
            {
                stops.append(stop)
            }
        }
        return stops
    }

    /// The focusable row nearest the focused row at `focused` in `direction`
    /// within the probe's reach (``focusReachProbeCap``), or `nil` when there
    /// is none there. Probed once and kept
    /// (``StackWindowState/nearContinuations``) until the focus moves, the
    /// rows' count or version changes, a key arrives where the rows carry no
    /// data signature, or the render cache drops anything (`changes`,
    /// ``RenderCache/invalidationGeneration``: any `@State` or `@Observable`
    /// write, a focus move, an environment change). So a row within reach that
    /// comes to hold a control, whatever gave it one, is the next stop from
    /// the frame it is drawn with it, and a frame that changed nothing asks
    /// only the row found, to see it still has something to focus. With no
    /// render cache to ask (`changes` `nil`), it is probed on every frame.
    /// `keys` is as for ``farFocusContinuation(from:focused:direction:count:state:rows:keys:walk:)``.
    func nearFocusContinuation(
        focused: Int, direction: Int, count: Int, state: StackWindowState, rows: AnyEquatableBox?,
        keys: UInt64, changes: Int?, walk: (Int, Int, Range<Int>, Int?) -> Int?
    ) -> Int? {
        guard (0..<count).contains(focused + direction) else { return nil }
        guard let changes else { return walk(focused, direction, 0..<count, Self.focusReachProbeCap) }
        let key = StackWindowState.ReachKey(
            version: rows.map { state.rowsVersion.token(for: $0) }, keys: keys, changes: changes, count: count,
            focused: focused)
        if let kept = state.nearContinuations[direction], kept.key == key {
            guard let stop = kept.stop else { return nil }
            if let again = walk(stop - direction, direction, stop..<(stop + 1), 1) { return again }
        }
        let stop = walk(focused, direction, 0..<count, Self.focusReachProbeCap)
        state.nearContinuations[direction] = (key, stop)
        return stop
    }

    /// The focusable row nearest the focused row at `focused` in `direction`,
    /// past `start`, the last row the probe reached, however far; or
    /// `nil` when there is none. Walked once for the focused row and the rows'
    /// version and kept (``StackWindowState/farContinuations``): on the frames
    /// after, only the row found is asked again, to see it still has
    /// something to focus, and a run to the stack's end is not walked again.
    /// A row past the reach that comes to hold a control with the rows
    /// unchanged is not seen until the focus moves or the rows change, as for
    /// the walk in from an edge. Rows with no data signature (`rows`), whose
    /// change nothing would tell, are walked again on the frame after each
    /// key, which may have changed them, and on no frame nobody pressed one.
    /// `keys` is how many keys have arrived (``FocusManager/keyGeneration``)
    /// for rows with no signature, and `walk` the probe's walk
    /// (``nearestFocusableRow(from:direction:within:cap:child:width:rowHeight:isolated:)``).
    func farFocusContinuation(
        from start: Int, focused: Int, direction: Int, count: Int, state: StackWindowState, rows: AnyEquatableBox?,
        keys: UInt64, walk: (Int, Int, Range<Int>, Int?) -> Int?
    ) -> Int? {
        guard (0..<count).contains(start + direction) else { return nil }
        let version = rows.map { state.rowsVersion.token(for: $0) }
        if let kept = state.farContinuations[direction], kept.version == version, kept.keys == keys,
            kept.count == count, kept.focused == focused
        {
            guard let stop = kept.stop else { return nil }
            if let again = walk(stop - direction, direction, stop..<(stop + 1), 1) { return again }
        }
        let stop = walk(start, direction, 0..<count, nil)
        state.farContinuations[direction] = (version, keys, count, focused, stop)
        noteWalkWindow(.far(direction), origin: focused, from: focused, direction: direction, stop: stop, state: state)
        return stop
    }

    // Owner's ruling LAZY-EDGE (2026-11-17).
    /// The context a probe renders rows in: every channel a key can arrive on
    /// goes to a throwaway, not just the focus ring. A probe is a RENDER —
    /// `isMeasuring` is false — so each row it asks performs every
    /// render-pass registration it has, and the live dispatcher keeps every
    /// handler it is handed until the next frame. With only the focus manager
    /// swapped, a row the walk merely counted (never drawn, never in the
    /// sweep) held a live `onKeyEvent`, a `.hidden()` button's
    /// `.keyboardShortcut` — hidden registers no focusable, so the walk goes
    /// straight past it — and `.statusBarItems` that stood on the bar whenever
    /// no drawn row declared its own, all for the whole frame. And the focused
    /// row's neighbours, which the probe always asks first and the sweep draws
    /// anyway, registered twice: a declining handler beside the focus ran
    /// twice per keypress. Built once per walk, not per probed row: what these
    /// collect is never read.
    ///
    /// The rows' lifecycle too (``RenderContext/withThrowawayLifecycle(answersPresence:)``):
    /// a row the walk looked at is not on screen, and its `onAppear` — a "load
    /// more" on a stack's last row — must not run because Tab looked for a
    /// row to land on. It answers whether a row is still on screen from the
    /// live lifecycle, though: the probe throws its drawings away, and keeps
    /// only what registered, so a row the screen drew, with an `onAppear` in
    /// it, is served from the entry the screen's drawing stored, as one
    /// without is. Asked of the throwaway alone, every such row was drawn
    /// again at every frame, its cells only to be thrown away.
    func probeContext(_ context: RenderContext) -> RenderContext {
        var isolated = context.withThrowawayKeyChannels().withThrowawayLifecycle(answersPresence: true)
        // No click region or hover for a row nobody sees, and none of what a
        // dispatcher brings with it (a drop target filed in the live drag
        // session). What registers a focus stop needs none: a text's links
        // are stops here as on the page (`TextLinkStops.render`).
        isolated.environment.mouseEventDispatcher = nil
        // A row's `.toolbar` too: its items are drawn by the window's bars,
        // which would draw them live for a row the frame never shows. A chrome
        // of its own where the page has one, not none: a row drawn with none
        // is another row, which the screen's own could not be served for.
        if context.environment.windowChrome != nil { isolated.environment.windowChrome = WindowChromeState() }
        isolated.environment.animationScheduler = AnimationScheduler()
        return isolated
    }

    /// The rows the render sweep draws off the band for the focus ring, in
    /// order: the focused row's continuations
    /// (``focusRingContinuations(focusedOrdinal:count:child:width:rowHeight:state:rows:context:)``),
    /// and the rows the focus comes into this stack at from just past its
    /// edges (``RingEdges``) — its last focusable row past its end, its first
    /// before its top, however far, from a pulled column's neighbour
    /// (``ScrollContentWindow/focusBeyond``) or from outside the scroll view
    /// (``ScrollContentWindow/focusEntry``) alike, by the one walk
    /// (``edgeFocusStop(_:count:child:width:rowHeight:state:rows:context:)``).
    ///
    /// `lazy` is what an app's lazy stack looks for a waiting value's row
    /// with (``boundFocusRows(count:child:lazy:width:rowHeight:context:)``).
    func focusRingStops(
        focusedOrdinal: Int?, edges: RingEdges,
        count: Int, child: (Int) -> ChildView, lazy: LazyFocusSeek?, width: Int, rowHeight: (Int) -> Int,
        context: RenderContext
    ) -> [Int] {
        var stops = focusRingContinuations(
            focusedOrdinal: focusedOrdinal, count: count, child: child, width: width,
            rowHeight: rowHeight, state: edges.state, rows: edges.rows, context: context)
        // A neighbour's edge walks in as far as the way in from outside the
        // scroll view does (LAZY-EDGE, owner 2026-11-17: no cap) — Tab from a
        // header's button went no further than 64 rows into the stack under
        // it — and, like it, before the key only where last frame's Tab order
        // says the key comes in. Where the rows on screen have nothing to
        // focus, the column hands the stack the edge as an entry instead,
        // where Tab from the focused control would pass over it
        // (`entryChildren`; owner, 2026-11-18: "(b)").
        var walked = edges.entry
        let beyond = edges.beyond.subtracting(edges.entry)
        if !beyond.isEmpty, let focusManager = context.environment.focusManager {
            walked.formUnion(beyond.intersection(focusManager.lastFrameTabEdges(intoSubtreeAt: context.identity.path)))
        }
        for edge in VerticalEdge.allCases where walked.contains(VerticalEdge.Set(edge)) {
            guard let stop = edgeFocusStop(
                edge, count: count, child: child, width: width, rowHeight: rowHeight,
                state: edges.state, rows: edges.rows, context: context)
            else { continue }
            stops.append(stop)
            if edges.entry.contains(VerticalEdge.Set(edge)) {
                // Where a Tab that came into the content by this edge goes on to.
                context.environment.focusManager?.noteEdgeStop(
                    edge, row: child(stop).identity(under: context).path, stackPath: context.identity.path)
            }
        }
        // And the rows a `@FocusState` value set to a row not drawn, or a
        // `.defaultFocus` not yet applied, binds (`StackBoundFocusSeek.swift`),
        // so its control registers and the value focuses it.
        stops += boundFocusRows(
            count: count, child: child, lazy: lazy, width: width, rowHeight: rowHeight,
            context: context)
        return Set(stops).sorted()
    }
}

// MARK: - The edges a stack is come into by

/// The edges of a windowed stack the focus is coming into it by, from its
/// window (``ScrollContentWindow/focusBeyond``, ``ScrollContentWindow/focusEntry``),
/// with the stack's window state and its rows' data signature, which keep a
/// stack with nothing to focus from being walked again.
struct RingEdges {
    let beyond: VerticalEdge.Set
    let entry: VerticalEdge.Set
    let state: StackWindowState
    let rows: AnyEquatableBox?

    init(_ window: ScrollContentWindow, state: StackWindowState, rows: AnyEquatableBox?) {
        beyond = window.focusBeyond
        entry = window.focusEntry
        self.state = state
        self.rows = rows
    }

    /// Whether the focus comes in by any edge.
    var isEmpty: Bool { beyond.isEmpty && entry.isEmpty }
}

// MARK: - The exact walk's ring stops

@MainActor extension _VStackCore {
    /// The exact walk's rows drawn off its window for the focus ring, marked
    /// in `rendersRow`: the focused row's continuations — a disabled
    /// neighbour registers nothing, so the nearest focusable row past it must
    /// render too or Tab dead-ends at the run — and the row the focus comes
    /// into the stack at from just past an edge of it
    /// (``ScrollContentWindow/focusBeyond``), as on the other two paths.
    /// These rows carry no data signature to keep a stack with nothing to
    /// focus by, so such a stack is walked each time.
    ///
    /// - Returns: The rows marked here and by nothing before, which are drawn
    ///   only for the ring and which nobody sees
    ///   (``RenderContext/withThrowawayLifecycle(answersPresence:)``).
    func markRingStops(
        _ rendersRow: inout [Bool], slots: [RowSlot], focusedID: String?, window: ScrollContentWindow, width: Int,
        context: RenderContext, childContext: RenderContext
    ) -> Set<Int> {
        var unseen: Set<Int> = []
        for stop in focusRingStops(
            focusedOrdinal: rowIndex(addressedBy: focusedID, slots: slots, context: childContext),
            edges: RingEdges(window, state: uniformWindowState(context: context), rows: nil),
            count: slots.count, child: { slots[$0].child }, lazy: nil, width: width,
            rowHeight: { slots[$0].height }, context: childContext)
        where !rendersRow[stop] {
            rendersRow[stop] = true
            unseen.insert(stop)
        }
        return unseen
    }
}
