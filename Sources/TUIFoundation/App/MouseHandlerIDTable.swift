//  🖥️ TUI — A Terminal UI framework for Swift
//  MouseHandlerIDTable.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

// MARK: - Mouse Handler ID Table

/// Where a mouse handler's id comes from: interned per `(identity, slot)`, so
/// the id belongs to the control rather than to its place in the walk.
///
/// The dispatcher used to hand out 0, 1, 2 … in registration order and restart
/// at 0 for the next walk, which made an id a *position*. One control ahead of
/// another going quiet renumbered everything below it, so anything that held an
/// id across a frame — a drop target, a drag zone, the auto-scroll driver
/// resolving a zone's rectangle — named whatever control had inherited the
/// number. The hover machine had to work around it explicitly
/// (`reconcileHoverAfterReshape`), and a two-walk frame shifted every id.
///
/// ## The key
///
/// The identity is the registering view's, and the slot is that registration's
/// ORDINAL at that identity within the walk: the first handler an identity
/// registers takes slot 0, the second slot 1. Nothing is hand-numbered, which
/// is the point — two sibling `Renderable`s can share one identity (a
/// `Renderable` adds no child identity of its own), and a container that
/// registers a handler per row registers them all at its own. Ordinals keep
/// those distinct by construction, where hand-picked constants would have to
/// agree across files to avoid handing two controls one id.
///
/// The counters restart with each walk, which is why ``beginWalk()`` exists:
/// `RenderLoop` may walk the scene more than once per frame, and without the
/// restart the second walk would mint a second id for every control.
///
/// ## Lifetime
///
/// Ids are never recycled — the mint only ever counts up — so an id that is
/// still held somewhere can go stale but can never come to mean a different
/// control. What the table holds is dropped by ``pruneInternedIDs(retaining:)``,
/// which the render cache calls with its own retention rule, because a cached
/// buffer carries its hit-test regions with their ids baked in.
final class MouseHandlerIDTable {

    /// One interned id and when it was last asked for.
    private struct Record {
        let id: HitTestRegion.HandlerID
        /// The ``pruneSerial`` in force when a walk last asked for this id.
        var askedAt: UInt64
    }

    /// A control's registration: which view, and which of that view's handlers.
    private struct Key: Hashable {
        let identity: ViewIdentity
        let slot: Int
    }

    /// The id minted for each `(identity, slot)`.
    private var interned: [Key: Record] = [:]

    /// The view each interned id was minted for: whose handler an event goes
    /// to, which it is dispatched from (``MouseEventDispatcher/owner(of:)``).
    private(set) var owners: [HitTestRegion.HandlerID: ViewIdentity] = [:]

    /// How many handlers each identity has registered so far in THIS walk, so
    /// the next one takes the next slot. Emptied by ``beginWalk()``.
    private var slotsUsed: [ViewIdentity: Int] = [:]

    /// The next raw id to mint. Monotonic for the life of the dispatcher: an id
    /// is never handed out twice, so a stale one resolves to nothing rather
    /// than to someone else.
    private var nextRaw: UInt64

    /// Creates a table whose mint starts at `firstRaw`.
    ///
    /// - Parameter firstRaw: The first raw id minted. The handler table starts
    ///   at zero; the geometry-marker table starts at
    ///   ``HitTestRegion/HandlerID/geometryMarkerBit``, so every id it mints
    ///   carries that bit and none can name a handler.
    init(firstRaw: UInt64 = 0) {
        self.nextRaw = firstRaw
    }

    /// Bumped by each prune, so a record can say whether this round asked for
    /// it without a second pass to clear flags.
    private var pruneSerial: UInt64 = 0

    /// How many ids are interned — for the tests that pin the pruning.
    var count: Int { interned.count }

    /// Mints an id that names no control.
    ///
    /// For a registration with no view identity to intern against: a test
    /// driving the dispatcher directly, and the measure pass exclusion below.
    func freshID() -> HitTestRegion.HandlerID {
        defer { nextRaw &+= 1 }
        return HitTestRegion.HandlerID(nextRaw)
    }

    /// The id for the next handler `context`'s view registers.
    ///
    /// Two calls from one identity within a walk are two slots, and the same
    /// two calls on the next frame get the same two ids back.
    func id(registeredIn context: RenderContext) -> HitTestRegion.HandlerID {
        // A measure pass renders content only for sizing, and the controls that
        // emit regions suppress them while it does. One that registered anyway
        // would consume the slot the render walk is about to ask for and shift
        // every id below it, so it gets an id that names nothing instead.
        guard !context.isMeasuring else { return freshID() }
        let identity = context.identity
        // One lookup each, where a read then a write was two: the key is an
        // identity, whose hash and equality walk its chain, and every control
        // that takes the pointer asks here on every frame (Stress `controls`,
        // 2026-10-28: `registerGesture`'s dictionary reads 2.5% of a frame).
        let slot = Self.postIncrement(&slotsUsed[identity, default: 0])
        let key = Key(identity: identity, slot: slot)
        if let index = interned.index(forKey: key) {
            interned.values[index].askedAt = pruneSerial
            return interned.values[index].id
        }
        let id = freshID()
        interned[key] = Record(id: id, askedAt: pruneSerial)
        owners[id] = identity
        return id
    }

    /// `value`, which is then incremented: a counter in a dictionary read and
    /// bumped through one access (`subscript(_:default:)`'s modify).
    private static func postIncrement(_ value: inout Int) -> Int {
        defer { value += 1 }
        return value
    }

    /// Restarts the per-identity slot counters for a new walk of the scene.
    ///
    /// The interned ids themselves survive: that is the whole point of them.
    func beginWalk() {
        slotsUsed.removeAll(keepingCapacity: true)
    }

    /// How many slots `identity` has taken so far in this walk.
    func slotCount(at identity: ViewIdentity) -> Int? {
        slotsUsed[identity]
    }

    /// Puts the slot counters back to where they were before a subtree rooted
    /// at `identity` rendered: `identity`'s own to `count` (what
    /// ``slotCount(at:)`` read then), and every identity below it to none.
    ///
    /// For a view that draws its subtree a second time in one walk — a
    /// coordinate space correcting a reader (`RenderWalkCheckpoint`) — so the
    /// second drawing's controls take the ids the first drawing's took, rather
    /// than the next slots along: a control whose id moved would lose its hover
    /// and its held press, and a geometry marker would lose what was found for
    /// it. Assumes nothing below `identity` registered earlier in the walk,
    /// which holds wherever the subtree is drawn once before the correction.
    func rewind(at identity: ViewIdentity, to count: Int?) {
        slotsUsed[identity] = count
        let below = slotsUsed.keys.filter { identity.isAncestor(of: $0) }
        for key in below { slotsUsed.removeValue(forKey: key) }
    }
}

// MARK: - Pruning

extension MouseHandlerIDTable {
    /// Drops the ids no walk asked for since the last prune and that no cached
    /// subtree still covers.
    ///
    /// - Parameter isRetained: The render cache's question — whether a stored
    ///   entry at or above this identity was served this pass, so nothing at it
    ///   was visited and it registered nothing, yet its buffer (and the ids in
    ///   its regions) is still what the frame drew.
    /// - Returns: The ids dropped. None is ever minted again, so whatever is
    ///   kept by one of them can go with it.
    @discardableResult
    func pruneInternedIDs(retaining isRetained: (ViewIdentity) -> Bool) -> [HitTestRegion.HandlerID] {
        let serial = pruneSerial
        pruneSerial &+= 1
        // Collect then remove: mutating a dictionary inside its own `for` loop
        // copies the whole table on the first removal.
        var stale: [Key] = []
        for (key, record) in interned
        where record.askedAt != serial && !isRetained(key.identity) {
            stale.append(key)
        }
        guard !stale.isEmpty else { return [] }
        var dropped: [HitTestRegion.HandlerID] = []
        dropped.reserveCapacity(stale.count)
        for key in stale {
            guard let record = interned.removeValue(forKey: key) else { continue }
            owners.removeValue(forKey: record.id)
            dropped.append(record.id)
        }
        return dropped
    }
}

// MARK: - Registering With an Interned ID

extension MouseEventDispatcher: InternedIDTable {
    // Forgetting dropped markers: SCROLL-4.
    /// The render cache's end-of-pass prune, forwarded to both tables: a stored
    /// buffer carries geometry markers in its regions as it carries handler ids.
    ///
    /// The markers dropped are handed to the geometry coordinator, which keeps
    /// what it was told about each by marker id: one id dropped is a view whose
    /// next marker, if it ever draws again, is a new id, so nothing kept under
    /// the old one can be asked for again. Its own retention rule,
    /// which asks `StateStorage`, could not see that: a lazy container retains
    /// every row's state, the rows it windowed out included, and their entries
    /// stayed for the container's life, one per trip out of the window.
    package func pruneInternedIDs(retaining isRetained: (ViewIdentity) -> Bool) {
        handlerIDs.pruneInternedIDs(retaining: isRetained)
        let droppedMarkers = geometryMarkerIDs.pruneInternedIDs(retaining: isRetained)
        if !droppedMarkers.isEmpty { geometry.forgetMarkers(droppedMarkers) }
    }
}

// MARK: - Geometry Marker IDs

extension MouseEventDispatcher {
    /// The id of the next geometry marker `context`'s view stamps
    /// (`HitTestRegion.geometryMarker(_:)`), interned per `(identity, slot)` as
    /// a handler's is, so the same view stamps the same id frame after frame
    /// and a buffer served from a memo still names it.
    ///
    /// No handler is filed under it: a marker is never hit.
    func geometryMarkerID(in context: RenderContext) -> HitTestRegion.HandlerID {
        geometryMarkerIDs.id(registeredIn: context)
    }
}

extension MouseEventDispatcher {
    // `@inlinable`: module split step A3.
    /// Registers a handler for the control `context` is rendering, under that
    /// control's own id.
    ///
    /// The entry point for everything a render walk registers; the id is
    /// interned per `(identity, slot)` — see ``MouseHandlerIDTable``.
    ///
    /// The handler table is emptied before every walk, so a control served from
    /// a value memo would leave the region in its stored buffer naming nothing
    /// — a `Button` still on screen that no click could reach. Registering again
    /// is all it takes, so this declares a REPLAYABLE effect and records the
    /// registration in the effect journal while a memo is recording; every hit
    /// files the same closure under the same id, at the point in the walk where
    /// the control would have rendered. See ``MouseHandlerRegistrar``.
    ///
    /// `@inlinable`, as is
    /// ``register(in:reportingChangesTo:_:)``: every control that takes the
    /// pointer, in every module, registers through here once per render.
    @MainActor
    @inlinable
    package func register(
        in context: RenderContext, _ handler: @escaping (MouseEvent) -> Bool
    ) -> HitTestRegion.HandlerID {
        registerInterned(handler, lane: .control, in: context)
    }

    /// Registers `handler`, with the pointer's enter/exit tracked into
    /// `hoverBox` first.
    ///
    /// Every control that lifts under the pointer opened its handler with the
    /// same six lines, and three of them had their own copy: `Button`,
    /// `_ToggleCore` and the text-field handler. Hover is one behaviour — the
    /// pointer is over the control or it is not — so a change to what that
    /// means should land once rather than three times, and a fourth control
    /// should get it by asking rather than by remembering.
    ///
    /// Both phases are consumed, as all three copies did: a synthetic
    /// enter/exit belongs to whichever region the dispatcher resolved it
    /// against, and passing it on would offer it to the control underneath.
    @MainActor
    package func register(
        in context: RenderContext, hoverBox: StateBox<Bool>,
        _ handler: @escaping (MouseEvent) -> Bool
    ) -> HitTestRegion.HandlerID {
        register(in: context, hover: { hoverBox.value = $0 }, handler)
    }

    /// ``register(in:hoverBox:_:)`` for a control that keeps its hover
    /// somewhere other than a `StateBox<Bool>` (a handler's own flag): `hover`
    /// is told `true` on the enter and `false` on the exit, and both are
    /// consumed.
    @MainActor
    package func register(
        in context: RenderContext, hover: @escaping (Bool) -> Void,
        _ handler: @escaping (MouseEvent) -> Bool
    ) -> HitTestRegion.HandlerID {
        register(in: context) { event in
            switch event.phase {
            case .entered:
                hover(true)
                return true
            case .exited:
                hover(false)
                return true
            default:
                return handler(event)
            }
        }
    }

    /// What a control's "which of my parts is under the pointer" box holds
    /// while none is.
    package static let noHoveredPart = -1

    /// Registers `handler` for one of a control's parts (a radio option, a
    /// segment, a stepper's arrow), with the pointer's enter/exit tracked into
    /// `hoveredPart` first: the part's index on the enter, and
    /// ``noHoveredPart`` on the exit.
    @MainActor
    package func register(
        in context: RenderContext, hoveredPart: StateBox<Int>, part: Int,
        _ handler: @escaping (MouseEvent) -> Bool
    ) -> HitTestRegion.HandlerID {
        register(
            in: context, part: part, none: Self.noHoveredPart, hovered: { hoveredPart.value },
            setHovered: { hoveredPart.value = $0 }, handler)
    }

    /// ``register(in:hoveredPart:part:_:)`` for a control that names its parts
    /// by something other than an index in a box (the status bar's item ids).
    ///
    /// The exit clears only its own part: the next part's enter may arrive
    /// before this one's exit, and clearing then would put out the part the
    /// pointer has just reached. Both phases are consumed, as
    /// ``register(in:hoverBox:_:)``'s are.
    @MainActor
    package func register<Part: Equatable>(
        in context: RenderContext, part: Part, none: Part, hovered: @escaping () -> Part,
        setHovered: @escaping (Part) -> Void, _ handler: @escaping (MouseEvent) -> Bool
    ) -> HitTestRegion.HandlerID {
        register(in: context) { event in
            switch event.phase {
            case .entered:
                setHovered(part)
                return true
            case .exited:
                if hovered() == part { setHovered(none) }
                return true
            default:
                return handler(event)
            }
        }
    }

    /// Registers `handler` for a control that draws part of ITSELF from state
    /// the event can move, and reports each event that moves what `drawn`
    /// reads to the render cache (``HandlerDrawing``).
    ///
    /// For the scrollables: the wheel scrolls one that does not hold the focus,
    /// and the pointer lifts its scrollbar's cells, and neither is a `@State`
    /// write. The `ForEach` row around such a scrollable is stored, and without
    /// the report it was served at the offset and in the colours it was stored
    /// with. One registration path, so the next handler a scrollable grows gets
    /// the report by asking for it — as a resizable view's edges did, for the
    /// grip the pointer lights.
    ///
    /// Only while a value memo records, because only then can anything
    /// containing this registration be stored: a memo stores only what it
    /// records as it renders, and one that is served makes again the
    /// registration it recorded — the reporting one — rather than this. A
    /// scrollable no memo holds, which is where one usually is, registers its
    /// handler bare: each wheel tick that moved it walked the whole cache for
    /// buffers that could not exist.
    @MainActor
    @inlinable
    package func register<Drawn: Equatable>(
        in context: RenderContext, reportingChangesTo drawn: @escaping () -> Drawn,
        _ handler: @escaping (MouseEvent) -> Bool
    ) -> HitTestRegion.HandlerID {
        guard context.recordingEffectJournal != nil else { return register(in: context, handler) }
        let drawing = HandlerDrawing(context)
        return register(in: context) { event in
            drawing.reportingChanges(to: drawn) { handler(event) }
        }
    }

    /// Registers a hover OBSERVER: a handler that hears the pointer enter and
    /// leave its region without taking the hover from the control inside it.
    ///
    /// For the wrappers that watch the pointer and act on nothing else,
    /// `.onHover` and `help(_:)`. Each renders its content and then appends a
    /// full-size region, so on every cell it is the innermost match — and hover
    /// resolves one region per point. Registered as an ordinary region, the
    /// wrapper took every `.entered` / `.exited` from what it wrapped:
    /// `Button("Save") {}.onHover { … }` never lit up under the pointer (SwiftUI
    /// keeps both), and `.onHover` or `.help` on a container killed the hover
    /// face of every control inside it. The click half was fixed by letting a
    /// declined click fall through; hover cannot fall through that way, because
    /// the wrapper has to hear the transition AND leave it for the control, and
    /// one hover slot would forget the wrapper and strand its callback `true`.
    /// Forwarding the transitions down, as `_DragHandle` does, is not enough
    /// either: moving from one wrapped control to its neighbour never leaves the
    /// wrapper's region, so nothing would exit the first or enter the second.
    ///
    /// So an observer runs on a lane of its own. The control under the pointer
    /// is resolved as though observers were not there and runs the machine
    /// exactly as it always did — enter, exit, per-cell `.moved`, the reshape
    /// remap — while each observer in front of it runs a copy of its own:
    /// nested observers each hear the pointer enter and leave their own
    /// region, as in SwiftUI. See ``resolveHover(at:y:)`` for which observers
    /// those are.
    ///
    /// Named apart from ``register(in:_:)`` rather than given a label: both take
    /// a single closure, and a trailing closure would match either.
    ///
    /// `reentersAfterReshape` lets the pointer resting over it enter it again
    /// once a reshape brings it back, as it would enter any other region,
    /// though a reshape took the pointer off it since the last input
    /// (``leftByReshape``): for an observer whose own hover changes no shape,
    /// so it cannot flicker, and that something else covers and uncovers — a
    /// toast, which the pointer holds, under a sheet.
    @MainActor
    package func registerHoverObserver(
        in context: RenderContext, reentersAfterReshape: Bool = false, _ handler: @escaping (MouseEvent) -> Bool
    ) -> HitTestRegion.HandlerID {
        registerInterned(handler, lane: reentersAfterReshape ? .reenteredHoverObserver : .hoverObserver, in: context)
    }

    /// Registers a handler for a region that is the control under the pointer
    /// for hover, as ``register(in:_:)``'s is, but never takes a plain left
    /// press — Control's, the secondary click, it may: a drop zone, a context
    /// menu's trigger, a container's inert region kept for its geometry.
    ///
    /// Filed so the dispatcher can tell such a region from a control without
    /// offering it a press: a drag handle in front of one still stands aside
    /// for selectable text (``PressRole/dragSource``), where a control behind
    /// it would have taken the press.
    @MainActor
    package func registerPassive(
        in context: RenderContext, _ handler: @escaping (MouseEvent) -> Bool
    ) -> HitTestRegion.HandlerID {
        registerInterned(handler, lane: .passive, in: context)
    }

    /// Registers a handler the app wrote — an ``View/onMouseEvent(subCellLocations:_:)``
    /// closure — for a region offered presses as ``register(in:_:)``'s is,
    /// but whose answer to a plain left press only the closure knows, and
    /// gives only by being offered one.
    ///
    /// For the hover it is an observer, as ``registerHoverObserver(in:_:)``'s
    /// is: it hears the pointer come and go without taking the hover from
    /// what is inside its view, whatever it returns (`resolveHover(at:y:)`).
    ///
    /// Filed so a drag handle in front of it stands aside for selectable text
    /// (``PressRole/dragSource``) and lets it be offered the press in turn,
    /// rather than taking it for a control that would: a closure that
    /// declines a left press leaves it to the selection, as it does with no
    /// handle in front of it.
    @MainActor
    func registerApplicationHandler(
        in context: RenderContext, _ handler: @escaping (MouseEvent) -> Bool
    ) -> HitTestRegion.HandlerID {
        registerInterned(handler, lane: .application, in: context)
    }

    /// Registers a WHEEL handler: one that hears the wheel over its region
    /// and nothing else — no hover, no click — so a region of it in front of
    /// a view's content takes the wheel first without taking anything else
    /// from the controls behind it.
    ///
    /// For a detented sheet's `.resizes`, which grows the sheet on the wheel
    /// before its content scrolls. An ordinary region in front of the content
    /// took the hover from every control in it, and a hover observer would
    /// take the observer lane from a `.help` inside; a wheel-only region is
    /// passed over for both (``matchingRegions(at:y:includingWheelOnly:)``).
    @MainActor
    package func registerWheelHandler(
        in context: RenderContext, _ handler: @escaping (MouseEvent) -> Bool
    ) -> HitTestRegion.HandlerID {
        registerInterned(handler, lane: .wheel, in: context)
    }

    // `@usableFromInline`: module split step A3.
    /// Mints this control's id, files `handler` under it, and — while a value
    /// memo records — records the registration so a hit can make it again.
    ///
    /// The lane is a parameter rather than a second registration path so that
    /// an observer's replay puts it back on the observer lane: a replayed
    /// `.onHover` filed as an ordinary region would take the hover away from
    /// the control it wraps.
    ///
    /// `@MainActor`, as every `Renderable.renderToBuffer` that calls it already
    /// is: the recorded closure holds the handler, which is not `Sendable`, so
    /// it can only be built where the render walk runs.
    ///
    /// `@usableFromInline`, so internal rather than `private`: the `@inlinable`
    /// ``register(in:_:)`` calls it.
    @MainActor
    @usableFromInline
    func registerInterned(
        _ handler: @escaping (MouseEvent) -> Bool, lane: MouseHandlerLane,
        in context: RenderContext
    ) -> HitTestRegion.HandlerID {
        let id = handlerIDs.id(registeredIn: context)
        MouseHandlerRegistrar.register(
            id: id, handler: handler, lane: lane, into: self)
        // A measure pass registers nothing a frame can be served from: the
        // controls that emit regions suppress them while measuring, and the id
        // above names no control. Nothing to declare, and nothing to replay.
        guard !context.isMeasuring else { return id }
        context.environment.volatileReadTracker?.recordReplayableEffect()
        guard let journal = context.recordingEffectJournal else { return id }
        // Built only while a memo records, so the live path allocates no second
        // closure. The id is captured rather than minted again: it is the one
        // baked into the region of the buffer this memo is about to store, and
        // a replay must not consume the slot a live registration will ask for.
        journal.append(
            EffectJournal.Entry(
                kind: MouseHandlerRegistrar.kind, channelToken: context.environment.keyChannelToken
            ) { replay in
                MouseHandlerRegistrar.register(
                    id: id, handler: handler, lane: lane, context: replay)
            })
        return id
    }
}

// MARK: - Registration

// `@usableFromInline`: module split step A3.
/// Which of the dispatcher's lanes a handler is filed on.
///
/// `@usableFromInline`: the `@inlinable` ``MouseEventDispatcher/register(in:_:)``
/// names ``control``.
///
/// `Sendable` stated, as it was inferred while the type was not usable from
/// inline code: the compiler infers it only for types that are not.
@usableFromInline
enum MouseHandlerLane: Sendable {
    /// A control: the region the pointer is over, for hover and for every
    /// event.
    case control
    /// A control for hover that never takes a plain left press — see
    /// ``MouseEventDispatcher/registerPassive(in:_:)``.
    case passive
    /// A control for presses whose answer to a plain left press only the
    /// app's closure knows, and an observer for the hover — see
    /// ``MouseEventDispatcher/registerApplicationHandler(in:_:)``.
    case application
    /// A handler that hears the pointer enter and leave its region without
    /// taking the hover from the control inside it — see
    /// ``MouseEventDispatcher/registerHoverObserver(in:_:)``.
    case hoverObserver
    /// A hover observer that a reshape may enter again under the resting
    /// pointer — see ``MouseEventDispatcher/registerHoverObserver(in:reentersAfterReshape:_:)``.
    case reenteredHoverObserver
    /// A handler that hears the wheel and nothing else — see
    /// ``MouseEventDispatcher/registerWheelHandler(in:_:)``.
    case wheel
}

/// The mouse registrations a render walk makes, shared by the live render and
/// by a value memo replaying them — see `EffectJournal`.
enum MouseHandlerRegistrar {
    /// The journal kind of a hit-test handler registration.
    static let kind = EffectJournal.Kind("mouseHandler")

    /// The journal kind of a per-frame mouse feature request.
    static let featureKind = EffectJournal.Kind("mouseFeature")

    /// Files `handler` under `id` in `dispatcher`, on `lane`.
    static func register(
        id: HitTestRegion.HandlerID, handler: @escaping (MouseEvent) -> Bool,
        lane: MouseHandlerLane, into dispatcher: MouseEventDispatcher
    ) {
        _ = dispatcher.register(id: id, handler)
        switch lane {
        case .control: break
        case .passive: dispatcher.notePassive(id)
        case .application: dispatcher.noteApplicationHandler(id)
        case .hoverObserver: dispatcher.noteHoverObserver(id)
        case .reenteredHoverObserver:
            dispatcher.noteHoverObserver(id)
            dispatcher.reenteredAfterReshapeIDs.insert(id)
        case .wheel: dispatcher.noteWheelHandler(id)
        }
    }

    /// The same, into the dispatcher `context` carries rather than a captured
    /// one, so a replay registers into the services of the frame that serves
    /// the subtree rather than the one that stored it.
    static func register(
        id: HitTestRegion.HandlerID, handler: @escaping (MouseEvent) -> Bool,
        lane: MouseHandlerLane, context: RenderContext
    ) {
        guard let dispatcher = context.environment.mouseEventDispatcher else { return }
        register(id: id, handler: handler, lane: lane, into: dispatcher)
    }

    /// Asks `context`'s dispatcher for `feature`, for the same reason and in
    /// the same way — see ``MouseEventDispatcher/requestFeature(_:in:)``.
    static func requestFeature(_ feature: MouseFeature, context: RenderContext) {
        context.environment.mouseEventDispatcher?.requestFeature(feature)
    }
}
