//  🖥️ TUI — A Terminal UI framework for Swift
//  DropZone.swift
//
//  Created by Wade Tregaskis
//  License: MIT

/// The registration every drop destination makes: its rendered rectangle as
/// a zone the drag session hit-tests, and the target behind it.
package enum DropZone {
    /// Registers `buffer`'s rectangle as a drop target for this frame.
    ///
    /// - Parameters:
    ///   - buffer: The destination's rendered content, which gains the zone's
    ///     region.
    ///   - context: The render context; nothing is registered outside a
    ///     running app (no dispatcher or no session).
    ///   - accepts: Whether a drag carrying this payload can land here.
    ///   - perform: Performs the drop, given the payload and where it landed;
    ///     answers whether the destination took it.
    ///   - setTargeted: Told `true` when an accepted drag moves over the zone,
    ///     `false` when it leaves or drops.
    ///   - hovering: Told the pointer's cell, local to the zone, on every move
    ///     while it is the targeted one.
    ///   - hoveringInfo: Told the same, as the ``DropInfo`` a drop there would
    ///     be handed — for a destination that answers each move, as SwiftUI's
    ///     drop delegate does.
    ///   - proposedOperation: The operation the destination proposes for the
    ///     drag over it, which the preview's badge names; `nil` for none.
    ///   - focusIDs: The focus stops the destination answers on, which a
    ///     drag carried from the keyboard can be at; empty to take the stops
    ///     drawn inside it.
    ///   - ownFocusID: The destination's own focus stop, where its content has
    ///     none, which the zone's region carries, so a scroll view brings the
    ///     destination into sight when Tab reaches it — a carried drag's Tab
    ///     included — as it does a `.focusable()` view.
    ///   - unfocusableStop: The stop of a destination under `.disabled(true)`,
    ///     which takes no focus but which a carried drag can be at all the
    ///     same, as the pointer's can drop there
    ///     (``TransferKeys/unfocusableStop(own:stops:context:)``); `nil`
    ///     where `focusIDs` are the stops. The region does not carry it: it
    ///     is no focus stop, and a click must not ask for it.
    ///   - token: Which of the zones a container files at its own identity
    ///     this one is (``DragAndDropSession/Target/token``); `nil` for a
    ///     destination of its own.
    @MainActor
    package static func install(
        on buffer: inout FrameBuffer, context: RenderContext,
        accepts: @escaping (Any) -> Bool,
        perform: @escaping (Any, DropInfo) -> Bool,
        setTargeted: @escaping (Bool) -> Void,
        hovering: ((_ x: Int, _ y: Int) -> Void)? = nil,
        hoveringInfo: ((DropInfo) -> Void)? = nil,
        proposedOperation: (() -> DropOperation?)? = nil,
        focusIDs: [String] = [],
        ownFocusID: String? = nil,
        unfocusableStop: String? = nil,
        token: Int? = nil
    ) {
        guard let dispatcher = context.environment.mouseEventDispatcher,
            let session = context.environment.dragAndDropSession
        else { return }

        // An inert region: it never consumes events itself (so clicks reach
        // the content), but its composited rectangle is the drop zone.
        // INSERTED AT THE FRONT, not appended: the dispatcher routes clicks
        // to the innermost (last-registered) matching region and stops even
        // when the handler declines, so an appended zone would eat every
        // press over its content — a `.draggable` chip INSIDE a drop zone
        // could never start its drag. Fronting the region keeps interactive
        // children clickable (the same fallback-region pattern List and
        // Picker containers use), while drop TARGETING is unaffected — it
        // matches hit ids against the registered targets and skips
        // non-targets, so the zone is still found at any depth.
        let id = dispatcher.registerPassive(in: context) { _ in false }
        buffer.hitTestRegions.insert(contentsOf: buffer.frameHitRegions(handlerID: id, focusID: ownFocusID), at: 0)

        // The THIRD per-frame write a destination makes. The handler above is
        // replayed and the region travels in the buffer, but the session's
        // target registry is emptied every frame exactly as the handler table
        // is — so a served frame that did not register here left hit-testing
        // finding the id and `resolveTarget` finding nothing behind it. Hence
        // the journalled form.
        // Where a drop at `event` lands, in the destination's local space: the
        // event is absolute, the region offset is known here. The drag is
        // still active while its drop performs, so the preview frame is
        // reportable — localized the same way (effects anchor to the image,
        // not the cursor).
        //
        // Both held weakly: the session holds this target until the next
        // frame's registrations replace it — after the app's last frame, for
        // good — so a target holding the session back is a cycle, and the
        // dispatcher it held kept every handler's objects alive after the loop
        // (`ControlLifetimeTests`).
        let info = { [weak dispatcher, weak session] (event: MouseEvent, payload: Any) -> DropInfo in
            let (dx, dy) = dispatcher?.regionOffset(for: id) ?? (0, 0)
            let frame = session?.previewFrame() ?? (x: event.x, y: event.y, width: 0, height: 0)
            return DropInfo(
                x: event.x - dx, y: event.y - dy,
                shift: event.shift, ctrl: event.ctrl, meta: event.meta,
                previewX: frame.x - dx, previewY: frame.y - dy,
                previewWidth: frame.width, previewHeight: frame.height,
                payload: DropPayload(payload))
        }
        var target = DragAndDropSession.Target(
            handlerID: id,
            accepts: accepts,
            perform: { payload, event in perform(payload, info(event, payload)) },
            setTargeted: setTargeted,
            proposedOperation: proposedOperation,
            identity: context.identity
        )
        target.focusIDs = focusIDs
        if focusIDs.isEmpty, let unfocusableStop {
            target.focusIDs = [unfocusableStop]
            target.focusIDsTakeFocus = false
        }
        target.token = token
        if hovering != nil || hoveringInfo != nil {
            target.hovering = { [weak session] x, y in
                hovering?(x, y)
                if let hoveringInfo, let event = session?.lastAbsoluteEvent, let payload = session?.active?.payload {
                    hoveringInfo(info(event, payload))
                }
            }
        }
        session.registerTarget(target, in: context)
    }
}

extension DropInfo {
    /// A drop made by Paste rather than by a drag: at the destination's first
    /// cell, with no modifiers held and no preview.
    package static func pasted(_ payload: Any) -> DropInfo {
        DropInfo(
            x: 0, y: 0, shift: false, ctrl: false, meta: false, previewX: 0, previewY: 0,
            previewWidth: 0, previewHeight: 0, payload: DropPayload(payload))
    }

    /// What the drag carries, as its source gave it.
    package var carriedValue: Any? { payload?.value }
}
