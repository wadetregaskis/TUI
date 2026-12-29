//  🖥️ TUI — A Terminal UI framework for Swift
//  MouseEventDispatcher+Hover.swift
//
//  The mouse dispatcher's hover state machine: the lanes the pointer is
//  resolved on, the transitions a move delivers, and the reconciliation of a
//  reshape under a resting pointer. Moved out of `MouseEventDispatcher.swift`,
//  which had reached its length limit; the state stays on the class, which an
//  extension cannot hold.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

extension MouseEventDispatcher {
    /// What a reshape did under the pointer that the next frame has to draw
    /// (``setRegions(_:)``).
    package struct ReshapeOutcome: OptionSet, Sendable {
        package let rawValue: UInt8
        package init(rawValue: UInt8) { self.rawValue = rawValue }

        /// A hover transition a handler said meant something
        /// (``reconcileHoverAfterReshape()``).
        package static let movedHover = Self(rawValue: 1 << 0)
        /// A held drag delivered again to the region now under the pointer
        /// (`redeliverHeldDrag()`).
        package static let redeliveredHeldDrag = Self(rawValue: 1 << 1)
        /// A drag in flight moved to the drop destination the reshape put
        /// under the pointer (`DragAndDropSession.retargetAfterReshape()`).
        package static let retargetedDrag = Self(rawValue: 1 << 2)
        /// A drop held for the frame that gathers a list's selection was made
        /// (`DragAndDropSession.dropHeldRelease()`).
        package static let droppedHeldRelease = Self(rawValue: 1 << 3)
    }

    /// One lane of the hover state machine: the region the pointer was last
    /// resolved against, and the closure still owed its exit across a reshape.
    ///
    /// There is the control's lane, ``hover``, and one for each hover
    /// observer the pointer is over, ``observedHovers``; they run the same
    /// transitions independently — see ``registerHoverObserver(in:_:)``.
    struct HoverSlot {
        /// The handler ID of the region the cursor was sitting on
        /// when the previous `.moved` event was processed, or `nil`
        /// if the cursor wasn't over any region this lane resolves. Used to
        /// synthesise `.entered` / `.exited` transitions when the
        /// cursor crosses region boundaries. Preserved across render passes,
        /// and an id is the control's own, so it still names the control the
        /// cursor was on however the tree around it has changed.
        var handlerID: HitTestRegion.HandlerID?

        /// The hovered REGION itself, kept beside the id: what the cursor rests
        /// on is a rectangle, and a control that MOVED under a still cursor has
        /// left it even though its id is unchanged. So "the same control" is
        /// asked of the region — its focusID when it has one, its rectangle
        /// otherwise. See ``reconcileHoverAfterReshape()``.
        var region: HitTestRegion?

        /// The hovered region's closure, retained across the handler-table
        /// rebuild: if the reshape puts a different region under the resting
        /// cursor, `.exited` must still reach the one that was left — by then
        /// its numeric id belongs to someone else, or to no one.
        var pendingExit: PendingHoverExit?
    }

    // The crashing toolchain was the Swift 6.5-dev snapshot of 2026-08-30.
    // `Tools/CompilerBugs/LoadableByAddressAssertion` is the bug in twelve
    // lines, with the near-misses beside it — including this exact swap, which
    // is the last row of its matrix.
    /// A control that was hovered and whose `.exited` still has to reach it.
    ///
    /// A named struct rather than the labelled tuple it used to be, and the
    /// reason is not taste: as a tuple inside an `Optional` it crashes
    /// `swift-frontend` on a Swift 6.5-dev snapshot — an
    /// assertion in the `LoadableByAddress` SIL pass, on this property's
    /// setter, which stops the whole package compiling on that toolchain. A
    /// struct compiles. It reads no worse either way.
    struct PendingHoverExit {
        let region: HitTestRegion
        let handler: (MouseEvent) -> Bool
        let owner: ViewIdentity?
    }

    /// Notes that the event funnel is dispatching an input — a key, a
    /// modifier key, or any report from the mouse — so the reshapes from
    /// here on are its effect, not the hover handlers' own: the controls
    /// reshapes took a lane off since the last input are forgotten
    /// (``leftByReshape``), but for those resting under the pointer now. The
    /// mouse's are noted by ``dispatch(_:)`` itself, after the pointer's new
    /// cell.
    ///
    /// One resting under the pointer unentered is where its own hover's
    /// reshape left it — an `.onHover` that moved its view off the pointer
    /// and back as it was exited — and is kept until the pointer moves onto
    /// it (``dispatchMotion(_:)`` enters it then, as it enters anything).
    /// Forgotten, it was entered again at the next frame, and flickered once
    /// more, at every key typed anywhere. One that is
    /// elsewhere is forgotten, so a row a key scrolls away and back is
    /// entered as it comes back.
    package func noteInput() {
        guard !leftByReshape.isEmpty else { return }
        guard let position = restingPosition else {
            leftByReshape.removeAll(keepingCapacity: true)
            return
        }
        let resolved = resolveHover(at: position.x, y: position.y)
        leftByReshape = leftByReshape.filter { id in
            resolved.target?.handlerID == id || resolved.observers.contains { $0.handlerID == id }
        }
    }

    // Measured: `Terminal compatibility survey.md`, "Focus reporting".
    /// Lets go of the pointer: the terminal says it has left the window, as
    /// far as a terminal says so at all — the window has lost the focus (a
    /// focus-out report, mode 1004). Every lane is exited, as a move off the
    /// screen would exit it, the pointer rests nowhere known
    /// (``restingPosition``), and the help it was showing goes, held or not
    /// (`TooltipState.pointerLeft()`).
    ///
    /// A terminal reports no motion once the pointer is outside its window,
    /// and no mouse mode reports the pointer leaving it: a control stayed lit and
    /// a help stayed in the bar for as long as the pointer was away, and a
    /// reshape went on entering what it slid under the cell the pointer had
    /// left. A pointer that leaves without the focus going is still not
    /// heard. Nothing is entered again until the pointer next reports motion.
    ///
    /// - Returns: Whether anything was exited, or a help went: the frame that
    ///   draws it is owed.
    @discardableResult
    package func pointerLeft() -> Bool {
        let position = restingPosition ?? lastMotionPosition ?? (x: 0, y: 0)
        restingPosition = nil
        lastMotionPosition = nil
        leftByReshape.removeAll()
        var fired = exitLane(&hover, at: position)
        // Innermost first, as a pointer leaves nested regions.
        for index in observedHovers.indices.reversed() {
            fired = exitLane(&observedHovers[index], at: position) || fired
        }
        observedHovers = []
        if tooltipState?.pointerLeft() == true { fired = true }
        return fired
    }

    /// Exits `slot`'s hovered region, its handler told the pointer at
    /// `position` has left it, and leaves the lane on nothing.
    ///
    /// - Returns: Whether a handler was told.
    private func exitLane(_ slot: inout HoverSlot, at position: (x: Int, y: Int)) -> Bool {
        defer { slot = HoverSlot() }
        let target: PendingHoverExit? =
            slot.pendingExit
            ?? slot.handlerID.flatMap { id in
                slot.region.flatMap { region in
                    handlers[id].map {
                        PendingHoverExit(region: region, handler: $0.handle, owner: owner(of: id))
                    }
                }
            }
        guard let target else { return false }
        _ = StateRegistration.dispatching(from: target.owner) {
            target.handler(
                MouseEvent(
                    button: .none, phase: .exited,
                    x: position.x - target.region.localOriginX, y: position.y - target.region.localOriginY))
        }
        return true
    }

    /// Re-resolves the hover after the tree reshapes under a resting cursor.
    ///
    /// A reshape can slide a different control under a cursor that has not
    /// moved, and the lane would go on believing it hovers what it hovered: the
    /// same-region branch of `dispatchMotion` synthesises nothing, so hover
    /// strands on the control the cursor left (its box stuck lit) and never
    /// lights the one that arrived. Ids being positional made that the COMMON
    /// case, since the newcomer usually inherited the old number outright; they
    /// are interned per control now, and the re-resolve below is still what
    /// answers a control moving. The id is remapped here by the
    /// region's own identity — focusID when it has one, rectangle otherwise —
    /// and when a genuinely different control (or none) sits under the
    /// cursor, `.exited` goes to the RETAINED closure of the one that was
    /// left and `.entered` to the newcomer. Each lane is re-resolved against
    /// its own region — see ``resolveHover(at:y:)``.
    ///
    /// Re-resolved where the pointer is known to rest (``restingPosition``),
    /// and only there does anything hear `.entered`. Where that is not known
    /// — motion went unreported since — the lanes are re-resolved against the
    /// last move, as they always were, for the exits they owe, and enter
    /// nothing: the pointer may be anywhere.
    ///
    /// - Returns: Whether a handler said a transition delivered here meant
    ///   something, as a handler answers a move: the frame that draws it is
    ///   owed. The frame that reshaped the tree was drawn before its regions
    ///   came here, so a hover kept outside the view's state — a scrollbar's
    ///   lit arrow, which the bar's handler records on its scroller — was
    ///   drawn only at the pointer's next move. (A `@State` written here asks
    ///   for its frame itself.)
    @discardableResult
    func reconcileHoverAfterReshape() -> Bool {
        guard let position = restingPosition ?? lastMotionPosition else {
            hover.pendingExit = nil
            for index in observedHovers.indices { observedHovers[index].pendingExit = nil }
            return false
        }
        let entering = restingPosition != nil
        let resolved = resolveHover(at: position.x, y: position.y)
        var claimed = false
        hover = reconciled(hover, to: resolved.target, at: position, entering: entering, claimed: &claimed)
        var renamed: [HitTestRegion.HandlerID: HitTestRegion.HandlerID] = [:]
        observedHovers = reconciledObservers(
            observedHovers, to: resolved.observers, at: position, entering: entering, renamed: &renamed,
            claimed: &claimed)
        syncHoveredHelp(renamed: renamed)
        return claimed
    }

    /// The observer lanes of ``reconcileHoverAfterReshape()``: `slots`
    /// re-resolved against `current`, the observers in front of the control
    /// under the resting cursor now, outermost first.
    ///
    /// An observer still under the cursor — the same control, by
    /// ``isSameControl(_:_:)`` — carries on unheard. One that is not is
    /// exited, innermost first, and remembered (``leftByReshape``). One the
    /// reshape put under the cursor is entered, outermost first, at a known
    /// position while motion is reported, as a control a reshape slides under
    /// a cursor resting on nothing is (``reconciled(_:to:at:entering:)``) —
    /// one remembered too where it said a reshape may enter it again
    /// (``reenteredAfterReshapeIDs``).
    ///
    /// - Parameters:
    ///   - renamed: Gains each carried observer whose region is filed under
    ///     another id now, by its old id.
    ///   - claimed: Set when a handler said a transition meant something.
    private func reconciledObservers(
        _ slots: [HoverSlot], to current: [HitTestRegion], at position: (x: Int, y: Int), entering: Bool,
        renamed: inout [HitTestRegion.HandlerID: HitTestRegion.HandlerID], claimed: inout Bool
    ) -> [HoverSlot] {
        // By id first, and by rectangle only for what is left: of two of one
        // size, one inside the other, a rectangle takes either for either.
        var carried = Set<Int>()
        var places: [Int?] = slots.map { slot in
            guard let id = slot.handlerID,
                let index = current.indices.first(where: { current[$0].handlerID == id && !carried.contains($0) })
            else { return nil }
            carried.insert(index)
            return index
        }
        for place in slots.indices.reversed() {
            let slot = slots[place]
            let previous = slot.pendingExit?.region ?? slot.region
            if places[place] == nil {
                places[place] = current.indices.first {
                    !carried.contains($0) && isSameControl(previous, current[$0])
                }
            }
            if let index = places[place] {
                carried.insert(index)
                if let old = slot.handlerID, old != current[index].handlerID { renamed[old] = current[index].handlerID }
                continue
            }
            if deliverExit(of: slot, at: position) { claimed = true }
            if let left = previous?.handlerID { leftByReshape.insert(left) }
        }
        var next: [HoverSlot] = []
        for (index, region) in current.enumerated() {
            if carried.contains(index) {
                next.append(HoverSlot(handlerID: region.handlerID, region: region, pendingExit: nil))
            } else if entering, frameFinalSupport.motion,
                !leftByReshape.contains(region.handlerID) || reenteredAfterReshapeIDs.contains(region.handlerID)
            {
                next.append(entered(region, at: position, claimed: &claimed))
            }
        }
        return next
    }

    /// Tells the tooltips which hover observers the pointer is over now,
    /// outermost first, so that of nested views with help the innermost is
    /// the candidate (`TooltipState.observersHovered(_:)`).
    private func syncHoveredHelp(renamed: [HitTestRegion.HandlerID: HitTestRegion.HandlerID] = [:]) {
        tooltipState?.observersHovered(observedHovers.compactMap(\.handlerID), renamed: renamed)
        // A text cut in the place of the one the pointer was on, as a value
        // that changes under it is, takes over its tooltip where it stands.
        if let cut = cutTexts.hovered, let id = observedHovers.last?.handlerID, id.isHoveredCutText {
            tooltipState?.hoveredCutTextDrew(cut.text, owner: cut.owner, handlerID: id)
        }
    }

    // Re-resolving a lane resting on nothing: decisions-HELP A-HELP-1, "Left open".
    /// One lane of ``reconcileHoverAfterReshape()``: `slot` re-resolved against
    /// `current`, the region its lane finds under the resting cursor now.
    ///
    /// A lane resting on nothing is re-resolved too: a control the reshape put
    /// under the cursor is entered, as a move onto it would enter it. Only a
    /// lane that hovered something used to be, so a view a reshape slid under
    /// a cursor resting on blank space heard nothing until the cursor next
    /// moved — its `.onHover` unlit, its help never starting its delay.
    /// Only at a position known to
    /// be where the pointer rests (`entering`), and not while motion is not
    /// reported, when the control it enters would be left only by a move
    /// nobody hears: asked of ``frameFinalSupport``, the mode the terminal
    /// reports under since the last frame, not of ``activeSupport``, which
    /// the walk reset to the scene's base mid-frame — without motion unless
    /// the scene declares it, though an `.onHover` asks for it every frame.
    /// Entered once: the lane holds the control from then on,
    /// and the next reshape finds the same one. Never a control a reshape
    /// has taken a lane off since the last input (``leftByReshape``).
    ///
    /// A lane that hovered something enters the newcomer under the pointer
    /// only at a known position too (`entering`); it is exited as before,
    /// and what it left is remembered.
    private func reconciled(
        _ slot: HoverSlot, to current: HitTestRegion?, at position: (x: Int, y: Int), entering: Bool,
        claimed: inout Bool
    ) -> HoverSlot {
        guard slot.region != nil || slot.pendingExit != nil else {
            guard let current, entering, frameFinalSupport.motion, !leftByReshape.contains(current.handlerID)
            else { return slot }
            return entered(current, at: position, claimed: &claimed)
        }
        let previous = slot.pendingExit?.region ?? slot.region
        if let current, isSameControl(previous, current) {
            return HoverSlot(handlerID: current.handlerID, region: current, pendingExit: nil)
        }
        if deliverExit(of: slot, at: position) { claimed = true }
        if let left = previous?.handlerID { leftByReshape.insert(left) }
        guard let current, entering, !leftByReshape.contains(current.handlerID) else { return HoverSlot() }
        return entered(current, at: position, claimed: &claimed)
    }

    /// Tells the region a reshape took `slot` off that the resting cursor at
    /// `position` has left it: through the closure retained across the
    /// handler-table rebuild, or, regions replaced within one frame (no
    /// `beginRenderPass` between), through the handler still registered —
    /// the documented same-frame window.
    ///
    /// - Returns: Whether the handler said the exit meant something.
    private func deliverExit(of slot: HoverSlot, at position: (x: Int, y: Int)) -> Bool {
        if let pending = slot.pendingExit {
            let exit = MouseEvent(
                button: .none, phase: .exited,
                x: position.x - pending.region.localOriginX,
                y: position.y - pending.region.localOriginY)
            return StateRegistration.dispatching(from: pending.owner) { pending.handler(exit) }
        } else if let oldID = slot.handlerID, let oldHandler = handlers[oldID],
            let oldRegion = slot.region
        {
            let exit = MouseEvent(
                button: .none, phase: .exited,
                x: position.x - oldRegion.localOriginX,
                y: position.y - oldRegion.localOriginY)
            return StateRegistration.dispatching(from: owner(of: oldID)) { oldHandler(exit) }
        }
        return false
    }

    /// A lane on `region`, its handler told the resting cursor at `position`
    /// has entered it. Sets `claimed` when the handler says that meant
    /// something.
    private func entered(
        _ region: HitTestRegion, at position: (x: Int, y: Int), claimed: inout Bool
    ) -> HoverSlot {
        if let handler = handlers[region.handlerID] {
            let enter = MouseEvent(
                button: .none, phase: .entered,
                x: position.x - region.localOriginX,
                y: position.y - region.localOriginY)
            if StateRegistration.dispatching(from: owner(of: region.handlerID), { handler(enter) }) { claimed = true }
        }
        return HoverSlot(handlerID: region.handlerID, region: region, pendingExit: nil)
    }

    /// The closure a lane's hovered region still has in this frame's table,
    /// kept for the exit a reshape may owe it — `nil` when the lane hovers
    /// nothing the table still holds.
    func retainedExit(for slot: HoverSlot) -> PendingHoverExit? {
        guard let id = slot.handlerID, let handler = handlers[id], let region = slot.region
        else { return nil }
        return PendingHoverExit(region: region, handler: handler.handle, owner: owner(of: id))
    }

    /// Whether two regions are the same CONTROL across a reshape: their
    /// focusIDs when both have one, otherwise one handler id, which is interned
    /// per view, or one rectangle.
    ///
    /// The id comes first because a view can change its own size under the
    /// pointer: a label that widens as it's hovered is still what the pointer is
    /// on, and by rectangle alone it read as another control, was exited, and was
    /// remembered as left, so it never lit again. A view that moved off the
    /// pointer doesn't get here: it isn't what the pointer resolves to now.
    private func isSameControl(_ a: HitTestRegion?, _ b: HitTestRegion) -> Bool {
        guard let a else { return false }
        if let fa = a.focusID, let fb = b.focusID { return fa == fb }
        if a.handlerID == b.handlerID { return true }
        // A cut text in the place of another, which may be shorter: at one end of it.
        if a.handlerID.isHoveredCutText, b.handlerID.isHoveredCutText, a.offsetY == b.offsetY {
            return a.offsetX == b.offsetX || a.offsetX + a.width == b.offsetX + b.width
        }
        return a.offsetX == b.offsetX && a.offsetY == b.offsetY
            && a.width == b.width && a.height == b.height
    }

    // Until 2026-10-18 only the outermost `.onHover` heard the pointer
    // (semantic audit item 31). The app's `.onMouseEvent` closure became an
    // observer after overdu's feedback, 2026-11-20.
    /// The regions hover resolves against at a point, one per lane: the
    /// innermost region that is NOT a hover observer — the control the pointer
    /// is over — and every observer IN FRONT of it, outermost first (the
    /// order `matchingRegions` finds them in: a wrapper appends its region
    /// after its content's, so it comes first).
    ///
    /// An observer behind that control is occluded, and not among them. That
    /// keeps a page's `.onHover` under a modal's consuming backdrop, or under
    /// an open menu, hearing nothing, as it did when an observer was an
    /// ordinary region. Every observer in front of the control is: nested
    /// `.onHover`s each hear the pointer enter and leave their own region, as
    /// SwiftUI's do ("a region for detecting pointer movement with the size
    /// and position of this view").
    ///
    /// The app's own `.onMouseEvent` closure (``registerApplicationHandler(in:_:)``)
    /// is an observer here too: it hears the pointer come and go over its view
    /// and leaves the hover to what is inside it, whatever it returns. As the
    /// control under the pointer it took the hover from everything inside it,
    /// though it answered `false` to every event ("Return `true` to claim the
    /// event"): an `.onContinuousHover` or a `help(_:)` inside heard nothing,
    /// and nor did one inside `.onScrollWheel`, which is built on it.
    private func resolveHover(at x: Int, y: Int) -> (target: HitTestRegion?, observers: [HitTestRegion]) {
        let matching = matchingRegions(at: x, y: y)
        // The innermost, a cut text being inside every view with help round it.
        let cutText = hoveredCutText(at: x, y: y).map { [$0] } ?? []
        // The common frame has no observer, and is the control's lane alone —
        // but for a bordered box's interior, which the pointer sees through.
        guard !hoverObserverIDs.isEmpty || !applicationHandlerIDs.isEmpty else {
            return (matching.first { $0.handlerID != .selectionInterior }, cutText)
        }
        var observers: [HitTestRegion] = []
        for region in matching where region.handlerID != .selectionInterior {
            guard hoverObserverIDs.contains(region.handlerID) || applicationHandlerIDs.contains(region.handlerID)
            else { return (region, observers + cutText) }
            observers.append(region)
        }
        return (nil, observers + cutText)
    }

    // Every cell, not the first alone: decisions-HELP A-HELP-1, "Left open".
    /// Whether the hover observer registered this frame as `id` is one a
    /// pointer can reach: whether a pointer on some cell of its regions would
    /// be heard by it, rather than by nothing (no such region: the view is
    /// gone, or clipped away) or by something in front of it that takes the
    /// hover (a sheet's backdrop, an open menu, a hover observer inside it).
    ///
    /// For a tooltip held while the status bar's own rows moved the page
    /// under a resting pointer (`TooltipState.held`): the pointer is not on
    /// its view, so the hover machine reports nothing that happens to it.
    ///
    /// Every cell until one is heard, not the first alone: a view whose
    /// top-left cell something covered was taken for unreachable, and its
    /// help let go, though the pointer could rest on the rest of it.
    /// Asked once a frame, and only
    /// while a help is held.
    package func reachesHoverObserver(_ id: HitTestRegion.HandlerID) -> Bool {
        if id.isHoveredCutText { return region(ofHoveredCutText: id) != nil }
        guard id != .selectionInterior,
            hoverObserverIDs.contains(id) || applicationHandlerIDs.contains(id),
            pointerStyleRegions[id] == nil,
            !wheelHandlerIDs.contains(id)
        else { return false }
        let hasPointerStyles = !pointerStyleRegions.isEmpty
        let hasWheelOnly = !wheelHandlerIDs.isEmpty
        for (index, region) in regions.enumerated()
        where region.handlerID == id && !region.namesNoHandler && region.width > 0 && region.height > 0 {
            let maxX = region.offsetX + region.width
            let maxY = region.offsetY + region.height
            var occluders: [HitTestRegion] = []
            var completelyOccluded = false
            for front in regions[(index + 1)...] {
                guard !front.namesNoHandler, front.width > 0, front.height > 0 else { continue }
                let frontID = front.handlerID
                guard frontID != .selectionInterior,
                    !hoverObserverIDs.contains(frontID),
                    !applicationHandlerIDs.contains(frontID),
                    !(hasPointerStyles && pointerStyleRegions[frontID] != nil),
                    !(hasWheelOnly && wheelHandlerIDs.contains(frontID))
                else { continue }
                let frontMaxX = front.offsetX + front.width
                let frontMaxY = front.offsetY + front.height
                guard front.offsetX < maxX, frontMaxX > region.offsetX,
                    front.offsetY < maxY, frontMaxY > region.offsetY
                else { continue }
                if front.offsetX <= region.offsetX, frontMaxX >= maxX,
                    front.offsetY <= region.offsetY, frontMaxY >= maxY
                {
                    completelyOccluded = true
                    break
                }
                occluders.append(front)
            }
            if completelyOccluded { continue }
            if occluders.isEmpty { return true }
            for y in region.offsetY..<maxY {
                for x in region.offsetX..<maxX where !occluders.contains(where: { $0.contains(x: x, y: y) }) {
                    return true
                }
            }
        }
        return false
    }

    /// Processes a bare cursor-motion event by synthesising
    /// `.entered` / `.exited` transitions on the affected
    /// handlers — the hover state machine.
    ///
    /// Why route `.moved` separately:
    ///
    /// - There is no useful "the cursor moved here" semantic
    ///   that a single hit-test-based dispatch could deliver.
    ///   What views actually care about is "the cursor is now
    ///   over me" / "the cursor left me", and that requires
    ///   tracking which region the cursor was over previously.
    /// - Synthesising transitions in one place keeps the rest
    ///   of the dispatcher dumb. Modifiers like ``OnHover``
    ///   only have to react to the synthetic `.entered` /
    ///   `.exited` phases; they never deal with raw motion.
    ///
    /// Returns `true` where a handler told of the move says it
    /// changed something, so the AppRunner re-renders the view
    /// tree to show it: an `.entered` on a new region, an
    /// `.exited` on the previous one, or, for motion inside the
    /// region already hovered, a localised `.moved`. A handler
    /// that declines asks for no frame: most regions, a tappable
    /// row's or a list's, look the same with the pointer over
    /// them, and a frame at each edge the pointer crossed drew
    /// the whole tree to write nothing.
    ///
    /// The machine runs on two lanes: the control under the pointer, and the
    /// hover observer in front of it (``registerHoverObserver(in:_:)``). Each lane
    /// transitions on its own, and the motion wants a render when either does.
    func dispatchMotion(_ event: MouseEvent) -> Bool {
        let resolved = resolveHover(at: event.x, y: event.y)
        // A report from the cell the pointer was already on moves nothing.
        let movedCell = lastMotionPosition.map { $0.x != event.x || $0.y != event.y } ?? true
        // Real motion supersedes any reshape bookkeeping: `advancing` hands
        // each lane back with its pending exit dropped.
        lastMotionPosition = (event.x, event.y)
        var fired = false
        // Only what asked for the pointer's place hears a move within a cell.
        hover = advancing(hover, to: resolved.target, by: event, offeringMove: movedCell, fired: &fired)
        observedHovers = advancingObservers(observedHovers, to: resolved.observers, by: event, fired: &fired)
        syncHoveredHelp()
        // After the lanes, whose `.entered` takes back a tooltip held through
        // the status bar's reflow when the move lands on its view again
        // (`TooltipState.held`); one the move left behind goes, and its
        // going is the frame this motion asks for.
        if movedCell, tooltipState?.notePointerMoved(toRow: event.y) == true { fired = true }
        // And the focus, where it follows the pointer: after the lanes, so the
        // control it lands on has heard the pointer enter first.
        if focusFollowingPointer(event, movedCell: movedCell) { fired = true }
        return fired
    }

    /// The observer lanes of ``dispatchMotion(_:)``: `slots` moved onto
    /// `current`, the observers in front of the control under the pointer,
    /// outermost first. One the pointer left is exited, innermost first; one
    /// it is still in is offered the move; one it came into is entered,
    /// outermost first, so the innermost hears it last.
    private func advancingObservers(
        _ slots: [HoverSlot], to current: [HitTestRegion], by event: MouseEvent, fired: inout Bool
    ) -> [HoverSlot] {
        let currentIDs = Set(current.map(\.handlerID))
        for slot in slots.reversed() where slot.handlerID.map({ !currentIDs.contains($0) }) ?? false {
            _ = advancing(slot, to: nil, by: event, offeringMove: true, fired: &fired)
        }
        return current.map { region in
            let slot = slots.first { $0.handlerID == region.handlerID } ?? HoverSlot()
            return advancing(slot, to: region, by: event, offeringMove: true, fired: &fired)
        }
    }

    /// One lane of ``dispatchMotion(_:)``: `slot` moved onto `current`, the
    /// region its lane resolves under the pointer, with the transitions that
    /// takes delivered on the way. Sets `fired` when the move wants a render.
    private func advancing(
        _ slot: HoverSlot, to current: HitTestRegion?, by event: MouseEvent, offeringMove: Bool, fired: inout Bool
    ) -> HoverSlot {
        let currentID = current?.handlerID
        let next = HoverSlot(handlerID: currentID, region: current, pendingExit: nil)

        // Still inside the same region: some controls are not one target but
        // many — a scrollbar's arrows and thumb share one region, and the cell
        // under the pointer is what lifts — so the move is offered to the
        // handler, which answers whether it changed anything.
        if currentID == slot.handlerID {
            if offeringMove, let currentID, let handler = handlers[currentID], let current {
                let moved = MouseEvent(
                    button: .none, phase: .moved,
                    x: event.x - current.localOriginX, y: event.y - current.localOriginY,
                    shift: event.shift, ctrl: event.ctrl, meta: event.meta,
                    subcellX: event.subcellX, subcellY: event.subcellY
                )
                if StateRegistration.dispatching(from: owner(of: currentID), { handler(moved) }) { fired = true }
            }
            return next
        }

        // Fire .exited on the previously hovered handler if it
        // is still registered. (Between event and re-render,
        // the previous frame's handlers are still in `handlers`
        // — beginRenderPass for the next frame hasn't run yet.)
        // Coordinates are localised to the region, honouring the
        // dispatcher's contract for every phase — hover handlers
        // mostly ignore them, but DraggableModifier hit-tests the
        // transition point against its content's regions to route
        // hover through to interactive children.
        if let oldID = slot.handlerID, let oldHandler = handlers[oldID] {
            let offset =
                slot.region.map { (x: $0.localOriginX, y: $0.localOriginY) }
                ?? regionOffset(for: oldID)
                ?? (0, 0)
            let exit = MouseEvent(
                button: .none, phase: .exited,
                x: event.x - offset.x, y: event.y - offset.y,
                shift: event.shift, ctrl: event.ctrl, meta: event.meta
            )
            if StateRegistration.dispatching(from: owner(of: oldID), { oldHandler(exit) }) { fired = true }
        }

        if let newID = currentID, let newHandler = handlers[newID], let current {
            let enter = MouseEvent(
                button: .none, phase: .entered,
                x: event.x - current.localOriginX, y: event.y - current.localOriginY,
                shift: event.shift, ctrl: event.ctrl, meta: event.meta,
                subcellX: event.subcellX, subcellY: event.subcellY
            )
            if StateRegistration.dispatching(from: owner(of: newID), { newHandler(enter) }) { fired = true }
        }
        return next
    }
}
