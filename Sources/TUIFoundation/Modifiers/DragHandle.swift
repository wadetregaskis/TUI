//  🖥️ TUI — A Terminal UI framework for Swift
//  DragHandle.swift
//
//  Created by Wade Tregaskis
//  License: MIT

/// The shared plumbing of a drag-handle surface: claims left presses over a
/// rendered buffer, reports genuine drags (press + movement) through
/// callbacks, and keeps the buffer's interactive children working — a press
/// released without movement forwards to the child under the cursor as an
/// ordinary click, and hover transitions ride through likewise.
///
/// Used by ``DraggableModifier`` (drag-and-drop payloads) and the gradient
/// editor's stop chips (live reordering while the drag moves).
package enum _DragHandle {
    /// Registers the handle's handler and appends its whole-buffer region
    /// (innermost, so it claims presses ahead of the children it forwards
    /// to). Callback events are localised to the buffer's origin; a drag's
    /// events stay localised to the ORIGINAL press region even when content
    /// re-renders mid-drag (the dispatcher's press capture).
    ///
    /// - Parameter focusID: The focus stop the handle's region carries: a
    ///   `.draggable`'s own, where its content has none, so a scroll view
    ///   brings the view into sight when Tab reaches it, as it does a
    ///   `.focusable()` view, whose region carries its stop too.
    /// - Returns: The handle's region's id.
    @MainActor
    @discardableResult
    package static func install(
        on buffer: inout FrameBuffer,
        context: RenderContext,
        dispatcher: MouseEventDispatcher,
        focusID: String? = nil,
        onDragBegin: @escaping (MouseEvent, _ grab: (x: Int, y: Int)) -> Void,
        onDragMove: @escaping (MouseEvent) -> Void,
        onDragEnd: @escaping (MouseEvent) -> Void
    ) -> HitTestRegion.HandlerID {
        // The content's interactive regions, captured WITH their handler
        // closures. Clicks and hover forward to them below — and that must
        // go through closures, never ids: the dispatcher's table of closures
        // is rebuilt on every walk while a press or hover routinely spans one
        // (a consumed press requests a re-render), so a child that stopped
        // rendering would leave an id resolving to nothing at delivery time.
        // Same reasoning as the dispatcher's own press capture.
        let children = DragHandleChildren(
            all: buffer.hitTestRegions.compactMap { region in
                dispatcher.handler(for: region.handlerID).map { (region, $0) }
            })

        let scratch = DragScratch()
        // Weak: the dispatcher holds this handler (see `Button`'s).
        let id = dispatcher.register(in: context) { [weak dispatcher] event in
            // Hover transitions land here (the handle's region is the
            // innermost); ride them through to the children so they keep
            // their hover affordance. STATELESSLY: the hover-on re-render
            // replaces this closure (and its scratch) before the matching
            // .exited arrives, so remembering "which child is hovered" in
            // the closure loses the exit and strands the child hovered —
            // the gradient chips' stuck hover bullet. The dispatcher
            // remembers it.
            switch event.phase {
            case .entered:
                _ = children.hover(event, from: [], in: dispatcher)
                return true
            case .moved:
                return children.hover(event, from: dispatcher?.hoveredInDragHandle ?? [], in: dispatcher)
            case .exited:
                children.unhover(event, in: dispatcher)
                return true
            default:
                break
            }
            guard event.button == .left else { return false }
            switch event.phase {
            case .pressed:
                scratch.isDragging = false
                // The grab point: where the press landed within this
                // surface. `.grabPoint`-anchored previews keep this cell
                // under the cursor for the whole drag.
                scratch.grab = (event.x, event.y)
                return true
            case .dragged:
                if !scratch.isDragging {
                    scratch.isDragging = true
                    onDragBegin(event, scratch.grab)
                } else {
                    onDragMove(event)
                }
                return true
            case .released:
                FocusDebugLog.write(
                    "drag handle release: isDragging=\(scratch.isDragging) at (\(event.x), \(event.y))")
                if scratch.isDragging {
                    onDragEnd(event)
                    scratch.isDragging = false
                } else if children.click(event) {
                    // A press released without movement is a CLICK. The
                    // press itself was claimed (as a potential drag), so
                    // deliver the whole click — synthetic press, then the
                    // release — to the interactive child under the cursor:
                    // a Button inside a drag handle still clicks.
                } else if let handlerID = scratch.handlerID {
                    // Nothing interactive INSIDE wanted it, so the click was
                    // never this handle's: hand it to whatever the handle is
                    // sitting on. A `List` row is the case that matters — a
                    // row of plain `Text` has no child to forward to, so a
                    // list of `.draggable` rows swallowed every click and
                    // could only be selected from the keyboard.
                    dispatcher?.passClickThrough(from: handlerID, event: event)
                }
                return true
            default:
                return false
            }
        }
        scratch.handlerID = id
        dispatcher.fileDragHandle(id, in: context)
        // Where text selection is enabled — around this handle, or by a scope
        // already filed this walk (one inside its content, a table's cells) —
        // a press on selectable text that no control's label is passes the
        // handle over (`PressRole.dragSource`). One read elsewhere.
        if context.environment.textSelectionAllowed == true || dispatcher.hasEnabledSelectionScope {
            dispatcher.filePressRole(.dragSource, for: id, in: context)
        }
        // A pointer style in the content shows through the handle, which
        // takes the presses and hides nothing.
        dispatcher.fileSeeThroughPointerShapes(for: id, over: buffer.hitTestRegions, in: context)
        buffer.hitTestRegions += buffer.frameHitRegions(handlerID: id, focusID: focusID)
        return id
    }
}

/// Per-handler scratch: whether the current press has turned into a drag,
/// and where it grabbed the surface. Press/drag/release all route through
/// the dispatcher's press capture to the SAME closure, so this state is
/// safe here; hover state is NOT (enter and exit straddle a re-render that
/// replaces the closure), which is why hover is handled statelessly above.
private final class DragScratch {
    var isDragging = false
    var grab: (x: Int, y: Int) = (0, 0)
    /// This handle's own handler id, stored back once registration returns it
    /// (the closure needs it, and cannot capture a `let` it is being assigned
    /// to). A click the handle turns out not to want is passed through from
    /// here to the region behind it.
    var handlerID: HitTestRegion.HandlerID?
}

/// What a drag handle's content holds that hears the pointer: its regions,
/// each with its handler, in the space of the handle's own events, whose
/// region sits at the buffer's origin.
private struct DragHandleChildren {
    typealias Child = (region: HitTestRegion, handler: (MouseEvent) -> Bool)

    let all: [Child]

    /// The children at a point, innermost first: last registered, as
    /// dispatched.
    private func at(_ event: MouseEvent) -> [Child] {
        all.reversed().filter { $0.region.contains(x: event.x, y: event.y) }
    }

    @discardableResult
    private func forward(_ event: MouseEvent, phase: MousePhase, to child: Child) -> Bool {
        child.handler(
            MouseEvent(
                button: event.button, phase: phase,
                x: event.x - child.region.offsetX, y: event.y - child.region.offsetY,
                shift: event.shift, ctrl: event.ctrl, meta: event.meta,
                clickCount: event.clickCount))
    }

    /// Gives a whole click to the first child under it to take the press. One
    /// that declines it, as a hover's region does, is passed over.
    ///
    /// - Returns: Whether any took it.
    func click(_ event: MouseEvent) -> Bool {
        guard let taker = at(event).first(where: { forward(event, phase: .pressed, to: $0) }) else { return false }
        forward(event, phase: .released, to: taker)
        return true
    }

    /// Tells the children the pointer came to, left or moved over: the control
    /// under it, and the hover observers in front of that.
    ///
    /// - Parameter before: What it was over until now.
    /// - Returns: Whether that changed, or a child says it wants drawing.
    @MainActor
    func hover(
        _ event: MouseEvent, from before: Set<HitTestRegion.HandlerID>, in dispatcher: MouseEventDispatcher?
    ) -> Bool {
        guard let dispatcher else { return false }
        var under: [Child] = []
        for child in at(event) {
            under.append(child)
            if !dispatcher.hoverObserverIDs.contains(child.region.handlerID) { break }
        }
        let now = Set(under.map(\.region.handlerID))
        dispatcher.hoveredInDragHandle = now
        let left = before.subtracting(now)
        for child in all where left.contains(child.region.handlerID) {
            forward(event, phase: .exited, to: child)
        }
        var changed = before != now
        for child in under.reversed() {
            let wasIn = before.contains(child.region.handlerID)
            if forward(event, phase: wasIn ? .moved : .entered, to: child) { changed = true }
        }
        return changed
    }

    /// Tells the children the pointer was over that it has left: every child
    /// where it isn't known which those are.
    @MainActor
    func unhover(_ event: MouseEvent, in dispatcher: MouseEventDispatcher?) {
        let before = dispatcher?.hoveredInDragHandle ?? []
        dispatcher?.hoveredInDragHandle = []
        let left = all.filter { before.contains($0.region.handlerID) }
        for child in left.isEmpty && !before.isEmpty ? all : left { forward(event, phase: .exited, to: child) }
    }
}
