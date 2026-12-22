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
    /// to). Callback events are localized to the buffer's origin; a drag's
    /// events stay localized to the ORIGINAL press region even when content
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
        let children: [(region: HitTestRegion, handler: (MouseEvent) -> Bool)] =
            buffer.hitTestRegions.compactMap { region in
                dispatcher.handler(for: region.handlerID).map { (region, $0) }
            }
        // Innermost child at a point (in the buffer's space, which is also
        // the space of the events this handler receives — its region sits at
        // the buffer's origin). Last-registered = innermost, as dispatched.
        func innermostChild(atX x: Int, y: Int) -> (region: HitTestRegion, handler: (MouseEvent) -> Bool)? {
            children.last { $0.region.contains(x: x, y: y) }
        }
        func forward(
            _ event: MouseEvent, phase: MousePhase,
            to child: (region: HitTestRegion, handler: (MouseEvent) -> Bool)
        ) {
            let localized = MouseEvent(
                button: event.button, phase: phase,
                x: event.x - child.region.offsetX, y: event.y - child.region.offsetY,
                shift: event.shift, ctrl: event.ctrl, meta: event.meta,
                clickCount: event.clickCount)
            _ = child.handler(localized)
        }

        let scratch = DragScratch()
        // Weak: the dispatcher holds this handler (see `Button`'s).
        let id = dispatcher.register(in: context) { [weak dispatcher] event in
            // Hover transitions land here (the handle's region is the
            // innermost); ride them through to the children so they keep
            // their hover affordance. STATELESSLY: the hover-on re-render
            // replaces this closure (and its scratch) before the matching
            // .exited arrives, so remembering "which child is hovered" in
            // the closure loses the exit and strands the child hovered —
            // the gradient chips' stuck hover bullet. Entering targets the
            // child under the cursor; exiting broadcasts to every child (a
            // child that isn't hovered treats it as a no-op).
            switch event.phase {
            case .entered:
                if let child = innermostChild(atX: event.x, y: event.y) {
                    forward(event, phase: .entered, to: child)
                }
                return true
            case .exited:
                for child in children {
                    forward(event, phase: .exited, to: child)
                }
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
                debugFocusLog(
                    "drag handle release: isDragging=\(scratch.isDragging) at (\(event.x), \(event.y))")
                if scratch.isDragging {
                    onDragEnd(event)
                    scratch.isDragging = false
                } else if let child = innermostChild(atX: event.x, y: event.y) {
                    // A press released without movement is a CLICK. The
                    // press itself was claimed (as a potential drag), so
                    // deliver the whole click — synthetic press, then the
                    // release — to the interactive child under the cursor:
                    // a Button inside a drag handle still clicks.
                    forward(event, phase: .pressed, to: child)
                    forward(event, phase: .released, to: child)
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
