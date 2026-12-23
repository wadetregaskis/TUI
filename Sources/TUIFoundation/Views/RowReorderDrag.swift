//  🖥️ TUI — A Terminal UI framework for Swift
//  RowReorderDrag.swift
//
//  The vocabulary a drag-to-reorder gesture needs outside the state machine in
//  `ItemListHandler+Reorder`: the gesture's own state and the protocol
//  `DragAndDropSession` resolves it through (the two small types it carries are
//  in `RowReorderPayload.swift`). `List` and `Table` both run that machine, so
//  these live here rather than privately in either one.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

/// One in-flight row-reorder drag: which rows are in hand, and where they are.
///
/// Deliberately not nested inside `ItemListHandler`, which is generic over its
/// selection value: this is the state ``DragAndDropSession`` hands from the
/// control that started a gesture to the one that finishes it, and nothing in
/// it — offsets and lines — needs that parameter.
package struct RowReorder: Equatable {
    /// The data offset of the row picked up on press.
    package var grabbedOffset: Int
    /// Where that row sits *now*. Only ``RowReorderFeedback/live`` moves it
    /// mid-drag; the other modes leave the data alone until the drop, so
    /// this stays equal to ``grabbedOffset`` throughout.
    package var currentOffset: Int
    /// Whether the cursor has actually moved since the press — a plain
    /// press/release with no motion is a click (selection), not a reorder.
    package var active: Bool

    /// Where the row would land if released now, or `nil` when the cursor is
    /// off the rows entirely. `.dimmed` and `.cursor` show this slot — as a
    /// copy of the row and as a gap respectively — and `nil` is what makes a
    /// drag off the list read as "release here and nothing moves".
    package var targetOffset: Int?

    /// Every row in hand, by data offset — the whole selection when the
    /// grabbed row was part of one, otherwise just that row.
    ///
    /// Disjoint sets are allowed and stay disjoint until the drop: rows 2,
    /// 4 and 5 travel as three rows and land as one block. Consolidating
    /// earlier would be a data change the user has not asked for yet, and
    /// could not be undone by a cancel (one `onMove` cannot scatter a block
    /// back to disjoint places).
    package var held: IndexSet

    /// Where `grabbedOffset` sits within ``held``, so the row the pointer
    /// took hold of stays the one it is holding after the drop.
    ///
    /// Stored, not derived: a `.live` block move rewrites `held` at every
    /// step, and re-deriving the rank against a `grabbedOffset` that now
    /// names a different row would drift.
    package let primaryRank: Int

    /// The slot, numbered with the rows in hand taken out, that puts the row
    /// picked up back at ``grabbedOffset``: where a cancelled live move
    /// returns the block. The rows in hand that were above the grabbed one
    /// come before it in the block, so it is that many places above the
    /// grabbed row's own.
    package var homeSlot: Int { grabbedOffset - primaryRank }

    package init(grabbedOffset: Int, held: IndexSet, active: Bool) {
        let held = held.isEmpty ? IndexSet(integer: grabbedOffset) : held
        self.grabbedOffset = grabbedOffset
        self.currentOffset = grabbedOffset
        self.held = held
        self.active = active
        self.primaryRank =
            held.contains(grabbedOffset) ? held.count(where: { $0 < grabbedOffset }) : 0
    }

    /// This move with its rows numbered again, where the rows changed under
    /// it and the rows in hand were found at other offsets: the same gesture,
    /// as far along as it was.
    ///
    /// - Parameters:
    ///   - held: The rows in hand, where they are now.
    ///   - primaryRank: Where the row picked up sits among them now.
    ///   - grabbedOffset: Where the place the rows came from is now.
    ///   - currentOffset: Where the row picked up is now.
    ///   - targetOffset: The landing slot, numbered among the rows as they are.
    package func renumbered(
        held: IndexSet, primaryRank: Int, grabbedOffset: Int, currentOffset: Int, targetOffset: Int?
    ) -> Self {
        Self(
            grabbedOffset: grabbedOffset, currentOffset: currentOffset, active: active, targetOffset: targetOffset,
            held: held, primaryRank: primaryRank)
    }

    private init(
        grabbedOffset: Int, currentOffset: Int, active: Bool, targetOffset: Int?, held: IndexSet, primaryRank: Int
    ) {
        self.grabbedOffset = grabbedOffset
        self.currentOffset = currentOffset
        self.active = active
        self.targetOffset = targetOffset
        self.held = held
        self.primaryRank = primaryRank
    }
}

/// A control that can hold a row reorder — ``List`` and ``Table``, through
/// `ItemListHandler`.
///
/// Non-generic deliberately, on the same terms as `ScrollableOffsetState`:
/// ``DragAndDropSession`` resolves a gesture against whichever control is on
/// screen at the moment of the event, and `ItemListHandler` is generic over its
/// selection value. Everything asked here is about rows — offsets and lines —
/// so none of it needs that parameter.
package protocol RowReorderHosting: AnyObject {
    /// The gesture in flight, or `nil`.
    var reorder: RowReorder? { get }

    /// Whether the gesture was started from the keyboard rather than the mouse.
    var isKeyboardMove: Bool { get }

    /// Whether a release has already been answered by a cancel, so the release
    /// that follows is the tail of a cancelled gesture rather than a click.
    var reorderCancelled: Bool { get }

    // The three are written through the methods below, not settable
    // requirements: a settable requirement of a protocol other modules see
    // hands each conformer's stored property to callers the optimiser cannot
    // see, which keeps a run-time exclusivity check on every access to it
    // (CONTRIBUTING.md, "Crossing a module boundary").

    /// Takes over `reorder`, the gesture in flight, from the control that
    /// started it: a reorder outlives that control; see
    /// ``DragAndDropSession/registerReorderHost(_:)``.
    func adoptReorder(_ reorder: RowReorder, isKeyboardMove: Bool)

    /// Lets go of the gesture in flight: another control has taken it over.
    func relinquishReorder()

    /// Sets ``reorderCancelled``.
    func noteReorderCancelled(_ cancelled: Bool)

    /// Whether a gesture has actually become a reorder (the pointer moved).
    var isReordering: Bool { get }

    /// The rows drawn at the cursor rather than in place, by data offset.
    var reorderFloatingRows: [Int] { get }

    /// The held rows that sat above the one the pointer took hold of.
    var reorderHeldRowsAboveGrab: [Int] { get }

    /// `contentY` if it is a line of this control's ROW space, `nil` when the
    /// cursor is somewhere no row can be — see the implementation.
    func rowSpaceContentY(_ contentY: Int) -> Int?

    /// Tracks the drag to a position in this control's content-line space.
    func dragReorder(toContentY contentY: Int?)

    /// Commits the drop, reporting whether this gesture was a reorder at all.
    @discardableResult
    func dropReorder(atContentY contentY: Int?) -> Bool

    /// Whether a release at `contentY` would put the rows anywhere.
    func reorderLandsNowhere(atContentY contentY: Int?) -> Bool

    /// Whether a release OFF the rows commits the reorder rather than
    /// abandoning it — see ``RowReorderFeedback``.
    var commitsReorderReleasedOutside: Bool { get }

    /// Drops the gesture without moving anything.
    func cancelReorder()
}

// MARK: - Both halves of "is the cursor on a row?"

extension RowReorderHosting {

    // The two call sites disagreed until `c9ae127f`.
    /// The row-space content line a cursor sits on, or `nil` when it is off the
    /// rows in EITHER axis: outside the columns they occupy, or outside the
    /// lines.
    ///
    /// `x` and `y` are in the control's own region space, wherever the caller
    /// localised them from — the session subtracts a hit rect's
    /// ``HitTestRegion/localOriginX``/``HitTestRegion/localOriginY`` from an
    /// absolute cursor, while a captured mouse closure is handed localised
    /// coordinates already. What must not differ is the two questions asked of
    /// them, and this exists because they did: three call sites asked the same
    /// pair — `_ListCore`'s `dragContentY`, `Table`'s, and
    /// ``DragAndDropSession/contentY(in:)`` — and the third one measured its
    /// horizontal half from the CLIPPED origin, so the leftmost visible column
    /// of a horizontally scrolled list read as "off the rows" on the session
    /// path and "on them" on the view path.
    ///
    /// Both bounds matter, and the vertical one is the subtle one: a `contentY`
    /// off the rows still names a LINE, so a consumer that merely fails to find
    /// a band there reads "somewhere I can't resolve" rather than "not on this
    /// control", and auto-scroll's retarget clamps it onto the nearest row. That
    /// is why the answer is an `Optional` rather than a clamped line, and why the
    /// two questions travel together.
    ///
    /// - Parameters:
    ///   - x: The cursor's column, in the control's region space.
    ///   - y: The cursor's line, in the control's region space.
    ///   - contentColumns: The columns within the region that are rows rather
    ///     than chrome. Only the caller knows these.
    ///   - topInset: Lines of chrome between the region's top and the first row
    ///     line — a border, a title, a `Table`'s column header and scroll
    ///     indicator.
    package func rowSpaceContentY(
        x: Int, y: Int, contentColumns: Range<Int>, topInset: Int
    ) -> Int? {
        guard contentColumns.contains(x) else { return nil }
        return rowSpaceContentY(y - topInset)
    }
}
