//  🖥️ TUI — A Terminal UI framework for Swift
//  WindowedRowFade.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

// The default transition for the rows of a container that windows them — a
// lazy stack, a `List`, a `Table` — which draws only the rows its window
// shows, so the eager stacks' memory of every child (`ChildFade`,
// `PlacementStore`) does not carry over: a record of every row would see each
// scroll as a change of every placement, and a window can draw rows it has
// never drawn without the change having put any of them in.
//
// So the record is of the rows the window DREW last frame, and whether a row
// was among the container's rows then is asked of the container's data as it
// was, kept from that frame (`isRow`): a row drawn now that was not drawn then
// is an arrival only if it was not a row at all, so a row the window reaches by
// scrolling, or because the rows above it went, is placed directly. A row
// drawn then and not now has left only if it is no longer a row; with a
// transition of its own it plays its removal where it was.
//
// A row drawn on both frames that the change moved glides from where it was to
// where it is now, as an eager stack's child does (`ChildGlide`; owner ruling
// WINDOWED-GLIDE b, 2026-12-06, after decisions B-FB16-2 and B-FB16-5 had left
// the windowed containers moving their rows at once) — where the container
// draws its rows as pictures through ``drawn(_:_:x:y:laidAtX:)``, as a lazy
// stack does, or as lines, as a `List` and a `Table` do (``lineGlides(of:)``,
// which keeps each glide as how far the row is drawn off its place, since such a
// container knows its rows' places only on screen). Each place is kept in the
// container's own coordinates — the window's origin plus the row's place in it
// — so a scroll, which moves the window and not the rows, moves no row, and a
// scroll is never animated (deviations R1). Nor does a row move that only kept
// its place on screen while the window moved under it: the top-row hold moves
// the window by the lines the content above it gained or lost
// (`StackTopRowHold.swift`), and a row's old place is taken as moved with it
// (`windowShift`). A row the window did not draw last frame, which the change
// brought on screen from past an edge of it, glides in from there, as
// SwiftUI's do: it moved as the rows drawn on both frames beside it did, so
// its glide starts where theirs moved it from, past the edge (LAZY-1206 C,
// `survivorShift`). Where none of them moved, nor does it: a row scrolled in,
// or brought in by a change above the window that the top-row hold kept the
// rows on screen still for, is placed directly. A gliding row's slot is left
// blank where the container lays it out, and its picture drawn where its
// glide has got to, over the rows (``finish(drawingOver:shiftedUpBy:isRow:)``).
//
// A removal is drawn where the row was, only where it paints, and the rows
// below glide up over it, as the eager stacks draw it beneath its siblings
// while they glide into its room. With the glides held still (Reduce Motion) or
// nothing animating, the row below has taken that room on the frame of the
// change, and the removal is drawn over it: only the cells it paints, so the
// row below shows wherever the removal is blank.
//
// A settled frame — nothing animating, nothing fading, nothing leaving —
// appends each drawn row's identity to an array and keeps it with the data's
// membership test: no set is built and no store is asked.

/// The owner a windowed row's presence is keyed by in the ``AnimationStore``.
private enum WindowedRowPresence {}

/// The owner a windowed row's glide is keyed by in the ``AnimationStore``.
private enum WindowedRowGlide {}

/// A row a container that windows its rows drew, as its record keeps it.
package struct WindowedRow {
    /// The identity the row rendered at.
    package let identity: ViewIdentity
    /// Its `ForEach` key, where it has one: how a container whose rows are
    /// built on demand finds it among its data without building a row.
    package let key: String?
    /// The type of the view it drew, for a removal of its own; `nil` where
    /// the container plays none.
    package let type: Any.Type?
    /// Where it is among the container's rows on the frame that drew it, where
    /// the container knows: the first place a membership test looks for its
    /// key (``isKeyed(amongCount:keyAt:)``).
    package let ordinal: Int?

    package init(identity: ViewIdentity, key: String?, type: Any.Type?, ordinal: Int? = nil) {
        self.identity = identity
        self.key = key
        self.type = type
        self.ordinal = ordinal
    }

    /// A stack's child, under the stack at `parent`, at `ordinal` among the
    /// stack's children where the stack knows it.
    @MainActor
    package init(_ child: ChildView, under parent: ViewIdentity, ordinal: Int? = nil) {
        self.init(
            identity: child.identityStep.identity(under: parent), key: child.identityChildKey,
            type: child.identityStep.type ?? child.viewType, ordinal: ordinal)
    }

    /// Whether this row's key is among `count` rows whose keys `keyAt` reads:
    /// at the row's ``ordinal`` first, else by a scan from the first row.
    ///
    /// A row a scroll brings into the window — a glide does on every frame —
    /// is where it was in the data, since a scroll changes none, so its own
    /// ordinal answers with one key read. A scan from the first row read a key
    /// for every row above it: a row ten thousand down read ten thousand on
    /// each frame of a glide, and Stress's `glide` took 3.5 ms a frame at
    /// three thousand frames, up from 0.36 ms at three hundred. Only a change
    /// that moved the row, or put it in, scans. The ordinal is only where to
    /// look first, so a key found there is among the rows wherever the row
    /// was: a wrong ordinal costs the scan, never a wrong answer.
    package func isKeyed(amongCount count: Int, keyAt: (Int) -> String?) -> Bool {
        guard let key else { return false }
        if let ordinal, ordinal >= 0, ordinal < count, keyAt(ordinal) == key { return true }
        return (0..<count).contains { keyAt($0) == key }
    }
}

extension WindowedRow {
    /// Whether a row is among `children`, a stack's children under the stack
    /// at `parent`: by its key where it has one, else by its identity. A
    /// scan, asked only of a row an animated change may have put in or taken
    /// out.
    @MainActor
    package static func isAmong(_ children: [ChildView], under parent: ViewIdentity) -> @MainActor (Self) -> Bool {
        { row in
            if let key = row.key { return children.contains { $0.identityChildKey == key } }
            return children.contains { $0.identityStep.identity(under: parent) == row.identity }
        }
    }

    /// Whether a row is among `children`, a stack's children built on demand,
    /// under the stack at `parent`: by its key where it has one, which builds
    /// no row, looked for at the row's ordinal first; else by building each
    /// to compare its identity.
    @MainActor
    package static func isAmong(
        _ children: ChildViewCollection, under parent: ViewIdentity
    ) -> @MainActor (Self) -> Bool {
        if let eager = children.eagerChildViews { return isAmong(eager, under: parent) }
        return { row in
            if row.key != nil { return row.isKeyed(amongCount: children.count, keyAt: children.key(at:)) }
            return (0..<children.count).contains { children[$0].identityStep.identity(under: parent) == row.identity }
        }
    }
}

/// What a container that windows its rows drew of them on its last frame.
package final class WindowedRowRecord {
    /// The rows drawn, in drawing order, and where each was drawn.
    var drawn: [(row: WindowedRow, x: Int, y: Int)] = []
    /// Whether a row was among the container's rows on that frame.
    var isRow: (@MainActor (WindowedRow) -> Bool)?
    /// The rows fading in.
    var arriving: Set<ViewIdentity> = []
    /// The rows that have gone and are playing a removal of their own.
    var leaving: [(identity: ViewIdentity, type: Any.Type, x: Int, y: Int)] = []
    /// The rows gliding to their places. Empty, nearly always.
    var gliding: Set<ViewIdentity> = []

    init() {}
}

/// One frame of a windowing container's rows coming and going: made where the
/// container starts drawing its rows, told of each row it draws
/// (``drawn(_:_:x:y:)``), and finished with the container's membership test
/// (``finish(isRow:)``). `nil` on a measure, and wherever nothing is kept.
@MainActor
package struct WindowedRowFade {
    private let context: RenderContext
    let storage: StateStorage
    /// This container's record, kept for the next frame.
    let record: WindowedRowRecord
    /// Whether ``record`` holds a frame before this one: not on the
    /// container's first, whose rows appear rather than arrive.
    let hasPast: Bool
    private let animation: Animation?
    // Owner decision A-D3M-1: a glide is motion.
    /// The animation a change on this frame moves rows with: the frame's,
    /// unless reduce motion holds still what moves — a glide is motion, where
    /// a fade is not — as an eager stack's glide.
    let glideAnimation: Animation?
    /// The lines the container moved its window down its rows this frame to
    /// keep a row on screen where it was (the top-row hold): a row's place
    /// last frame, moved by these, is where it is on screen still.
    private let windowShift: Int
    let nowNanos: Int64
    var drawn: [(row: WindowedRow, x: Int, y: Int)] = []
    /// Where each row drawn last frame was drawn, made the first time an
    /// animated change asks.
    private var wasPlaced: [ViewIdentity: ChildPlacement]?
    /// The rows drawn on this frame part-way through a glide: each one's
    /// picture, and where its glide has got to.
    private var moving: [(picture: FrameBuffer, x: Int, y: Int)] = []
    /// Whether a glide landed on this frame.
    var landed = false
    /// How many rows drawn as lines are part-way through a glide on this
    /// frame (``lineGlides(of:)``), beside the pictures in ``moving``.
    var linesGliding = 0
    /// How far the last row drawn on both frames moved among the rows on this
    /// frame of an animated change, from its place last frame (moved with the
    /// window) to its place now: what a row brought on screen beside it moved
    /// by too. `nil` until such a row is drawn.
    private var survivorShift: ChildPlacement?
    /// The rows drawn before any row drawn on both frames that may have come
    /// on screen with the change, waiting for one to say how far they moved:
    /// each one's identity, picture, the column it is laid at, and its place.
    private var waitingToEnter: [(identity: ViewIdentity, picture: FrameBuffer, laidX: Int, target: ChildPlacement)] =
        []

    /// - Parameter windowShift: The lines the container moved its window down
    ///   its rows on this frame to hold a row where it is on screen — the
    ///   top-row hold's shift (`StackTopRowHold.swift`) — and `0` where it
    ///   moved it for no such reason or not at all: a row that moved by these
    ///   moved only because the window did, and does not glide.
    package init?(context: RenderContext, windowShift: Int = 0) {
        guard !context.isMeasuring, let storage = context.stateStorage, storage.animations.scrub == nil else {
            return nil
        }
        self.context = context
        self.storage = storage
        let store = storage.placements
        let walk = storage.animations.currentWalk
        if let found = store.record(at: context.identity), let window = found.window,
            !store.appearedEarlierThisPass(found, walk: walk)
        {
            record = window
            hasPast = true
        } else {
            store.remember([], at: context.identity, walk: walk)
            record = WindowedRowRecord()
            store.record(at: context.identity)?.window = record
            hasPast = false
        }
        let frame = context.environment.animationFrame
        nowNanos = frame.nowNanos
        let animation = frame.canAnimate ? context.environment.transaction.effectiveAnimation : nil
        self.animation = animation
        glideAnimation = animation != nil && context.environment.accessibilityReduceMotion ? nil : animation
        self.windowShift = windowShift
        drawn.reserveCapacity(record.drawn.count)
    }

    /// The key the presence of the row at `identity` is kept at.
    private func key(_ identity: ViewIdentity) -> AnimationStore.Key {
        AnimationStore.Key(
            identity: context.identity, owner: ObjectIdentifier(WindowedRowPresence.self), slot: identity.hashValue)
    }

    /// The key the glide of the row at `identity` is kept at.
    func glideKey(_ identity: ViewIdentity) -> AnimationStore.Key {
        AnimationStore.Key(
            identity: context.identity, owner: ObjectIdentifier(WindowedRowGlide.self), slot: identity.hashValue)
    }

    /// `buffer`, which `row` drew at (`x`, `y`) in the container, faded while
    /// it arrives (``presence(of:x:y:drawsSomething:key:)``) — or, while it
    /// glides (``place(of:x:y:)``), a blank of its size, its picture kept to
    /// be drawn where the glide has got to as the frame ends
    /// (``finish(drawingOver:shiftedUpBy:isRow:)``). `laidAtX` is the column
    /// the container lays `buffer` at where that is not the row's own `x`: a
    /// buffer already aligned across the stack's width.
    package mutating func drawn(
        _ buffer: FrameBuffer, _ row: WindowedRow, x: Int, y: Int, laidAtX: Int? = nil
    ) -> FrameBuffer {
        var picture = buffer
        if let presence = presence(of: row, x: x, y: y, drawsSomething: buffer.width > 0 && buffer.height > 0) {
            picture = DefaultTransition.faded(buffer, by: presence)
        }
        let laidX = laidAtX ?? x
        if let place = place(of: row.identity, x: x, y: y) {
            moving.append((picture, laidX + place.x - x, place.y))
        } else if entersWithChange(row.identity, drawsSomething: picture.width > 0 && picture.height > 0) {
            // Came on screen with the change: glides in beside the rows drawn
            // on both frames, once one says how far they moved.
            let target = ChildPlacement(x: x, y: y)
            if let shift = survivorShift {
                guard shift != ChildPlacement(x: 0, y: 0) else { return picture }
                moving.append(enter(row.identity, picture: picture, laidX: laidX, target: target, shift: shift))
            } else {
                waitingToEnter.append((row.identity, picture, laidX, target))
            }
        } else {
            return picture
        }
        return FrameBuffer(emptyWithWidth: picture.width, height: picture.height)
    }

    /// Whether the row at `identity`, which the window did not draw last
    /// frame, may have come on screen with this frame's animated change, past
    /// an edge of the window: drawn, not drawn last frame, not put in by the
    /// change (it fades in where it is), and not already gliding.
    private mutating func entersWithChange(_ identity: ViewIdentity, drawsSomething: Bool) -> Bool {
        guard hasPast, glideAnimation != nil, drawsSomething, placeDrawnLastFrame(of: identity) == nil else {
            return false
        }
        return !record.arriving.contains(identity) && !record.gliding.contains(identity)
    }

    /// `picture`, of the row at `identity` placed at `target` and laid at
    /// `laidX`, where it is drawn on this frame: gliding in from `target` less
    /// `shift`, how far the rows beside it moved, which is where it was, past
    /// the window's edge; or at `target`, where they did not move.
    private mutating func enter(
        _ identity: ViewIdentity, picture: FrameBuffer, laidX: Int, target: ChildPlacement, shift: ChildPlacement
    ) -> (picture: FrameBuffer, x: Int, y: Int) {
        guard shift != ChildPlacement(x: 0, y: 0) else { return (picture, laidX, target.y) }
        let from = ChildPlacement(x: target.x - shift.x, y: target.y - shift.y)
        storage.animations.restart(glideKey(identity), at: from.animatable, nowNanos: nowNanos)
        record.gliding.insert(identity)
        let place = gliding(identity, to: target) ?? target
        return (picture, laidX + place.x - target.x, place.y)
    }

    /// Notes how far a row drawn on both frames moved, from `from` to
    /// `target`, and lets the rows waiting before it glide in by as much.
    private mutating func noteSurvivor(from: ChildPlacement, to target: ChildPlacement) {
        let shift = ChildPlacement(x: target.x - from.x, y: target.y - from.y)
        survivorShift = shift
        guard !waitingToEnter.isEmpty else { return }
        for row in waitingToEnter {
            moving.append(enter(row.identity, picture: row.picture, laidX: row.laidX, target: row.target, shift: shift))
        }
        waitingToEnter.removeAll()
    }

    /// Where the row at `identity`, which the container places at (`x`, `y`)
    /// on this frame, is drawn while it glides there, or `nil` where it is
    /// drawn at that place: at rest, and for a row the window did not draw
    /// last frame, which has no place to glide from.
    ///
    /// A glide starts on the frame of a change under an animation, from where
    /// the row was drawn last frame moved by the window's own shift
    /// (``init(context:windowShift:)``), and runs as an eager stack's child's
    /// does: its placement an animated value in the ``AnimationStore``, so it
    /// is interrupted, merged and waited on by a `withAnimation` completion as
    /// every other is, and held still by reduce motion.
    package mutating func place(of identity: ViewIdentity, x: Int, y: Int) -> ChildPlacement? {
        guard hasPast else { return nil }
        let target = ChildPlacement(x: x, y: y)
        if !record.gliding.isEmpty, record.gliding.contains(identity) {
            return gliding(identity, to: target)
        }
        guard glideAnimation != nil, var from = placeDrawnLastFrame(of: identity) else { return nil }
        from.y += windowShift
        noteSurvivor(from: from, to: target)
        guard from != target else { return nil }
        storage.animations.restart(glideKey(identity), at: from.animatable, nowNanos: nowNanos)
        record.gliding.insert(identity)
        return gliding(identity, to: target)
    }

    /// Where the row at `identity` was drawn last frame, or `nil` where it was
    /// not drawn: asked only on the frame of an animated change, which makes
    /// the table the first time it asks.
    mutating func placeDrawnLastFrame(of identity: ViewIdentity) -> ChildPlacement? {
        if wasPlaced == nil {
            var placed: [ViewIdentity: ChildPlacement] = [:]
            placed.reserveCapacity(record.drawn.count)
            for old in record.drawn where placed[old.row.identity] == nil {
                placed[old.row.identity] = ChildPlacement(x: old.x, y: old.y)
            }
            wasPlaced = placed
        }
        return wasPlaced?[identity]
    }

    /// Where the glide of the row at `identity` to `target` has got to, or
    /// `nil` once it has landed.
    mutating func gliding(_ identity: ViewIdentity, to target: ChildPlacement) -> ChildPlacement? {
        let key = glideKey(identity)
        let animations = storage.animations
        let value = animations.value(
            for: key, target: target.animatable, animation: glideAnimation, nowNanos: nowNanos, isMeasuring: false)
        guard animations.isAnimating(at: key, nowNanos: nowNanos) else {
            record.gliding.remove(identity)
            landed = true
            return nil
        }
        let place = ChildPlacement(value)
        return place == target ? nil : place
    }

    /// How present `row`, drawn at (`x`, `y`) in the container, is drawn:
    /// `nil` at rest, less than `1` while it arrives — the change put it in,
    /// under an animation, and nothing else brings it in. For a container that
    /// draws its rows as lines rather than buffers (`Table`), which fades the
    /// row's lines by it itself. `key` is the row's key where `row` was made
    /// without one because reading it costs something (a `List`'s tagged row
    /// builds itself to say), asked only of a row an animated change may have
    /// put in.
    package mutating func presence(
        of row: WindowedRow, x: Int, y: Int, drawsSomething: Bool, key rowKey: @autoclosure () -> String? = nil
    ) -> Double? {
        drawn.append((row, x, y))
        guard hasPast else { return nil }
        let identity = row.identity
        if !record.arriving.isEmpty, record.arriving.contains(identity) {
            return arrival(at: identity)
        }
        guard let animation, drawsSomething, let wasRow = record.isRow else { return nil }
        guard placeDrawnLastFrame(of: identity) == nil,
            !wasRow(
                row.key == nil
                    ? WindowedRow(identity: identity, key: rowKey(), type: row.type, ordinal: row.ordinal) : row),
            // A transition of its own, declared at its address as it drew.
            !storage.departures.isPresent(at: identity)
        else { return nil }
        let key = key(identity)
        storage.animations.restart(key, at: 0.0, nowNanos: nowNanos)
        _ = storage.animations.value(for: key, target: 1.0, animation: animation, nowNanos: nowNanos, isMeasuring: false)
        record.arriving.insert(identity)
        return arrival(at: identity)
    }

    /// How far the arrival of the row at `identity` has got, or `nil` once it
    /// has arrived.
    private func arrival(at identity: ViewIdentity) -> Double? {
        let key = key(identity)
        let animations = storage.animations
        let value = animations.value(
            for: key, target: 1.0, animation: animation, nowNanos: nowNanos, isMeasuring: false)
        guard animations.isAnimating(at: key, nowNanos: nowNanos) else {
            record.arriving.remove(identity)
            return nil
        }
        return min(1, max(0, value))
    }

    /// Ends the frame: keeps the rows drawn and `isRow`, the container's test
    /// of whether a row is among its rows on this frame, and answers the
    /// pictures of the rows that have gone and are playing a removal of their
    /// own, each where it was drawn, to be drawn over the rows.
    package mutating func finish(
        isRow: @escaping @MainActor (WindowedRow) -> Bool
    ) -> [(picture: FrameBuffer, x: Int, y: Int)] {
        defer {
            record.drawn = drawn
            record.isRow = isRow
            // A row that left the window mid-glide is placed directly if it
            // comes back: its glide is no longer asked about.
            if !record.gliding.isEmpty, record.gliding.count > moving.count + linesGliding {
                let now = Set(drawn.map(\.row.identity))
                record.gliding = record.gliding.filter(now.contains)
            }
            // A frame that fades, glides or plays a removal is a function of
            // the clock, which a memo keeping its buffer would freeze. So is
            // the frame a glide lands on: its render asked the store about
            // what has just landed, which no render after it asks, and a memo
            // declaring it again would keep a record of where the row landed
            // past a later change (as `glidingPlacements` says of a stack's).
            if !record.arriving.isEmpty || !record.leaving.isEmpty || !record.gliding.isEmpty || landed {
                context.environment.volatileReadTracker?.recordRenderSideEffect()
            }
        }
        guard hasPast else { return [] }
        let departures = storage.departures
        if !departures.isEmpty, !Self.sameRows(drawn, record.drawn) {
            let now = Set(drawn.map(\.row.identity))
            record.leaving.removeAll { now.contains($0.identity) }
            for old in record.drawn where !now.contains(old.row.identity) {
                guard let held = old.row.type, !isRow(old.row) else { continue }
                let type = departingPictureType(heldAs: held)
                let identity = old.row.identity
                guard departures.hasEntry(at: identity, leftBy: type),
                    departures.hasDeparture(at: identity, ofType: type, nowNanos: nowNanos, frameAnimation: animation)
                else { continue }
                record.leaving.append((identity, type, old.x, old.y))
            }
        }
        guard !record.leaving.isEmpty else { return [] }
        var pictures: [(picture: FrameBuffer, x: Int, y: Int)] = []
        record.leaving.removeAll { leaver in
            guard
                let picture = departures.departing(
                    at: leaver.identity, ofType: leaver.type, nowNanos: nowNanos, frameAnimation: animation)
            else { return true }
            pictures.append((departures.carrying(picture, leftFrom: leaver.identity), leaver.x, leaver.y))
            return false
        }
        return pictures
    }

    /// `buffer`, the container's rows, with the removals ``finish(isRow:)``
    /// answers drawn over it, and over those the rows gliding, each where its
    /// glide has got to (``drawn(_:_:x:y:laidAtX:)`` left its slot blank):
    /// the rows below a removal glide up over it, as an eager stack's do. A
    /// row that lies past the buffer — one gliding up from below a stack a
    /// removal shortened — is drawn past it, as an eager stack draws a child
    /// there (``FrameBuffer/splitPlacing(at:inWidth:height:)``). Each is moved
    /// up by `dy`, the buffer starting `dy` lines into the coordinates the
    /// rows were placed in.
    package mutating func finish(
        drawingOver buffer: FrameBuffer, shiftedUpBy dy: Int = 0,
        isRow: @escaping @MainActor (WindowedRow) -> Bool
    ) -> FrameBuffer {
        // Rows that may have come on screen with the change, with no row drawn
        // on both frames to say they moved: at their places.
        for row in waitingToEnter { moving.append((row.picture, row.laidX, row.target.y)) }
        waitingToEnter.removeAll()
        let leaving = finish(isRow: isRow)
        var result = buffer.drawingOver(dy == 0 ? leaving : leaving.map { ($0.picture, $0.x, $0.y - dy) })
        let (width, height) = (result.width, result.height)
        for row in moving {
            let position = (x: row.x, y: row.y - dy)
            guard !row.picture.fits(at: position, inWidth: width, height: height) else {
                result.composite(with: row.picture, at: position)
                continue
            }
            let placement = row.picture.splitPlacing(at: position, inWidth: width, height: height)
            result.overlays.append(contentsOf: placement.overflow)
            result.composite(with: placement.inside, at: placement.insideOrigin)
        }
        return result
    }

    /// Whether two frames drew the same rows in the same order.
    private static func sameRows(
        _ lhs: [(row: WindowedRow, x: Int, y: Int)], _ rhs: [(row: WindowedRow, x: Int, y: Int)]
    ) -> Bool {
        lhs.count == rhs.count && zip(lhs, rhs).allSatisfy { $0.row.identity == $1.row.identity }
    }
}

extension FrameBuffer {
    /// This buffer with `pictures` drawn over it, each at its place and only
    /// where it paints (``composite(paintedCellsOf:at:)``): the removals a
    /// windowing container plays (``WindowedRowFade``). Each is drawn where
    /// the row below has already moved up, so its blank cells are that row's:
    /// composited whole, a row as wide as the stack hid it for the whole
    /// removal.
    @MainActor
    package func drawingOver(_ pictures: [(picture: FrameBuffer, x: Int, y: Int)]) -> FrameBuffer {
        guard !pictures.isEmpty else { return self }
        var result = self
        for leaving in pictures { result.composite(paintedCellsOf: leaving.picture, at: (x: leaving.x, y: leaving.y)) }
        return result
    }
}

extension Optional where Wrapped == WindowedRowFade {
    /// ``WindowedRowFade/drawn(_:_:x:y:)`` where there is a fade — `buffer` as
    /// it is where there is none, the row and its place not worked out.
    @MainActor
    package mutating func drawn(
        _ buffer: FrameBuffer, _ row: @autoclosure () -> WindowedRow, x: @autoclosure () -> Int, y: Int,
        laidAtX: Int? = nil
    ) -> FrameBuffer {
        guard self != nil else { return buffer }
        return self!.drawn(buffer, row(), x: x(), y: y, laidAtX: laidAtX)
    }

    /// ``WindowedRowFade/finish(drawingOver:shiftedUpBy:isRow:)`` where there
    /// is a fade — `buffer` as it is where there is none.
    @MainActor
    package mutating func finish(
        drawingOver buffer: FrameBuffer, shiftedUpBy dy: Int = 0,
        isRow: @autoclosure () -> @MainActor (WindowedRow) -> Bool
    ) -> FrameBuffer {
        guard self != nil else { return buffer }
        return self!.finish(drawingOver: buffer, shiftedUpBy: dy, isRow: isRow())
    }
}
