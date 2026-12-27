//  🖥️ TUI — A Terminal UI framework for Swift
//  _UserResizableCore.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIStyling

// MARK: - Core

/// Named indices, so no bare integer decides which slot holds what. Outside the
/// generic type because a generic may not carry static stored properties.
private enum StateIndex {
    // Negative: infrastructure slots share the wrapped content's identity,
    // and 0... belongs to a composite content view's own @State. See
    // `StateStorage.StateKey`'s reserved-range table.
    static let focusID = -40
    static let handler = -41
}

/// The rendering half of ``View/userResizable(_:)``.
nonisolated struct _UserResizableCore<Content: View>: View, Renderable, Layoutable {
    let content: Content
    let axes: ResizableAxes
    let widthBounds: ResizeBounds
    let heightBounds: ResizeBounds
    var initialWidth: Int?
    var initialHeight: Int?
    /// Where the app keeps the size, if it does.
    var size: Binding<ProposedViewSize>?
    var onEditingChanged: ((Bool) -> Void)?

    @MainActor var body: Never { fatalError("_UserResizableCore renders via Renderable") }

    // Without this it was measured by being drawn, which ran every body in it:
    // the whole of a game's board was painted at each tick of the game's clock,
    // though nothing on the board had changed
    // (`UserResizableKeptContentTests`).
    /// What the content takes of the size this view may occupy, which its
    /// drawing is offered too. Not flexible: a container gives it what it
    /// measures, as what it is dragged to is its own.
    @MainActor func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        var context = context
        if let width = proposal.width { context.availableWidth = width }
        if let height = proposal.height { context.availableHeight = height }
        let handler = existingHandler(in: context)
        handler?.noteMeasured(width: context.availableWidth, height: context.availableHeight)
        let offered = offering(context, handler: handler)
        let size = measureChild(
            content, proposal: .fixed(offered.availableWidth, offered.availableHeight), context: offered)
        // A flexible content fills what it is offered: its measure says the
        // least it needs.
        return .fixed(
            size.isWidthFlexible ? max(size.width, offered.availableWidth) : size.width,
            size.isHeightFlexible ? max(size.height, offered.availableHeight) : size.height)
    }

    @MainActor func renderToBuffer(context: RenderContext) -> FrameBuffer {
        // Measuring must not register focus or mutate the stored size — the
        // measure pass runs speculatively and more than once per frame. See
        // `Documentation/Historical/State and dynamic properties/Discarded render passes and redundant frames.md`.
        //
        // But it MUST make the same size offer, and for a long time it did not:
        // it returned here, handing the content the whole space. A flexible
        // child takes all of it, so `ScrollView { … }.userResizable(height: 6...24)`
        // measured as tall as the canvas it was measured against and drew 24 —
        // 4,096 against 24 inside a page's ScrollView. Everything the enclosing
        // stack placed AFTER it was therefore placed off the end of the canvas
        // and never drawn: the Example's Scroll View page lost every control
        // below its resizable demo, and its scrollbar went on advertising
        // content that could not be reached.
        guard !context.isMeasuring, let stateStorage = context.stateStorage else {
            // The stored size still counts, so a dragged box measures at what
            // it was dragged to — read without creating, which is what makes
            // this safe on a measure pass.
            let handler = existingHandler(in: context)
            handler?.noteMeasured(width: context.availableWidth, height: context.availableHeight)
            return TUIView.renderToBuffer(content, context: offering(context, handler: handler))
        }

        let focusID = FocusRegistration.persistFocusID(
            context: context,
            explicitFocusID: nil,
            defaultPrefix: "resizable",
            propertyIndex: StateIndex.focusID)

        let handler = stateStorage.storage(
            for: StateStorage.StateKey(
                identity: context.identity, propertyIndex: StateIndex.handler),
            default: _UserResizeHandler(focusID: focusID)
        ).value
        // The axes the user can actually MOVE. Naming an axis is what makes it
        // resizable, and bounds that pin it to one size take that back: there is
        // nothing to drag, so it gets no target, no mark and no keys. The bounds
        // still bound — `width: 30...30` remains a way to say "this wide", and
        // the offer below honours it — they just leave nothing to grab, and
        // marking an edge that cannot move is a promise the drag cannot keep.
        var liveAxes = axes
        if widthBounds.isFixed { liveAxes.remove(.horizontal) }
        if heightBounds.isFixed { liveAxes.remove(.vertical) }

        handler.axes = liveAxes
        handler.widthBounds = widthBounds
        handler.heightBounds = heightBounds
        handler.size = size
        handler.onEditingChanged = onEditingChanged
        handler.settleRoom(
            width: context.availableWidth, height: context.availableHeight,
            windowWidth: context.environment.terminalWidth, windowHeight: context.environment.overlayContentHeight)
        handler.takeSize()
        handler.canBeFocused = context.environment.isEnabled && !liveAxes.isEmpty

        let childContext = offering(context, handler: handler)

        // The content FIRST, and the registration after it. The Tab ring is
        // registration order — `FocusSection.register` appends, and nothing sorts by
        // position — while a resize handle sits on the bottom and trailing edges of
        // what it resizes, visually after everything the content draws. Registered
        // before the content rendered, the handle led the ring: on the Example's Scroll
        // View page Tab reached the grip before the buttons inside the box and before
        // the ScrollView's own stop. It is the same single render as before, moved;
        // nothing draws twice. `persistFocusID` and the handler fetch stay above, so a
        // `.focused(_:equals:)` claim is still this view's to take.
        //
        // Arrow keys follow the same order, because they fall back to the ring: Up from
        // the control below the box now stops on the grip first, and Down from above
        // enters the content first.
        var buffer = TUIView.renderToBuffer(content, context: childContext)

        // Registered whether or not it can be focused, with `canBeFocused`
        // carrying the answer — the convention every other interactive view
        // follows, and the one `FocusManager.hasFocusableElement` is written
        // against: the ring filters a disabled control at move time, and
        // `FocusManager.register` gates auto-focus on the same flag.
        //
        // Unconditional for a second reason as well. `register` is also what
        // marks this identity active for state GC, and nothing else in this view
        // does: `persistFocusID` and `storage(for:)` do not, and `content`
        // renders at this SAME identity, so content that is itself `Renderable`
        // (a `Text` or a `Divider` behind nothing but modifiers) hydrates no
        // body here to mark it either. Skipped on the path below,
        // `StateStorage.endRenderPass` collected the handler at the end of the
        // very first disabled or fully-pinned frame, and the frame after built a
        // fresh one that asked for nothing: a view dragged to 20 of
        // `width: 20...80` went back to the ceiling, 80. Permanently —
        // re-enabling finds nothing left to restore.
        FocusRegistration.register(context: context, handler: handler, focusID: focusID)

        // A disabled view is not resizable, and neither is one whose every axis
        // is pinned: no target, no mark, no keys, and no place in the Tab order,
        // which is what the `canBeFocused` the registration above carried says.
        // Both still get the offer above: the bounds are the caller's, not the
        // user's, and a `.disabled` box that forgot its ceiling would jump the
        // moment it was disabled.
        guard handler.canBeFocused else { return buffer }
        let isFocused = FocusRegistration.isFocused(context: context, focusID: focusID)

        handler.currentWidth = buffer.width
        handler.currentHeight = buffer.height
        guard buffer.width > 0, buffer.height > 0 else { return buffer }

        registerDragTarget(
            handler: handler, axes: liveAxes, buffer: &buffer, focusID: focusID,
            context: context)
        BorderGrip.drawResizeGrips(
            into: &buffer, axes: liveAxes, isFocused: isFocused,
            isHovered: handler.isHovered, environment: context.environment)
        return buffer
    }

    /// The context the content is laid out in: the size this view may occupy —
    /// what the user asked for, else the ceiling the caller allowed, else
    /// whatever the layout was offering.
    ///
    /// Clamped by the bounds (what the CALLER allows) and by the space on offer
    /// (what the terminal allows), and neither clamp is stored back — so a
    /// narrow terminal never destroys a size a wide one can honour.
    ///
    /// Offered as available SPACE rather than imposed as a frame. A frame does
    /// not stretch a child that is not flexible; it pads around it, so imposing
    /// one on a `Text` in a border grew the wrapper and left the border where it
    /// was, with the grip stranded in the gap. Offering space is what a flexible
    /// child follows, and leaving a fixed child alone is right: a fixed size is
    /// the author saying "this size", and this modifier has no business
    /// overruling them.
    ///
    /// Note that a ceiling applies even before anything is dragged, which is
    /// what makes `width: 12...40` read as "at most 40 wide" rather than
    /// "unbounded until someone touches it".
    ///
    /// One function for both passes on purpose: this is the arithmetic that
    /// decides the view's size, and a measure that skipped it answered a
    /// different question from the one the render asked.
    @MainActor private func offering(
        _ context: RenderContext, handler: _UserResizeHandler?
    ) -> RenderContext {
        var childContext = context
        // The app's own where it keeps the size: a measure may come before the
        // handler has taken it, or before there is one.
        let requested = size?.wrappedValue ?? handler?.request ?? .unspecified
        if axes.contains(.horizontal) {
            let target =
                (requested.width ?? initialWidth).map { widthBounds.clamping($0) }
                ?? widthBounds.maximum ?? context.availableWidth
            childContext.availableWidth = min(context.availableWidth, target)
        }
        if axes.contains(.vertical) {
            let chosen = (requested.height ?? initialHeight).map { heightBounds.clamping($0) }
            let ceiling = chosen ?? heightBounds.maximum
            let target = ceiling ?? context.availableHeight
            childContext.availableHeight = min(context.availableHeight, target)
            // A bounded or user-chosen height gives an inner vertical ScrollView
            // a real viewport rather than letting an outer ScrollView flatten it.
            if ceiling != nil {
                childContext.hasExplicitHeight = true
            }
        }
        return childContext
    }

    /// The drag handler this view has already persisted, or `nil` if it has not
    /// been rendered yet. Never creates one — see
    /// ``StateStorage/existingStorage(for:)``.
    @MainActor private func existingHandler(in context: RenderContext) -> _UserResizeHandler? {
        let box: StateBox<_UserResizeHandler>? = context.stateStorage?.existingStorage(
            for: StateStorage.StateKey(
                identity: context.identity, propertyIndex: StateIndex.handler))
        return box?.value
    }

    // MARK: - The drag target

    /// The whole of the live edges is the target; the mark is one cell.
    ///
    /// A terminal cannot change the pointer's shape at an edge, so an
    /// affordance has to be DRAWN, and a drawn mark along two whole edges is
    /// either invisible (if it is subtle) or damage (if it is not). Marking the
    /// corner and accepting the edges resolves that: the mark says where, and
    /// the target is generous enough to hit.
    @MainActor
    private func registerDragTarget(
        handler: _UserResizeHandler, axes: ResizableAxes, buffer: inout FrameBuffer,
        focusID: String, context: RenderContext
    ) {
        guard let dispatcher = context.environment.mouseEventDispatcher else { return }
        // Motion reporting, so the dispatcher can synthesise the hover
        // enter/exit transitions that light the grip.
        dispatcher.requestFeature(.motion, in: context)

        // One handler per edge, each knowing which dimensions ITS edge changes:
        // the bottom edge is height, the right edge is width, and the corner —
        // registered last, so it wins the overlap — is both.
        //
        // The hover that lights the grip is the handler's, which is no `@State`
        // write, and an unfocused resizable view makes only replayable
        // registrations: the row around it is stored, and was served with the
        // grip at rest under the pointer. So a hover that moved is reported
        // (`HandlerDrawing`), as a scrollbar's lift is. A press focuses the
        // view, and a focus move clears, so a drag needs no report.
        //
        // Each with the resize arrow its edge moves along, where TUI's
        // controls set their own shapes: the corner's, both ways along the
        // diagonal it moves.
        func register(_ dragAxes: ResizableAxes) -> HitTestRegion.HandlerID {
            let id = dispatcher.register(
                in: context, reportingChangesTo: { handler.isHovered },
                { event in
                    self.handleResizeEvent(
                        event, axes: dragAxes, handler: handler, focusID: focusID, context: context)
                })
            let shape: PointerShape =
                dragAxes == .vertical
                ? .rowResize : dragAxes == .horizontal ? .columnResize : .resizeNorthWestSouthEast
            dispatcher.fileControlPointerShape(shape, for: id, in: context)
            return id
        }

        // Regions rather than one L-shape, because a hit region is a rectangle.
        if axes.contains(.vertical) {
            buffer.hitTestRegions.append(
                HitTestRegion(
                    offsetX: 0, offsetY: buffer.height - 1,
                    width: buffer.width, height: 1,
                    handlerID: register(.vertical), focusID: focusID))
        }
        if axes.contains(.horizontal) {
            buffer.hitTestRegions.append(
                HitTestRegion(
                    offsetX: buffer.width - 1, offsetY: 0,
                    width: 1, height: buffer.height,
                    handlerID: register(.horizontal), focusID: focusID))
        }
        if axes.contains(.vertical), axes.contains(.horizontal) {
            // The corner, last so the hit test (which searches the
            // registrations in reverse) reaches it before the two edges it sits
            // on. Dragging it moves both dimensions at once — which is what a
            // corner means, and what the marked cell has always promised.
            //
            // Two cells square rather than the one that is marked: a
            // single-cell target is a hard thing to hit with a pointer, and the
            // cells it takes from the two edges are the ones nearest the corner
            // anyway. The mark stays one cell, because two would read as a
            // broken border rather than as a handle.
            let size = min(2, min(buffer.width, buffer.height))
            buffer.hitTestRegions.append(
                HitTestRegion(
                    offsetX: buffer.width - size, offsetY: buffer.height - size,
                    width: size, height: size,
                    handlerID: register(axes), focusID: focusID))
        }
    }

    /// One edge's share of a resize gesture.
    ///
    /// The deltas are measured from where the PRESS landed, not read out of the
    /// event. A drag is localised to the region that captured it, so
    /// `event.x`/`event.y` are offsets from that region's top-left: for the
    /// bottom edge the y happens to be the delta (its origin is the pressed
    /// row) and the x is a column number, and for the right edge it is the other
    /// way about. Treating both as deltas made a corner drag apply a column
    /// number as a width — which, on a box already at its widest, simply looked
    /// like the axis not working at all.
    @MainActor private func handleResizeEvent(
        _ event: MouseEvent, axes dragAxes: ResizableAxes,
        handler: _UserResizeHandler, focusID: String, context: RenderContext
    ) -> Bool {
        switch event.phase {
        case .entered:
            handler.isHovered = true
            return true
        case .exited:
            handler.isHovered = false
            return true
        default:
            break
        }
        guard event.button == .left else { return false }
        switch event.phase {
        case .pressed:
            handler.takeSize()
            handler.dragStartWidth = handler.baseWidth
            handler.dragStartHeight = handler.baseHeight
            handler.dragOrigin = (x: event.x, y: event.y)
            context.environment.focusManager?.focus(id: focusID)
            handler.beginEditingIfNeeded()
            return true
        case .dragged, .released:
            guard let origin = handler.dragOrigin else { return true }
            let request = handler.request
            // The size on SCREEN, not the request: the first event of a
            // gesture turns "no request" into one, and a press and release that
            // moved nothing is a click, which should not move anybody's
            // viewport.
            let before = (
                handler.requestedWidth ?? handler.dragStartWidth,
                handler.requestedHeight ?? handler.dragStartHeight)
            if dragAxes.contains(.horizontal), let start = handler.dragStartWidth {
                handler.requestedWidth = handler.allowed(width: start + event.x - origin.x)
            }
            if dragAxes.contains(.vertical), let start = handler.dragStartHeight {
                handler.requestedHeight = handler.allowed(height: start + event.y - origin.y)
            }
            let after = (
                handler.requestedWidth ?? handler.dragStartWidth,
                handler.requestedHeight ?? handler.dragStartHeight)
            if before != after {
                // Tell any enclosing ScrollView to follow, exactly as a keyboard
                // resize does through `dispatchKeyEvent`: grown by its corner
                // near the bottom of a viewport, the view would otherwise take
                // the edge under the cursor off the screen with it.
                context.environment.focusManager?.noteFocusedInteraction()
                handler.beginEditingIfNeeded(from: request)
                handler.storeSize()
            }
            if event.phase == .released {
                handler.dragStartWidth = nil
                handler.dragStartHeight = nil
                handler.dragOrigin = nil
                handler.endEditingIfNeeded()
            }
            return true
        default:
            return false
        }
    }
}

// MARK: - Each Member of a Group

// Measured: Tools/SwiftUIProbes/Modified groups (GROUP-WRAPPERS)/.
/// SwiftUI puts a modifier written on a group round each of its members
/// (measured), so the
/// container round the group still lays out, lists or lays out as form rows
/// each member, this modifier on each.
@MainActor extension _UserResizableCore: ContentRewrapping {
    var wrappedContent: Content { content }

    /// A copy of it round `view`, a member of the group it is written on.
    func rewrapping<V: View>(_ view: V) -> any View {
        _UserResizableCore<V>(
            content: view, axes: axes, widthBounds: widthBounds, heightBounds: heightBounds,
            initialWidth: initialWidth, initialHeight: initialHeight, size: size, onEditingChanged: onEditingChanged)
    }
}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension _UserResizableCore: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension _UserResizableCore: GridRowProviding where Content: GridRowProviding {}
