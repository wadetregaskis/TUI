//  🖥️ TUI — A Terminal UI framework for Swift
//  RowReorderGesture.swift
//
//  The left button's press, drag and release over a `List`'s or a `Table`'s
//  rows, as far as they are a reorder: picking a row up, tracking it, and
//  ending the gesture by a cancel or a drop. What is left of a release after
//  that is a click, which each control answers itself.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

/// The reorder half of a row container's pointer gesture, written once for
/// `_ListCore` and `_TableCore`.
///
/// Each line here was a fix (the auto-scroll armed on motion, the cancellation
/// consumed on the release, the session asked before the captured handler,
/// the frame suppressed while nothing moved), and each used to be made in two
/// closures that did not name each other. What differs between the two
/// controls is passed in: which row a press picks up and by which line, and
/// how the carried rows' picture is made.
@MainActor
package enum RowReorderGesture {
    /// The press: picks the row under it up for a possible reorder, when the
    /// rows can be reordered and the press is on one. The caller claims the
    /// press either way, so the matching drag and release route back to it.
    ///
    /// - Parameters:
    ///   - grabX: The cell of the row's line the press landed on.
    ///   - reorderableRow: The row a press here picks up, `nil` off the rows.
    ///     Asked only where the rows can be reordered.
    ///   - grabLine: The line of that row the press holds it by, asked once
    ///     the row is picked up.
    package static func pressed<ID: Hashable>(
        handler: ItemListHandler<ID>, focusID: String, session: DragAndDropSession?, focusManager: FocusManager?,
        grab: RowReorderGrabPoint, grabX: Int, reorderableRow: () -> Int?, grabLine: (Int) -> Int
    ) {
        guard handler.onMove != nil, let row = reorderableRow() else { return }
        handler.beginReorder(grabbing: row)
        // Which control the gesture belongs to is the session's to know from
        // here on: every event after this one is answered by whichever
        // control is on screen under that focus identity, not by the one the
        // caller's closure captured.
        handler.armReorderSession(session, focusID: focusID)
        // Focus follows the gesture, so the keyboard reaches this control for
        // the length of it — that is what lets the navigators scroll one that
        // was not focused before the drag began.
        focusManager?.focus(id: focusID)
        grab.x = grabX
        grab.y = grabLine(row)
    }

    /// A drag: any motion during a grab is a reorder, not a click.
    ///
    /// - Parameters:
    ///   - contentY: The drag's position in the handler's content-line space,
    ///     `nil` off the rows. Read only where there is no session: the
    ///     session localises the cursor itself.
    ///   - float: Starts the carried rows' floating picture on the first
    ///     movement, or advances it on every one after: told the handler that
    ///     holds the rows now, and whether the reorder was under way before
    ///     this movement.
    package static func dragged<ID: Hashable>(
        handler: ItemListHandler<ID>, session: DragAndDropSession?, dispatcher: MouseEventDispatcher,
        contentY: () -> Int?, float: (_ holding: any RowReorderHosting, _ wasActive: Bool) -> Void
    ) {
        // Edge auto-scroll applies to reordering too, and the two feedback
        // modes that open no drag session (`.live`, `.dimmed`) have to say so
        // explicitly. Armed on the first MOTION rather than at the press:
        // arming a motionless long-press near an edge started scrolling the
        // rows out from under a click once the dwell elapsed, with nothing in
        // hand. Gated on the grab actually having begun — the caller claims
        // every press, including ones that missed the reorderable rows.
        session?.armReorderAutoScrollOnMotion(owner: handler)
        // Tracked through the session, which resolves the gesture against the
        // control rendering NOW and localises the cursor by that control's
        // rectangle — the captured coordinates describe the press frame,
        // which is a different place the moment anything moves. Without a
        // session (a headless harness) there is only ever one control, so the
        // captured handler and coordinates are the same answer.
        let holding: any RowReorderHosting = session?.reorderHandler ?? handler
        let wasActive = holding.isReordering
        if let session {
            session.trackReorder()
        } else {
            handler.dragReorder(toContentY: contentY())
        }
        // Read again: what holds the rows after the movement is what draws
        // them and says whether anything changed.
        let current: any RowReorderHosting = session?.reorderHandler ?? handler
        float(current, wasActive)
        dispatcher.suppressFrameForCurrentDrag(unless: wasActive || current.isReordering)
    }

    /// The release, as far as it ends a reorder. `true` when it did, by a
    /// cancel or a drop, and the event is spent; `false` when the gesture was
    /// no reorder, and the release is a click for the caller to answer.
    ///
    /// - Parameter contentY: As ``dragged(handler:session:dispatcher:contentY:float:)``'s.
    package static func released<ID: Hashable>(
        handler: ItemListHandler<ID>, focusID: String, session: DragAndDropSession?, focusManager: FocusManager?,
        contentY: () -> Int?
    ) -> Bool {
        // Whatever this turns out to be — a drop, or a click that never
        // moved — the gesture is over, so let go of the edge auto-scroll.
        // (The session's `end()` only runs for a real drop.)
        session?.disarmAutoScroll()
        // A cancel already put the rows back and ended the drag; the release
        // that follows is the tail of a cancelled gesture, not a click on
        // whatever is under the pointer. The SESSION is asked first: after a
        // page round-trip the handler latch sits on the adopted replacement,
        // which the fallback below is not (see
        // `DragAndDropSession.cancelReorder`).
        if session?.consumeReorderCancellation() == true { return true }
        let releasing: any RowReorderHosting = session?.reorderHandler ?? handler
        if releasing.reorderCancelled {
            releasing.noteReorderCancelled(false)
            return true
        }
        // A reorder drop, if this gesture was one. `.live` has already moved
        // the rows; the other modes move them exactly there. Committed
        // through the session for the same reason the drag is tracked through
        // it — and it is the same shape as `performDrop`, deliberately.
        if session?.performReorderDrop() ?? handler.dropReorder(atContentY: contentY()) {
            focusManager?.focus(id: focusID)
            return true
        }
        return false
    }
}
