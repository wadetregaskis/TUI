//  🖥️ TUI — A Terminal UI framework for Swift
//  State.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import Synchronization
import TUICore

// MARK: - State Property Wrapper

/// A property wrapper that stores mutable state for a view.
///
/// When the value changes, the view hierarchy is re-rendered.
/// Use `@State` for simple value types owned by a single view.
///
/// # Example
///
/// ```swift
/// struct CounterView: View {
///     @State var count = 0
///
///     var body: some View {
///         VStack {
///             Text("Count: \(count)")
///             // When count changes, view re-renders
///         }
///     }
/// }
/// ```
///
/// # Accessing the Binding
///
/// Use the `$` prefix to get a `Binding` to the state:
///
/// ```swift
/// Menu(selection: $selectedIndex)
/// ```
///
/// # Render Integration
///
/// `@State` binds to persistent storage at **render time, by the view's own
/// structural identity** — not at construction. When `renderToBuffer` (or
/// `measureChild`) processes a view, the property walk (`PropertyWalk`)
/// visits its `@State` properties (in declaration order) and points each at the
/// `StateStorage` slot keyed by `(this view's identity, property index)`.
///
/// Keying by the view's *own* identity — rather than the scope it was
/// constructed in — is what keeps conditionally-swapped views (`if` / `switch`
/// branches, which carry distinct `#true` / `#false` identities) from aliasing
/// each other's state. Values survive view reconstruction because the same
/// identity always resolves to the same `StateBox`. One value drawn at two
/// places keeps a state for each: each place's copy is bound to its own box,
/// as SwiftUI installs each place's state in its own copy.
///
/// A mutation drops what the render cache kept for the view and asks the
/// view's app for a frame, through the cache's link the box is bound to.
@propertyWrapper
public struct State<Value> {
    /// Reference-typed backing whose `box` is bound to the persistent
    /// `StateStorage` slot at render time — see ``StateBacking`` and
    /// ``prepareProperties(of:plan:identity:storage:environment:isMeasuring:)``. A `var`
    /// because a value drawn at a second place has its backing replaced, in
    /// that place's copy, by one of its own.
    private var backing: StateBacking<Value>

    // The frame's snapshot: owner 2026-11-22, O25-D-2.
    /// The current state value.
    ///
    /// Read and written on any thread, as SwiftUI's, never waiting for the
    /// main actor: one value behind a lock of its box's, which a write on any
    /// thread stores at once and every read takes, but one in a render pass on
    /// the main actor, which reads the pass's snapshot (`StateBacking.value`).
    ///
    /// Every read in a frame gives what the frame's first read gave, a
    /// child's through a `Binding` included: a write from another thread shows
    /// from the next frame, which it asks for. A body that writes its state
    /// reads its write back. SwiftUI's snapshot is each body's; this one is
    /// the frame's.
    public var wrappedValue: Value {
        get { backing.value }
        nonmutating set { backing.value = newValue }
    }

    /// A binding to the state value.
    public var projectedValue: Binding<Value> {
        let backing = self.backing
        return Binding(
            get: { backing.value },
            set: { backing.value = $0 }
        )
    }

    /// Creates a state with an initial value. Binds to persistent storage at
    /// render time (keyed by the view's own identity), not at construction.
    public init(wrappedValue: Value) {
        self.backing = StateBacking(wrappedValue)
    }

    /// Creates a state with an initial value (SwiftUI-parity alias for
    /// ``init(wrappedValue:)``).
    ///
    /// Rarely written by hand, but some generic code and macros construct
    /// `@State` via `initialValue:` rather than `wrappedValue:`.
    public init(initialValue value: Value) {
        self.backing = StateBacking(value)
    }

    /// Creates an optional state that starts out `nil`.
    ///
    /// SwiftUI's initialiser for code that constructs a `State` by name. A
    /// declaration does not need it: `@State private var selection: Item?`
    /// with no value is default-initialised through `init(wrappedValue: nil)`.
    public init<Wrapped>() where Value == Wrapped? {
        self.init(wrappedValue: nil)
    }
}

/// A `State` crosses to another thread, as SwiftUI's does, where its value
/// can: SwiftUI's conformance exactly (`SwiftUICore.swiftinterface`, macOS 26.2
/// SDK). What it does there is `StateBacking.value`'s to say
/// (State+OffMain.swift).
extension State: Sendable where Value: Sendable {}

// MARK: - State backing

// Probe: Tools/SwiftUIProbes/Dynamic property discovery/dv.out, `twice` and
// `value`.
/// Reference-typed backing for ``State``: the box the state's value is in,
/// which the property walk binds to the one `StateStorage` keeps for the
/// place the view is drawn at, and the default it was declared with.
///
/// Every copy of a `State` value shares its backing, so a binding or closure
/// made from any of them reads and writes the box it was bound to. A value
/// drawn at two places would share one box between them, the second place
/// binding the first's copies to its own (DYNV bug 1); so a backing stays
/// bound to its box while the storage keeps that box, and a place whose copy
/// holds one bound to another kept box is given a backing of its own, in that
/// copy (``State/bindState(at:to:key:)``), as SwiftUI installs each place's
/// state in that place's copy (measured). Once the storage drops the box — its place pruned,
/// the storage reset, its enum case left — the backing is bound afresh, so a
/// value kept across frames reads its place's state again, and pays for no
/// backing of its own on every body.
///
/// A `@State` inside a class property's object is the object's
/// (``State/bindObjectState(at:to:key:in:isMeasuring:)``): its own box, which
/// no view's key holds — unless the object was made with a value of the view
/// holding it, in the pass that walks it, which ``createdIn`` tells.
final class StateBacking<Value> {
    let defaultValue: Value
    /// The box the value is in. Moved on the main actor only, as every member
    /// here but ``value``'s way off it, and under ``boxLock``: the main actor
    /// reads it as is, and a thread other than the main actor's under the
    /// lock (``boxOffMain()``).
    var box: StateBox<Value> { heldBox }
    /// What ``box`` reads.
    private var heldBox: StateBox<Value>
    /// The lock the main actor moves ``box`` under, and a read of it off the
    /// main actor takes: `Mutex` in place, as `Lock` is the same lock in an
    /// object of its own, which would be one more allocation a backing.
    private let boxLock = Mutex(())
    /// What ``box`` is: the one made with the backing, one `StateStorage`
    /// keeps for a place, or an object's own.
    ///
    /// Before ``createdIn``, and both after the stored fields of any type, so
    /// the two share the word the binding byte alone would pad out:
    /// `StateBacking<Int>`, `<String>` and `<Bool>` are 44, 52 and 44 bytes
    /// with a 4-byte lock (Darwin's and Linux's), in 48-, 64- and 48-byte
    /// allocations.
    private(set) var bound = BackingBinding.unbound
    /// The render pass the backing was made in — ``StateRegistration/renderPass``
    /// when it was made, a serial of ``StateStorage/currentPass``'s — or `0`
    /// outside every pass: in an event handler, a task, or a render no
    /// pass was bound around.
    let createdIn: UInt32

    init(_ value: Value) {
        self.defaultValue = value
        self.heldBox = StateBox(value)
        self.createdIn = StateRegistration.renderPass
    }

    /// A backing bound to `box` from the start, made by a walk in render pass
    /// `pass`: the walk knows the pass, so the task local is not read.
    init(defaultValue: Value, boundTo box: StateBox<Value>, createdIn pass: UInt32) {
        self.defaultValue = defaultValue
        self.heldBox = box
        self.bound = .place
        self.createdIn = pass
    }

    /// A backing of an object's own from the start, at `defaultValue`, its box
    /// redrawing what `sink` redraws: made by a walk in render pass `pass`.
    init(ownDefault defaultValue: Value, sink: (any RenderInvalidationSink)?, createdIn pass: UInt32) {
        self.defaultValue = defaultValue
        self.heldBox = StateBox(defaultValue)
        self.heldBox.setInvalidationSink(sink)
        self.bound = .own
        self.createdIn = pass
    }

    /// Binds the backing to `box`, one `StateStorage` keeps for a place.
    func bind(to box: StateBox<Value>) {
        hold(box)
        bound = .place
    }

    /// Binds the backing, for a measure, to `box`, one `StateStorage` keeps
    /// for a place already: a render confirms or replaces it.
    func bindProvisionally(to box: StateBox<Value>) {
        hold(box)
        bound = .provisional
    }

    /// Makes the box the backing has its object's own, redrawing what `sink`
    /// redraws when one is given.
    func own(sink: (any RenderInvalidationSink)?) {
        if let sink { box.setInvalidationSink(sink) }
        bound = .own
    }

    /// Moves the backing to `box`, one of its object's own, redrawing what
    /// `sink`, the object's hub, redraws: what the object's state held when
    /// the object made next at its place took over the box the backing was
    /// bound to (``ObjectHub/takeState(handedOverWith:)``), kept by that hub
    /// with no sink until now.
    func take(_ box: StateBox<Value>, sink: ObjectHub) {
        box.setInvalidationSink(sink)
        hold(box)
        bound = .own
    }

    /// Moves the backing from the box a place keeps to one of its object's
    /// own, holding the value the place's holds: the object outlived the pass
    /// it was made in.
    func convert(sink: (any RenderInvalidationSink)?) {
        let own = StateBox(box.lockedValue())
        own.setInvalidationSink(sink)
        hold(own)
        bound = .own
    }

    /// Moves the backing to `newBox`, on the main actor, under the lock a read
    /// of ``box`` off it takes; the box it held is let go of after the lock.
    private func hold(_ newBox: StateBox<Value>) {
        guard newBox !== heldBox else { return }
        var displaced = newBox
        boxLock.withLock { _ in swap(&heldBox, &displaced) }
    }

    /// ``box``, read off the main actor: under the lock the main actor moves
    /// it under, and retained before the lock is let go, so nothing the main
    /// actor lets go of meanwhile can take it along. Never waits for the main
    /// actor, which holds the lock only to swap one reference for another.
    func boxOffMain() -> StateBox<Value> {
        var held: StateBox<Value>?
        boxLock.withLock { _ in held = heldBox }
        // swiftlint:disable:next force_unwrapping
        return held!
    }
}

/// What a ``StateBacking``'s box is.
enum BackingBinding: UInt8 {
    /// The box made with the backing, which holds what is written before any
    /// walk binds it.
    case unbound
    /// A box `StateStorage` keeps under a view's key: the place's — a view
    /// value's `@State`, or that of an object made with the value of the view
    /// holding it.
    case place
    /// A box `StateStorage` keeps under a view's key, which a measure bound an
    /// object made in the pass to: the next render walk keeps it or replaces
    /// it.
    case provisional
    /// An object's own box, which no view's key holds: its long-lived state.
    case own
}

// MARK: - Render-time binding

/// A `@State` property that can be bound to storage at render time (mirrors
/// `EnvironmentResolvable`).
protocol StateBindable {
    /// Binds the property at `address`, a value of this type, to the storage
    /// `storage` keeps under `key`, created with the property's default if
    /// there is none.
    ///
    /// - Returns: Whether the property at `address` was changed — given a
    ///   backing of its own — rather than its shared backing bound.
    static func bindState(at address: UnsafeMutableRawPointer, to storage: StateStorage, key: StateStorage.StateKey) -> Bool

    /// What the object holding the property at `address`, a value of this
    /// type, is to the render pass `pass`, as the property says without being
    /// bound (``FieldsPlan/objectKind(at:in:)``).
    static func objectKind(at address: UnsafeRawPointer, in pass: UInt32) -> ObjectKind

    /// Binds the property at `address`, a value of this type inside the
    /// storage of `object`'s object (``State/bindObjectState(at:to:key:in:isMeasuring:)``).
    static func bindObjectState(
        at address: UnsafeMutableRawPointer, to storage: StateStorage, key: StateStorage.StateKey,
        in object: ObjectStateContext, isMeasuring: Bool
    ) -> ObjectStateBinding
}

/// What the walk knows of the object whose `@State` it binds.
struct ObjectStateContext {
    /// The object.
    let object: AnyObject
    /// Its hub, the sink of its state's boxes; `nil` for a measure that
    /// reached it before any render walk made one.
    let hub: ObjectHub?
    /// Whether the object the view showed in this field the last time it was
    /// drawn was made with that frame's value of the view: only then does an
    /// object made with this frame's value take the state its place keeps.
    let adoptsPlace: Bool
    /// The hub of that object, which such a box is taken from: what it held
    /// is left to it (``StateStorage/placeBox(_:at:adopting:from:)``). `nil`
    /// for a measure, which takes no box.
    let predecessor: ObjectHub?
}

/// What binding a `@State` inside an object did, and found the object to be.
struct ObjectStateBinding {
    /// Whether the property was changed where it lies — given a backing of
    /// its own — so a copy the walk is on must be assigned back.
    var changed = false
    /// Whether the object was made in the pass that walked it.
    var kind: ObjectKind
}

extension State: StateBindable {
    /// Binds the `@State` at `address` — in the copy of a view whose body is
    /// about to be evaluated — to the box `storage` keeps under `key`. Its
    /// backing is bound if it is not yet, or if the box it is bound to has
    /// been dropped; if it is bound to another box still kept, the value is
    /// being drawn at a second place, and this copy is given a backing of its
    /// own, so the two places never share their state.
    static func bindState(at address: UnsafeMutableRawPointer, to storage: StateStorage, key: StateStorage.StateKey) -> Bool {
        let state = unsafe address.assumingMemoryBound(to: Self.self)
        let backing = unsafe state.pointee.backing
        let box = storage.compositeStorage(for: key, default: backing.defaultValue)
        if backing.box === box { return false }
        // Rebound where its box is gone, not given a backing in this copy:
        // the copy may be one the runtime made (an `indirect` case's
        // payload), which `body` never reads, and a value kept across frames
        // would otherwise allocate a backing on every body from then on.
        guard backing.bound != .unbound, !backing.box.wasDropped else {
            backing.bind(to: box)
            return false
        }
        unsafe state.pointee.backing = StateBacking(
            defaultValue: backing.defaultValue, boundTo: box, createdIn: storage.currentPass)
        return true
    }

    /// Made in `pass` and not yet an object's own, it is one an object made
    /// with a view value holds, as ``bindObjectState(at:to:key:in:isMeasuring:)``
    /// finds it.
    static func objectKind(at address: UnsafeRawPointer, in pass: UInt32) -> ObjectKind {
        let backing = unsafe address.assumingMemoryBound(to: Self.self).pointee.backing
        return backing.createdIn != 0 && backing.createdIn == pass && backing.bound != .own ? .perValue : .longLived
    }

    // Session notes DYNV2/notes.md §4.11 (objects made with a view value).
    /// Binds the `@State` at `address`, inside the storage of `object`'s
    /// object, which a view holds in a property field: the object's state,
    /// whichever view draws it.
    ///
    /// - An object made before the pass that walks it keeps its state in its
    ///   own box, which no view's key holds (``BackingBinding/own``), so no
    ///   measure, memo hit, prune, branch flip or change of the view holding
    ///   it moves, drops or shares it. Its sink is the object's hub, so a
    ///   write redraws every view drawn holding it.
    /// - One made in the pass that walks it, with a value of the view holding
    ///   it, takes its state from its
    ///   place, as a view value's `@State` does — the box kept under `key`,
    ///   at the first holder drawn — so the object the next value makes finds
    ///   it. It takes a box the place already keeps only if the object the
    ///   view showed there last was itself made so (`object.adoptsPlace`):
    ///   otherwise the place is given the backing's own box, and what was
    ///   written to it before the walk is kept.
    /// - One made in an earlier pass whose state is still a place's outlived
    ///   its pass: a render walk moves it to a box of its own, with its value
    ///   — or, if the object made next at its place took that box over, with
    ///   what it held then, which any walk takes back. Made on demand in a
    ///   body and kept, it looked made with a view value in its first pass.
    /// - A value holding a `@State` copied from another live object into this
    ///   one shares that object's backing: it is given one of its own, at its
    ///   default.
    ///
    /// A measure creates, moves and drops nothing a view's key holds: it
    /// makes an object's backing its own (what any walk would), gives a
    /// copied value its own, and binds an object made in the pass, until a
    /// render does, to a box its place already keeps.
    static func bindObjectState(
        at address: UnsafeMutableRawPointer, to storage: StateStorage, key: StateStorage.StateKey,
        in object: ObjectStateContext, isMeasuring: Bool
    ) -> ObjectStateBinding {
        let state = unsafe address.assumingMemoryBound(to: Self.self)
        let backing = unsafe state.pointee.backing
        let pass = storage.currentPass
        let madeThisPass = backing.createdIn != 0 && backing.createdIn == pass
        switch backing.bound {
        case .own:
            let sink = backing.box.invalidationSink
            // The usual case: a load and a compare.
            if let hub = object.hub, sink === hub { return ObjectStateBinding(kind: .longLived) }
            if let other = sink as? ObjectHub, let holder = other.object, holder !== object.object {
                unsafe state.pointee.backing = StateBacking(ownDefault: backing.defaultValue, sink: object.hub, createdIn: pass)
                return ObjectStateBinding(changed: true, kind: .longLived)
            }
            // Never drawn, drawn in another context, or held by a dead
            // object's hub: this hub's from now on.
            if !isMeasuring, let hub = object.hub { backing.box.setInvalidationSink(hub) }
            return ObjectStateBinding(kind: .longLived)
        case .unbound:
            guard madeThisPass else {
                backing.own(sink: isMeasuring ? nil : object.hub)
                return ObjectStateBinding(kind: .longLived)
            }
            bindToPlace(backing, storage: storage, key: key, object: object, isMeasuring: isMeasuring)
            return ObjectStateBinding(kind: .perValue)
        case .place, .provisional:
            guard madeThisPass else {
                // The object made next at its place took its box over: what
                // it held then is its own again, whichever walk finds it.
                if let hub = object.hub, let left = hub.takeState(handedOverWith: backing.box) as? StateBox<Value> {
                    backing.take(left, sink: hub)
                    return ObjectStateBinding(kind: .longLived)
                }
                // A measure reads through until a render moves it.
                if !isMeasuring { backing.convert(sink: object.hub) }
                return ObjectStateBinding(kind: .longLived)
            }
            // The first holder drawn decides; a measure's binding is the
            // render's to confirm.
            if backing.bound == .provisional, !isMeasuring {
                bindToPlace(backing, storage: storage, key: key, object: object, isMeasuring: false)
            }
            return ObjectStateBinding(kind: .perValue)
        }
    }

    /// Binds `backing`, of an object made in the pass, to its place's box
    /// (``bindObjectState(at:to:key:in:isMeasuring:)``).
    private static func bindToPlace(
        _ backing: StateBacking<Value>, storage: StateStorage, key: StateStorage.StateKey,
        object: ObjectStateContext, isMeasuring: Bool
    ) {
        if isMeasuring {
            if object.adoptsPlace, let kept: StateBox<Value> = storage.existingStorage(for: key) {
                backing.bindProvisionally(to: kept)
            }
            return
        }
        let box = storage.placeBox(backing.box, at: key, adopting: object.adoptsPlace, from: object.predecessor)
        backing.bind(to: box)
        // After the storage has stamped the box: its sink is the object's
        // hub, so a write redraws every view drawn holding the object, not
        // only the place's.
        box.setInvalidationSink(object.hub)
    }
}

/// A property that needs only a *stable id* derived from its view's render
/// identity — not a full ``StateStorage`` slot — bound at render time.
///
/// `@FocusState` (in the higher-level `TUI` module, where the focus system
/// lives) uses this: it keeps its per-value focus mappings on the persistent
/// `FocusManager`, keyed by an id that must stay the same across frames so a
/// control's focusID and the "which value is focused?" reverse-lookup remain
/// stable. The id is derived from the owning view's identity + the property's
/// declaration order, exactly like a `StateBindable` slot key — and, for one
/// nested inside an app's `DynamicProperty`, a modifier or an enum's case,
/// from where it lies there (`NestedScope`). Public so a type in a module
/// layered above `TUIView` can participate in the same
/// property walk (`PropertyWalk`) that binds `@State`.
package protocol RenderIdentityBindable {
    /// Binds this property to a stable id derived from its view's render
    /// `path` and declaration `propertyIndex`. For a property nested inside
    /// another the view holds, `path` is followed by `::` and a code for
    /// where in the view that is, and `propertyIndex` is the property's
    /// position there.
    func bindRenderIdentity(path: String, propertyIndex: Int)
}
