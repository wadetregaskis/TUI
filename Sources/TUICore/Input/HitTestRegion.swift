//  🖥️ TUI — A Terminal UI framework for Swift
//  HitTestRegion.swift
//
//  Created by LAYERED.work
//  License: MIT

// MARK: - Hit-Test Region

// Not public. Could be public, with a public way to register a handler, if a view that draws its own cells
// needs several click targets inside one drawing.
/// A rectangular screen region that wants to receive mouse events.
///
/// Hit-test regions ride alongside `FrameBuffer/overlays` and follow
/// the exact same compositing dance: every combining operation
/// (``FrameBuffer/appendVertically(_:spacing:)``,
/// ``FrameBuffer/appendHorizontally(_:spacing:)``,
/// ``FrameBuffer/composited(with:at:)``, …) shifts the region's offset
/// by the same amount it shifts the buffer's lines.
///
/// By the time a buffer reaches the root the regions' ``offsetX`` /
/// ``offsetY`` are in absolute screen coordinates, so the
/// `MouseEventDispatcher` can hit-test the incoming mouse position
/// against them without any extra plumbing.
///
/// The dispatcher resolves overlapping regions in registration order:
/// the most recently emitted region wins. Container views naturally
/// emit their own region before their children's because the modifier
/// chain is evaluated outside-in, so a click that lands inside both a
/// child and its container is routed to the child first — same dispatch
/// semantics as a click in SwiftUI / AppKit.
@usableFromInline
package struct HitTestRegion: Sendable, Equatable {
    /// The column offset of the region's top-left corner, relative to
    /// the top-left of the carrying buffer.
    @usableFromInline package var offsetX: Int

    /// The row offset of the region's top-left corner, relative to the
    /// top-left of the carrying buffer.
    @usableFromInline package var offsetY: Int

    /// The region's width in terminal cells.
    @usableFromInline package let width: Int

    /// The region's height in terminal rows.
    @usableFromInline package let height: Int

    /// A token used to look up the registered handler on the
    /// `MouseEventDispatcher`. The dispatcher stores closures keyed by
    /// this id so the buffer can carry plain-value-type metadata and
    /// the dispatcher owns the closure lifetimes.
    @usableFromInline package let handlerID: HandlerID

    /// The persistent focus identifier of the focusable view that
    /// emitted this region, when applicable.
    ///
    /// Optional and `nil` for non-focusable regions (a List's
    /// container-wide click region, a ScrollView's wheel region,
    /// `.onMouseEvent` modifiers, etc.). When set, ScrollView
    /// (and any other consumer that wants to know "where in the
    /// content does focus live?") can scan the carrying
    /// buffer's regions for one whose `focusID` matches
    /// `FocusManager.focusedID` and read its bounds directly,
    /// without any side-channel mapping.
    @usableFromInline package var focusID: String? { handlerID.isWrittenCutText ? nil : name }

    /// What the region is named by: the ``focusID``, or, for the region of a
    /// text that was cut to fit, the whole of the text (``cutText``). One
    /// field for both, as no region has the two, and a frame carries
    /// thousands of regions.
    @usableFromInline let name: String?

    /// Rows of chrome an ANCESTOR drew immediately above this region — a
    /// border rule, typically — that belong to the control for the purpose of
    /// revealing it.
    ///
    /// Purely geometric, and read by ``FrameBuffer/revealTarget(focusID:wholeControl:)``
    /// alone: hit-testing ignores it, so a border stays inert to clicks while a
    /// reveal can still bring it on screen. A control that draws its own border
    /// has no need of this; it exists because `.border()` and friends wrap a
    /// child in a container that SHIFTS the child's regions without growing
    /// them, leaving the rule one row outside everything the reveal can see.
    @usableFromInline package var revealOutsetTop: Int = 0

    /// Rows of ancestor-drawn chrome immediately below this region. See
    /// ``revealOutsetTop``.
    @usableFromInline package var revealOutsetBottom: Int = 0

    /// Rows clipped off this region's top by an ancestor's viewport — a
    /// `ScrollView` the region has been scrolled up inside of.
    ///
    /// Hit-testing wants the CLIPPED rectangle: a control half-scrolled off the
    /// top must not be clickable on the rows it no longer occupies. But a
    /// coordinate space begins where the region begins, clipped or not, and one
    /// field cannot be both. So ``offsetY`` stays the clipped top — every
    /// existing consumer keeps the rectangle it expects — and this records how
    /// far above it the region really starts.
    ///
    /// Read through ``localOriginY``, which is what turns an absolute point
    /// into a region-local one. Without it a drop destination that wraps a
    /// scrolled page reported points short by the scroll offset, and anything
    /// drawn at them landed that far up the screen.
    @usableFromInline package var topClip: Int = 0

    /// Columns clipped off this region's left edge by an ancestor's viewport —
    /// a horizontal `ScrollView` the region has been scrolled left inside of.
    /// The X half of ``topClip``, with the same one-field-cannot-be-both
    /// reasoning: ``offsetX`` stays the clipped left edge, this records how
    /// far left of it the region really starts, and ``localOriginX`` is what
    /// turns an absolute column into a region-local one.
    @usableFromInline package var leftClip: Int = 0

    /// The absolute screen row this region's local coordinate space starts at:
    /// its (possibly clipped) top, moved back up past whatever an ancestor
    /// viewport cut away.
    ///
    /// Every conversion of an absolute point into a region-local one — which is
    /// the form handlers are given — measures from here, because a control's
    /// rows are numbered from the control, not from the fold it happens to be
    /// scrolled under. Asking instead *where on screen the region is* — hit
    /// testing (``contains(x:y:)``), edge proximity, overlap — wants the clipped
    /// rectangle, so those keep reading ``offsetY`` directly.
    ///
    /// The two coincide for everything an ancestor viewport has not clipped,
    /// which is why mixing them up stays invisible until something is scrolled:
    /// a Table on a scrolled page reported clicks one row too high per clipped
    /// row, so a click on row 20 selected row 15.
    @usableFromInline package var localOriginY: Int { offsetY - topClip }

    /// The absolute screen column this region's local coordinate space starts
    /// at. See ``localOriginY`` — same distinction, other axis.
    @usableFromInline package var localOriginX: Int { offsetX - leftClip }

    /// Creates a hit-test region.
    @usableFromInline
    package init(
        offsetX: Int,
        offsetY: Int,
        width: Int,
        height: Int,
        handlerID: HandlerID,
        focusID: String? = nil
    ) {
        self.offsetX = offsetX
        self.offsetY = offsetY
        self.width = width
        self.height = height
        self.handlerID = handlerID
        name = focusID
    }

    /// Whether the region contains the given absolute screen position.
    @usableFromInline
    package func contains(x: Int, y: Int) -> Bool {
        x >= offsetX && x < offsetX + width && y >= offsetY && y < offsetY + height
    }

    /// This region moved by `dx` × `dy`, with everything else — the accumulated
    /// clips, the reveal outsets, the identity — carried.
    ///
    /// A translation is not a clip and records nothing: ``topClip`` and
    /// ``leftClip`` say how much of the region was CUT AWAY, and moving a
    /// rectangle cuts nothing. That is also what makes translate-then-clip
    /// equal clip-then-translate for those two numbers, which is what lets a
    /// container that does both spell it as two steps — see
    /// ``clipped(toColumns:rows:)``.
    @usableFromInline
    package func shifted(byX dx: Int, y dy: Int) -> Self {
        guard dx != 0 || dy != 0 else { return self }
        var moved = self
        moved.offsetX += dx
        moved.offsetY += dy
        return moved
    }

    /// The part of this region inside `columns` × `rows`, or `nil` when none
    /// of it is.
    ///
    /// The trim a CLIPPING CONTAINER performs, which is why it accumulates
    /// ``topClip`` / ``leftClip`` rather than merely moving the rectangle:
    /// hit-testing wants the visible rectangle, but a handler is handed points
    /// measured from where the region really BEGINS, and a region trimmed
    /// without recording what was cut reports every point short by exactly
    /// that much.
    ///
    /// The ranges are in the carrying buffer's own coordinates and nothing is
    /// re-based, so a caller clipping to a box that does not start at the
    /// origin passes that box's ranges and shifts afterwards.
    ///
    /// - Parameters:
    ///   - columns: The surviving column range.
    ///   - rows: The surviving row range.
    /// - Returns: The trimmed region, `self` when it was already inside, or
    ///   `nil` when nothing of it survives.
    @usableFromInline
    package func clipped(toColumns columns: Range<Int>, rows: Range<Int>) -> Self? {
        // A geometry marker is a POINT, not an area: it says where a view
        // begins, and a view scrolled half out of a viewport, or wholly out of
        // it, still begins where it began. There is no area to trim and nothing
        // to click, so it rides through every clip unchanged, its offsets
        // carrying the UNCLIPPED origin — which is the one number an owner
        // reading it wants (see ``isGeometryMarker``).
        if handlerID.isGeometryMarker { return self }
        let left = Swift.max(offsetX, columns.lowerBound)
        let right = Swift.min(offsetX + width, columns.upperBound)
        let top = Swift.max(offsetY, rows.lowerBound)
        let bottom = Swift.min(offsetY + height, rows.upperBound)
        guard right > left, bottom > top else { return nil }
        guard left != offsetX || top != offsetY || right != offsetX + width
            || bottom != offsetY + height
        else { return self }
        var trimmed = Self(
            offsetX: left, offsetY: top, width: right - left, height: bottom - top,
            handlerID: handlerID, focusID: name)
        trimmed.revealOutsetTop = revealOutsetTop
        trimmed.revealOutsetBottom = revealOutsetBottom
        trimmed.topClip = topClip + (top - offsetY)
        trimmed.leftClip = leftClip + (left - offsetX)
        return trimmed
    }
}

extension HitTestRegion {
    /// A stable id paired with a closure on the `MouseEventDispatcher`.
    ///
    /// The id names a CONTROL, and keeps naming it for as long as that control
    /// keeps rendering: the dispatcher interns one per registering view and
    /// hands the same one back on later frames, so an id held across a frame —
    /// a drop target's, a drag zone's — still resolves to the control it was
    /// taken from. The dispatcher's table of *closures* is a different matter,
    /// rebuilt from scratch on every walk of the scene, so an id whose control
    /// has stopped rendering resolves to nothing; ids are never re-used, so it
    /// can never come to mean some other control. `Sendable` and `Hashable`, so
    /// regions can be diffed cheaply.
    @usableFromInline
    package struct HandlerID: Sendable, Hashable {
        /// The raw token value.
        @usableFromInline package let raw: UInt64

        /// Creates a handler id wrapping a raw token.
        @usableFromInline
        package init(_ raw: UInt64) {
            self.raw = raw
        }

        /// The bit that makes an id a geometry marker's rather than a
        /// handler's: the top one, which the handler mint, counting up from
        /// zero, never reaches.
        @usableFromInline package static let geometryMarkerBit: UInt64 = 1 << 63

        /// Whether this id names a geometry marker rather than a handler — see
        /// ``HitTestRegion/geometryMarker(_:)``.
        @inlinable
        package var isGeometryMarker: Bool { raw & Self.geometryMarkerBit != 0 }

        /// The id of a bordered container's interior, filed as a selection
        /// scope by the region alone: the mouse dispatcher reads this id as
        /// the scope, so the box registers no handler and journals nothing
        /// for a memo to replay — a memoised box's interior costs nothing a
        /// frame beyond the region it carries. One below the geometry bit,
        /// which the handler mint, counting up from zero, never reaches
        /// either. It names no handler: a press offered to it is declined,
        /// and hover and the pointer's shape see through it.
        @usableFromInline package static let selectionInterior = Self(geometryMarkerBit - 1)

        /// The id of a `Text`'s frame: the cells it draws, filed by the
        /// region alone, as ``selectionInterior`` files a box's interior, for
        /// a screen selection that crosses it, whose highlight keeps to the
        /// text frames it crosses rather than the padding between them
        /// (`ScreenSelection`). Two below the geometry bit. It names no
        /// handler and is no target: the mouse dispatcher never offers it an
        /// event, and hover and the pointer's shape see through it.
        ///
        /// An ordinary region otherwise, NOT a geometry marker: it is the
        /// cells the text draws, so a clip trims it and drops it once nothing
        /// of it is left, and it travels with the cells where they are drawn
        /// away from their slot (`.offset`, a transition's overshoot), where
        /// a marker stays behind.
        package static let textFrame = Self(geometryMarkerBit - 2)

        /// The id of cells drawn by a view that takes no clicks
        /// (`.allowsHitTesting(false)`), filed by the region alone: a layer
        /// composited over a control absorbs its clicks only where it draws
        /// something that is hit-testable, so these cells are not counted
        /// (`FrameBuffer.clickShields(under:at:)`). Three below the geometry
        /// bit. It names no handler and is no target.
        package static let clickPassage = Self(geometryMarkerBit - 3)

        /// The id of a header row a split view's divider above it can be
        /// (`FrameBuffer.markDividerEdge(_:)`), filed by the region alone:
        /// the row's cells. Four below the geometry bit. It names no handler
        /// and is no target.
        package static let headerRowMark = Self(geometryMarkerBit - 4)

        /// The id of a box's left or right edge, which a split view's divider
        /// beside it can be (`FrameBuffer.markDividerEdge(_:)`), filed by the
        /// region alone: the column of cells the box draws that edge in. Five
        /// below the geometry bit. It names no handler and is no target.
        ///
        /// A mark for each edge, not one for the whole box, so a clip that cuts
        /// an edge away takes its mark with it: a box wider than its place,
        /// cut off at its right, leaves no mark along the place's right edge,
        /// where a whole box's mark, trimmed to the place, still reached it.
        package static let boxColumnMark = Self(geometryMarkerBit - 5)

        /// The id of a box's top or bottom edge, which a split view's divider
        /// above or below it can be: the row of cells the box draws that edge
        /// in, as ``boxColumnMark`` files a left or right edge. Six below the
        /// geometry bit. It names no handler and is no target.
        package static let boxRowMark = Self(geometryMarkerBit - 6)

        /// The id of a surface presented over the page, a sheet or an alert,
        /// filed by the region alone: the cells it covers, before anything its
        /// content files, so that what a screen selection reads there is the
        /// surface's. Seven below the geometry bit. It names no handler and is
        /// no target.
        package static let presentedSurface = Self(geometryMarkerBit - 7)

        /// The id of a notification's message, or of the views it draws in its
        /// place, filed by the region alone: the cells a screen selection made
        /// on the notification keeps to, clear of its glyph, its buttons and
        /// its border. Eight below the geometry bit. It names no handler and is
        /// no target.
        package static let notificationText = Self(geometryMarkerBit - 8)

        /// The bit that makes an id a click shield's (``clickShield(over:)``):
        /// one the handler mint, counting up from zero, never reaches, and
        /// below the ids above, which all have the bit beneath the geometry
        /// bit set.
        package static let clickShieldBit: UInt64 = 1 << 61

        // Owner ruling O-10 (a), 2026-11-21: a click on a later layer over a
        // control is not the control's.
        /// The id of a click shield over the control `shielded` names: cells
        /// where a later layer is drawn over that control, so a click there is
        /// not the control's. Hover, the
        /// wheel, a drop and the keyboard still reach it.
        package static func clickShield(over shielded: Self) -> Self {
            Self(shielded.raw | clickShieldBit)
        }

        /// Whether this id names a click shield (``clickShield(over:)``).
        package var isClickShield: Bool { raw & ~(Self.clickShieldBit - 1) == Self.clickShieldBit }

        /// The control a click shield's id shields (``clickShield(over:)``).
        package var shieldedHandler: Self { Self(raw & ~Self.clickShieldBit) }
    }
}

extension HitTestRegion {
    /// Whether this region is a `Text`'s frame (``HandlerID/textFrame``)
    /// rather than a hit-test target.
    package var isTextFrame: Bool { handlerID == .textFrame }

    /// Whether this region is a click shield (``HandlerID/clickShield(over:)``)
    /// rather than a hit-test target.
    package var isClickShield: Bool { handlerID.isClickShield }

    /// Whether this region files cells that take no clicks
    /// (``HandlerID/clickPassage``) rather than a hit-test target.
    package var isClickPassage: Bool { handlerID == .clickPassage }

    /// Whether this region marks what a split view's divider can be drawn as
    /// (``HandlerID/headerRowMark``, ``HandlerID/boxColumnMark``,
    /// ``HandlerID/boxRowMark``) rather than a hit-test target.
    package var isDividerEdgeMark: Bool {
        handlerID == .headerRowMark || handlerID == .boxColumnMark || handlerID == .boxRowMark
    }

    /// Whether this region names no handler at all — a geometry marker, a
    /// text's frame, a click shield, a click passage, a divider's edge mark, a
    /// presented surface's cells or a notification's text — so the mouse
    /// dispatcher offers it no event.
    package var namesNoHandler: Bool {
        isGeometryMarker || isTextFrame || isClickShield || isClickPassage || isDividerEdgeMark
            || isCutText || handlerID == .presentedSurface || handlerID == .notificationText
    }

    /// Whether this region is a control's, one a click can land on: a region
    /// naming a handler, other than a bordered box's interior
    /// (``HandlerID/selectionInterior``), which declines every press.
    package var takesClicks: Bool { !namesNoHandler && handlerID != .selectionInterior }
}

// MARK: - Geometry Markers

extension HitTestRegion {
    /// A geometry marker: a point at the top-left of the buffer it is put in,
    /// carried up to the views that need to know where that buffer ended up.
    ///
    /// TUI renders bottom-up — a container renders a child into a buffer and
    /// only then places it — so a view does not know where it sits while it is
    /// being drawn. The views that need that answer (a `GeometryReader` asking
    /// for a named coordinate space, an anchor, a view watching its scroll
    /// visibility) stamp one of these into their buffer instead, and the view
    /// that owns the question — the named space, the scroll view, the scene
    /// root — reads it back out of what it drew, in its own coordinates.
    ///
    /// Carried as a hit-test region because regions already ride every
    /// combining operation, every clip and every shift, by construction, and
    /// keep the unclipped origin through a scroll view. What makes it a marker
    /// rather than a target:
    ///
    /// - its id carries ``HandlerID/geometryMarkerBit``, from a mint of its own,
    ///   so it never names a handler;
    /// - it has no AREA. Zero cells wide and tall, it can never contain a
    ///   point, so no click, hover or drop ever lands on it, and a click on its
    ///   cell reaches whatever is drawn there;
    /// - a clip keeps it whole (``clipped(toColumns:rows:)``): a point outside
    ///   the box is still where the view begins.
    ///
    /// A buffer with no such view carries no marker, so nothing here costs a
    /// tree that does not ask.
    ///
    /// - Parameter id: The marker's id, minted with the geometry bit.
    /// - Returns: A zero-area region at the carrying buffer's origin.
    @usableFromInline
    package static func geometryMarker(_ id: HandlerID) -> Self {
        Self(offsetX: 0, offsetY: 0, width: 0, height: 0, handlerID: id)
    }

    /// Whether this region is a geometry marker (``geometryMarker(_:)``)
    /// rather than a hit-test target.
    @inlinable
    package var isGeometryMarker: Bool { handlerID.isGeometryMarker }
}
