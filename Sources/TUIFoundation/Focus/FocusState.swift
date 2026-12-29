//  🖥️ TUI — A Terminal UI framework for Swift
//  FocusState.swift
//
//  SwiftUI-shaped declarative focus: the `@FocusState` property wrapper plus
//  the `.focused(_:)` / `.focused(_:equals:)` / `.defaultFocus(_:_:)` modifiers.
//
//  The value a `@FocusState` reflects is DERIVED from the persistent
//  `FocusManager`, not stored in the view: a `@FocusState` reads "which of my
//  bound controls currently holds focus?" and writing it moves focus. The
//  per-value → focusID mappings therefore live on the manager (which outlives
//  any frame's view structs), keyed by a stable store id the wrapper is handed
//  at render time (see `RenderIdentityBindable`). A `.focused(_:equals:)`
//  modifier forces its child's focusID (via `assignedFocusID`, consumed by
//  `FocusRegistration`) so both directions agree on the same id.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

// MARK: - Forced focusID environment

// Made `@usableFromInline` in module split step A3.
/// A focusID `.focused(_:equals:)` is offering, and which focusable has taken
/// it — ONE of them, not all of them.
///
/// The id used to go into the environment as a bare `String?`, which every
/// focusable below resolved for itself: `HStack { TextField; TextField }
/// .focused($field, equals: .credentials)` gave both fields the same id,
/// `FocusSection.register` silently dropped the duplicate, and the second field
/// became unreachable by Tab, arrows and pending-focus routing while both drew
/// the focused affordance and a blinking cursor. SwiftUI's modifier names ONE
/// focusable; this makes that true here — the first one to ask takes the id and
/// the rest fall back to their own.
///
/// Claiming is by identity and idempotent, so a control that resolves its
/// focusID more than once in a pass keeps the id it took the first time rather
/// than losing it to itself.
/// Unchecked because it lives in the environment and is only ever touched on
/// the render path, which is main-actor isolated — the same rationale as
/// ``VolatileReadTracker``.
///
/// `@usableFromInline`: the type of `EnvironmentValues.assignedFocusID`, which the
/// `@inlinable` `FocusRegistration.register(context:handler:focusID:)` reads.
@usableFromInline
package final class AssignedFocusID {
    // H-99, FOCUS-8.
    /// The id `.focused(_:equals:)` forces on its target: `"<prefix>-<path>"`
    /// of the place it was offered at, written out the first time it is asked
    /// for.
    ///
    /// Not before, because an offer is made on every measure as well as every
    /// render, and a measure never asks (``claim(_:)`` is render-only), while
    /// the path is the whole identity chain rendered into a string — 461 bytes
    /// for a field in Stress's `controls/focused`. Built up front, the measures'
    /// strings alone were 6% of that page's CPU.
    var id: String {
        if let resolvedID { return resolvedID }
        let id = place.map { "\(prefix)-\($0.path)" } ?? prefix
        resolvedID = id
        return id
    }

    /// The id once written out, or as given.
    private var resolvedID: String?

    /// What the id is written from when it was not given whole: the prefix,
    /// and the place whose path follows it.
    private let prefix: String
    private let place: ViewIdentity?

    /// Whose it is. `nil` until the first focusable renders below the modifier.
    private var claimant: ViewIdentity?

    /// The id the claimant registers under when it is not ``id``: its own
    /// `.focusID(_:)`, which ranks above the offer. The binding maps its value
    /// to this one, so a control the app named still answers to its
    /// `@FocusState`. `nil` while nothing has claimed, or the claimant took
    /// the offer as it is.
    package private(set) var claimantFocusID: String?

    /// The offer this one took the place of in the environment: an enclosing
    /// `.focused`'s, where this is one written below it, on the same control
    /// or inside a component the outer one is written on. `nil` for the
    /// outermost.
    private var replaced: AssignedFocusID?

    /// The offer below whose claimant claimed this one with it
    /// (``replacing(_:)``), and whose id this one's binding follows.
    private var claimedThrough: AssignedFocusID?

    /// How many value memos were recording where this offer was planted —
    /// `RenderContext.effectRecordingDepth` there — or `nil` for an offer
    /// nobody stamped, which is never inside the memo (``isPlanted(insideMemoAt:)``).
    ///
    /// The keyboard shortcut's carrier answers the same question the same way
    /// (`KeyboardShortcutAssignment`): whether the control claiming this offer
    /// may be stored by the memo now recording, with its registration made
    /// again on every hit.
    private var plantedAtEffectRecordingDepth: Int?

    package init(id: String) {
        resolvedID = id
        prefix = id
        place = nil
    }

    /// An offer of `"\(prefix)-\(place.path)"`, written out only if something
    /// asks for it.
    package init(prefix: String, place: ViewIdentity) {
        self.prefix = prefix
        self.place = place
    }

    // Module split step A3 left this out of line.
    /// The forced id if `identity` may use it — because nothing has taken it
    /// yet (in which case it now has), or because this identity already did.
    /// `nil` for every other focusable in the subtree.
    ///
    /// Render pass only. A measure pass must not claim: measuring is not
    /// presence (a candidate the layout later discards would otherwise take the
    /// id from the control that is actually drawn), and a measuring control
    /// resolves its persisted id anyway — which IS this id, for the claimant.
    ///
    /// Not `@usableFromInline`, though its type is: the
    /// `@inlinable` `FocusRegistration.register(context:handler:focusID:)` only
    /// asks whether an id is on offer. The claim is made out of line, by
    /// `FocusRegistration.persistFocusID(context:explicitFocusID:defaultPrefix:propertyIndex:)`.
    func claim(_ identity: ViewIdentity) -> String? {
        guard let claimant else {
            claimant = identity
            replaced?.claim(identity, through: self)
            return id
        }
        return claimant == identity ? id : nil
    }

    /// Notes that this offer took `outer`'s place in the environment, so the
    /// control that claims this one claims that one too, if nothing has yet:
    /// each `.focused` round a control names it, as in SwiftUI, where a
    /// component that binds a `@FocusState` of its own to its field can still
    /// be bound by the view that uses it. Without this the outer modifier
    /// bound its value to an id nothing registered: its state never read the
    /// value, and writing it moved no focus.
    func replacing(_ outer: AssignedFocusID?) {
        replaced = outer
    }

    /// Takes the claim `inner`'s claimant made on it, where nothing has
    /// claimed this offer: an earlier focusable below this modifier keeps it,
    /// as the first always does. Passed on up in turn.
    private func claim(_ identity: ViewIdentity, through inner: AssignedFocusID) {
        guard claimant == nil else { return }
        claimant = identity
        claimedThrough = inner
        replaced?.claim(identity, through: self)
    }

    /// Records that the claimant registers under `focusID`, its own declared
    /// id, rather than the one offered.
    func claimantDeclares(_ focusID: String) {
        claimantFocusID = focusID == id ? nil : focusID
    }

    /// The id the binding maps its value to: the one the claimant registers
    /// under.
    ///
    /// For an offer claimed through one below it, that is the id the one
    /// below is bound to: the control registers under one id, whichever of
    /// the offers it was given.
    var boundFocusID: String { claimedThrough?.boundFocusID ?? claimantFocusID ?? id }

    /// Records that this offer was planted where `depth` value memos were
    /// recording.
    func planted(atEffectRecordingDepth depth: Int) {
        plantedAtEffectRecordingDepth = depth
    }

    /// Whether this offer was planted inside the memo recording at `context`:
    /// the innermost of them, at the same depth, since an offer is always an
    /// ancestor of the control claiming it and the depth only grows down the
    /// tree.
    ///
    /// Inside it, a hit serves the modifier that planted the offer as well as
    /// the control that claimed it, so nothing is left on offer for another
    /// focusable to take, and the binding is made again with the control's
    /// registration (`FocusBindingRegistrar.registerReplay`). Above it, the
    /// offer is planted afresh on a served frame and nothing in the memo claims
    /// it. Nesting is answered conservatively, as the keyboard shortcut's
    /// carrier answers it: an offer planted between two nested memos declines
    /// for both.
    ///
    /// `@usableFromInline`: the `@inlinable`
    /// `FocusRegistration.register(context:handler:focusID:)` asks it.
    ///
    /// An offer that took another's place answers for that one as well, while
    /// its claimant would claim it too (``replacing(_:)``): a memo between the
    /// two modifiers, serving the control, would leave the outer one bound to
    /// an id nothing registered.
    @usableFromInline
    func isPlanted(insideMemoAt context: RenderContext) -> Bool {
        guard plantedAtEffectRecordingDepth == context.effectRecordingDepth else { return false }
        guard let replaced, replaced.claimant == nil || replaced.claimedThrough === self else { return true }
        return replaced.isPlanted(insideMemoAt: context)
    }
}

/// Offers of one id are alike to what is drawn below them, though each render
/// makes its own. Compared as the objects they are, no view inside a
/// `.focused(_:)` was ever kept, `.equatable()` or not: everything in it was
/// drawn again at every change beside it.
///
/// Who has claimed the offer is left out, and safely: a control that claims one
/// planted above a memo makes the memo decline
/// (`FocusRegistration.persistFocusID`), so nothing kept holds a claim, and no
/// control after it can take the id for want of one. Where it was planted is
/// left out for the same reason; only the claimant asks.
extension AssignedFocusID: _EnvironmentRenderComparing {
    private struct Offered: Hashable {
        let prefix: String
        let place: ViewIdentity?
    }

    package var renderProjection: (any Equatable)? { Offered(prefix: prefix, place: place) }
}

extension EnvironmentValues {
    private struct AssignedFocusIDKey: EnvironmentKey {
        static var defaultValue: AssignedFocusID? { nil }
    }

    // Made `@usableFromInline` in module split step A3.
    /// The focusID offered to the first focusable in the subtree, set by
    /// `.focused(_:equals:)` and claimed through ``FocusRegistration`` so the
    /// `@FocusState`-bound control — and only it — adopts the id the binding
    /// expects.
    ///
    /// `@usableFromInline`: the `@inlinable` `FocusRegistration.register(context:handler:focusID:)`
    /// reaches it.
    @usableFromInline
    package var assignedFocusID: AssignedFocusID? {
        get { self[AssignedFocusIDKey.self] }
        set { self[AssignedFocusIDKey.self] = newValue }
    }
}

// MARK: - Store

/// Reference-typed backing shared by a `@FocusState` and the
/// `.focused` / `.defaultFocus` modifiers bound to it (they capture it through
/// the projected ``FocusState/Binding``). Holds the stable `storeID` and the
/// `emptyValue` (the value meaning "nothing focused" — `false` for a `Bool`
/// binding, `nil` for an optional one); the value↔focusID mappings themselves
/// live on the ``FocusManager``.
package final class FocusStateStore<Value: Hashable> {
    /// Stable id derived from the owning view's render identity (set in
    /// ``FocusState/bindRenderIdentity(path:propertyIndex:)``). Empty until
    /// bound — a `@FocusState` never read or written before its view renders.
    package var storeID: String { get { _storeID } set { _storeID = newValue } }

    /// ``storeID``'s storage: private, under the `package` accessor
    /// (CONTRIBUTING.md, "Crossing a module boundary").
    private var _storeID = ""

    /// The value meaning "nothing focused".
    let emptyValue: Value

    /// Where it was last bound (``PlaceBoundIdentity``).
    var stamp = PlaceStamp<String>()

    /// The focus manager, wired by the `.focused` / `.defaultFocus` modifiers as
    /// they render, so event closures (which run with no environment) can still
    /// reach it.
    weak var focusManager: FocusManager?

    /// The manager from the environment this `@FocusState`'s view rendered in,
    /// filled by the property walk alongside the `@Environment` boxes.
    ///
    /// This used to be read live off `StateRegistration.activeEnvironment`,
    /// which meant the render path had to publish a task local around *every*
    /// body evaluation for the sake of this one fallback. Resolving it into the
    /// store instead costs one assignment on the views that actually have a
    /// `@FocusState`, and nothing at all on the ones that do not.
    weak var environmentManager: FocusManager?

    init(emptyValue: Value) {
        self.emptyValue = emptyValue
    }

    /// The manager to use: the render-wired one, or the active render
    /// environment's (so a read at body-top works before any modifier wired it).
    private var resolvedManager: FocusManager? {
        focusManager ?? environmentManager
    }

    /// The value whose bound control currently holds focus, or ``emptyValue``.
    var currentValue: Value {
        guard let erased = resolvedManager?.focusedValue(forStore: storeID),
            let value = erased as? Value
        else { return emptyValue }
        return value
    }

    /// Moves focus to the control bound to `newValue`, or relinquishes it when
    /// `newValue` is ``emptyValue``.
    func setValue(_ newValue: Value) {
        let erased: AnyHashable? = newValue == emptyValue ? nil : AnyHashable(newValue)
        resolvedManager?.setFocusValue(erased, forStore: storeID)
    }
}

// MARK: - @FocusState

/// A property wrapper that binds a view's state to whether a specific control
/// has keyboard focus.
///
/// Mirrors SwiftUI's `@FocusState`. Declare it as a `Bool` to track one
/// control, or as an optional `Hashable` to track which of several controls is
/// focused; bind controls with `.focused(_:)` / `.focused(_:equals:)`, and set
/// the initial focus with `.defaultFocus(_:_:)`.
///
/// ```swift
/// enum Field { case name, email }
///
/// struct SignUp: View {
///     @FocusState private var focus: Field?
///     var body: some View {
///         VStack {
///             TextField("Name", text: $name).focused($focus, equals: .name)
///             TextField("Email", text: $email).focused($focus, equals: .email)
///         }
///         .defaultFocus($focus, .name)
///     }
/// }
/// ```
@propertyWrapper
public struct FocusState<Value: Hashable>: RenderIdentityBindable {
    /// The shared backing.
    let store: FocusStateStore<Value>

    /// A focus state backed by `store`: a copy given a store of its own at a
    /// second place (``PlaceBoundIdentity``).
    private init(store: FocusStateStore<Value>) {
        self.store = store
    }

    /// The focused value — which bound control holds focus (or the empty
    /// value). Setting it moves focus.
    public var wrappedValue: Value {
        get { store.currentValue }
        nonmutating set { store.setValue(newValue) }
    }

    /// The binding passed to `.focused(_:)` / `.focused(_:equals:)` /
    /// `.defaultFocus(_:_:)`.
    public var projectedValue: Binding {
        // Cache the manager at body time (`$field` is projected while the active
        // environment is published) so an event closure capturing this binding
        // can still move focus even if the bound control did not render this
        // frame (windowed out) and so never wired the store itself.
        if store.focusManager == nil {
            store.focusManager = store.environmentManager
        }
        return Binding(store: store)
    }

    /// Creates a `Bool` focus state (default `false` — not focused).
    public init() where Value == Bool {
        store = FocusStateStore(emptyValue: false)
    }

    /// Creates an optional focus state (default `nil` — nothing focused).
    public init<T>() where Value == T?, T: Hashable {
        store = FocusStateStore(emptyValue: nil)
    }

    package func bindRenderIdentity(path: String, propertyIndex: Int) {
        store.storeID = "focusstate::\(path)::\(propertyIndex)"
    }

    /// The projected value of a ``FocusState`` — a handle the focus modifiers
    /// bind a control to.
    ///
    /// A property wrapper itself, as SwiftUI's is, so a child view can take
    /// its parent's focus state and bind its own controls to it:
    ///
    /// ```swift
    /// struct Fields: View {
    ///     @FocusState.Binding var focus: Field?
    ///     var body: some View {
    ///         TextField("Name", text: $name).focused($focus, equals: .name)
    ///     }
    /// }
    ///
    /// Fields(focus: $focus)   // in the parent, which owns the @FocusState
    /// ```
    @propertyWrapper
    public struct Binding {
        package let store: FocusStateStore<Value>

        /// The focused value (same as the wrapper's `wrappedValue`).
        public var wrappedValue: Value {
            get { store.currentValue }
            nonmutating set { store.setValue(newValue) }
        }

        /// The binding itself, so `$focus` on a `@FocusState.Binding` property
        /// passes it on down the hierarchy.
        public var projectedValue: Self { self }
    }
}

// MARK: - Modifiers

extension View {
    /// Binds this view's focus to a `Bool` `@FocusState`: it reads `true` while
    /// this view is focused, and setting it to `true`/`false` focuses/unfocuses
    /// the view.
    nonisolated public func focused(_ condition: FocusState<Bool>.Binding) -> some View {
        _FocusedModifier(content: self, store: condition.store, value: true)
    }

    /// Binds this view's focus to a `@FocusState` for a specific `value`: the
    /// state takes `value` while this view is focused, and setting the state to
    /// `value` focuses this view.
    nonisolated public func focused<Value: Hashable>(
        _ binding: FocusState<Value>.Binding, equals value: Value
    ) -> some View {
        _FocusedModifier(content: self, store: binding.store, value: value)
    }

    // Owner's ruling O-13 (a), 2026-11-21. Probe: Tools/SwiftUIProbes/Default focus priority (H-70)/.
    /// Sets the value a `@FocusState` should take when its focus scope first
    /// appears — the control bound to `value` receives the initial focus,
    /// overriding the automatic "first focusable" choice.
    ///
    /// It is applied once, at either priority, and then the user controls the
    /// focus: as in SwiftUI, no later render takes it
    /// back from where Tab, a click or a `@FocusState` write put it. Of two
    /// defaults that want the initial focus, a
    /// `.userInitiated` one wins.
    nonisolated public func defaultFocus<Value: Hashable>(
        _ binding: FocusState<Value>.Binding, _ value: Value,
        priority: DefaultFocusEvaluationPriority = .automatic
    ) -> some View {
        _DefaultFocusModifier(
            content: self, store: binding.store, value: value, priority: priority)
    }
}

// Owner's ruling O-13 (a), 2026-11-21. Probe: Tools/SwiftUIProbes/Default focus priority (H-70)/.
/// When `.defaultFocus(_:_:priority:)` is applied. Mirrors SwiftUI's
/// `DefaultFocusEvaluationPriority`.
///
/// Both set the initial focus once and then leave the user in control: neither
/// re-applies on subsequent renders, and tabbing into the region moves to its
/// first control rather than back to the default.
public enum DefaultFocusEvaluationPriority: Sendable {
    /// Set the initial focus once, then leave the user in control (default).
    case automatic
    /// As `.automatic`, and ahead of an `.automatic` default when both want
    /// the initial focus.
    case userInitiated
}

/// Forces the wrapped control's focusID (via ``EnvironmentValues/assignedFocusID``)
/// and registers the value↔focusID binding on the ``FocusManager`` each render.
nonisolated struct _FocusedModifier<Content: View, Value: Hashable>: View {
    let content: Content
    let store: FocusStateStore<Value>
    let value: Value

    @MainActor var body: some View { content }

    /// The offer of the forced id, `"focused-<path>"` — stable across frames
    /// (structural identity of this modifier), distinct per `.focused` usage —
    /// whose string is written out only if a render asks for it.
    @MainActor fileprivate func offer(_ context: RenderContext) -> AssignedFocusID {
        AssignedFocusID(prefix: "focused", place: context.identity)
    }
}

@MainActor extension _FocusedModifier: Renderable {
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        // A fresh offer per render: the claim is this render's, so the same
        // control takes the id again next frame rather than the offer staying
        // spent.
        let offer = self.offer(context)
        // Stamped with the memo nesting here, so the control that claims it
        // can tell whether the memo storing it stores this modifier too.
        offer.planted(atEffectRecordingDepth: context.effectRecordingDepth)
        // An enclosing `.focused`'s offer, which this one takes the place of:
        // the control that claims this one is that one's too.
        offer.replacing(context.environment.assignedFocusID)
        let env = context.environment.setting(\.assignedFocusID, to: offer)
        let buffer = TUIView.renderToBuffer(content, context: context.withDerivedEnvironment(env))
        // Bound after the content, to the id the control below registered
        // under: the offer, or its own `.focusID(_:)`, which outranks it. Bound
        // to the offer alone, a named control's state mapped its value to an
        // id nothing registered, so writing it focused nothing and reading it
        // never saw the control focused.
        FocusBindingRegistrar.bind(store: store, value: value, focusID: offer.boundFocusID, context: context)
        return buffer
    }
}

extension FocusBindingRegistrar {
    /// Registers this frame's value↔focusID binding for `.focused(_:equals:)`,
    /// and says what a value-memoizing ancestor may do about it.
    ///
    /// Shared by every modifier that binds a `@FocusState` to the control
    /// below it: `.focused`, and `.searchFocused`, which binds the search
    /// field a `.searchable` draws.
    @MainActor
    package static func bind<Value: Hashable>(
        store: FocusStateStore<Value>, value: Value, focusID: String, context: RenderContext
    ) {
        guard !context.isMeasuring, let manager = context.environment.focusManager else { return }
        // NOT under a dimmed backdrop. That render uses a throwaway
        // FocusManager, and `store.focusManager` is weak — so wiring it there
        // pointed the page's `@FocusState` at an object that dies with the
        // frame. Every subsequent write (a modal button's action setting
        // `focus = .email` to direct focus after dismissal) then resolved a nil
        // manager and silently did nothing: the store is what event closures
        // read, since the environment is out of reach outside a render.
        //
        // The binding is still recorded there, though the registrar binds
        // nothing into a backdrop's manager: the recorded entry is what scopes
        // a subtree stored from this render to the backdrop
        // (`RenderCache.EffectScope`), so it is never served to the live page
        // after the sheet goes, having told the live manager nothing. It is
        // `FocusRegistration`'s backdrop policy, not `.defaultFocus`'s decline:
        // declining would turn caching off above every unclaimed `.focused`
        // drawn through `isolatedForBackground()` — a `.dimmed()` card, a page
        // behind a sheet — on every frame, where a live memo above one filters
        // the throwaway-channel entry out and stores as it always did.
        //
        // Nor into a scratch manager (`suppressesAutoFocus`, focusing nothing
        // by itself): the one a lazy stack draws rows it does not show
        // against, to learn where the focus ring goes past its window or which
        // row binds a waiting value (`StackFocusReach`, `StackBoundFocusSeek`,
        // `StackWalkWindow`). Its registry is what such a probe reads, so the
        // binding is still made there below. Wired to it, the `@FocusState`
        // read the scratch's focus, none, until a live control wired it back:
        // a body that read it in between, the next row's as the stack built
        // it, saw nothing focused. The cache hid it, serving the row a frame
        // read before the probe; a frame drawn with nothing cached showed it.
        if !manager.isBackdrop, !manager.suppressesAutoFocus { store.focusManager = manager }
        register(store: store.storeID, value: AnyHashable(value), focusID: focusID, context: context)
        registerReplay(store: store, value: value, focusID: focusID, context: context)
    }

    /// Tells a value-memoizing ancestor that the binding is one a hit can
    /// simply make again, and records it while one is listening.
    ///
    /// A binding is per-frame presence: it carries the render generation, and
    /// `FocusManager.pruneFocusRegistry` drops one a pass did not renew. Over a
    /// focusable that never mattered, since the control that claims the offer
    /// declines the cache (`FocusRegistration.declareRegistration`). Over
    /// content nothing claims — a label that becomes a field when edited —
    /// nothing declined, so the first served frame lost the binding, and the
    /// app's `focus = value` from then on found no binding to turn into a focus
    /// intent: the field it revealed in the same action never took the focus.
    ///
    /// The offer is not replayed, and needs no replaying: a hit renders nothing
    /// below this modifier, so nothing is there to claim it. The next render
    /// that does reach the content plants a fresh one, as every render does.
    @MainActor
    private static func registerReplay<Value: Hashable>(
        store: FocusStateStore<Value>, value: Value, focusID: String, context: RenderContext
    ) {
        context.environment.volatileReadTracker?.recordReplayableEffect()
        guard let journal = context.recordingEffectJournal else { return }
        // Built only while a memo records, so the live path allocates no second
        // closure. Everything captured is a value, and the store's ID rather
        // than the store, for the reasons `_DefaultFocusModifier.declareReplay`
        // gives — nor does a hit re-wire `store.focusManager`, for the same
        // ones. The forced id is derived from the binding modifier's identity,
        // which a hit shares with the render that recorded it.
        let boundValue = AnyHashable(value)
        let storeID = store.storeID
        journal.append(
            EffectJournal.Entry(
                kind: Self.kind, channelToken: context.environment.keyChannelToken
            ) { replay in
                Self.register(store: storeID, value: boundValue, focusID: focusID, context: replay)
            })
    }
}

@MainActor extension _FocusedModifier: Layoutable {
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: modifiedContext(context))
    }

    /// The context the content is measured in: `context` with the focus
    /// identity this modifier assigns.
    fileprivate func modifiedContext(_ context: RenderContext) -> RenderContext {
        context.withDerivedEnvironment(
            context.environment.setting(\.assignedFocusID, to: offer(context)))
    }
}

/// Declares a store's initial-focus value on the ``FocusManager``; the actual
/// move happens at `endRenderPass`, once the target's `.focused` binding has
/// registered this frame (so there is no first-frame focus flash).
nonisolated struct _DefaultFocusModifier<Content: View, Value: Hashable>: View {
    let content: Content
    let store: FocusStateStore<Value>
    let value: Value
    let priority: DefaultFocusEvaluationPriority

    @MainActor var body: some View { content }
}

@MainActor extension _DefaultFocusModifier: Renderable {
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        declareDefaultFocus(context: context)
        return TUIView.renderToBuffer(content, context: context)
    }

    /// Declares this frame's default focus, and says what a value-memoizing
    /// ancestor may do about it.
    private func declareDefaultFocus(context: RenderContext) {
        guard !context.isMeasuring, let manager = context.environment.focusManager else { return }
        context.stateStorage?.markActive(context.identity)
        if manager.suppressesAutoFocus {
            context.environment.volatileReadTracker?.recordCoverableSideEffect()
            return
        }
        if !manager.isBackdrop {
            store.focusManager = manager
            DefaultFocusRegistrar.declare(
                value: AnyHashable(value), priority: priority, store: store.storeID,
                identity: context.identity, context: context)
        }
        declareReplay(context: context)
    }

    /// Tells a value-memoizing ancestor that the declaration is one a hit can
    /// simply make again, and records it while one is listening.
    ///
    /// A declaration is per-frame presence, exactly as a focus registration is:
    /// it carries the render generation, and `FocusManager.pruneFocusRegistry`
    /// drops one that was not renewed this pass — taking the store's
    /// applied-once flag with it when the declaring view has left the tree.
    /// Renewing it on a hit keeps the flag, which is what makes "apply once"
    /// mean once whether the subtree rendered or was served.
    private func declareReplay(context: RenderContext) {
        context.environment.volatileReadTracker?.recordReplayableEffect()
        guard let journal = context.recordingEffectJournal else { return }
        // Built only while a memo records, so the live path allocates no second
        // closure. Everything captured is a value, and the store's ID rather
        // than the store: a `@FocusState`'s backing is rebuilt with the view
        // struct holding it, while the id is what the manager keys by and is
        // derived from render identity, so it is the same string next frame.
        // Nothing re-wires `store.focusManager` on a hit either, and nothing
        // needs to — the owner's body runs above the boundary, or, for a
        // `@FocusState` inside the subtree, the store an event closure captured
        // is the one the render wired.
        let declaredValue = AnyHashable(value)
        let declaredPriority = priority
        let storeID = store.storeID
        let identity = context.identity
        journal.append(
            EffectJournal.Entry(
                kind: DefaultFocusRegistrar.kind, channelToken: context.environment.keyChannelToken
            ) { replay in
                DefaultFocusRegistrar.declare(
                    value: declaredValue, priority: declaredPriority, store: storeID,
                    identity: identity, context: replay)
            })
    }
}

@MainActor extension _DefaultFocusModifier: Layoutable {
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: context)
    }
}

// MARK: - Environment Resolution

// A focus binding reads a `FocusState` it does not hold: a row holding one
// compares equal to a row bound to another field. See `TypeWalk`.
extension FocusState.Binding: _ReadsItsSource {}
extension FocusState.Binding: _ComparedOpaquely {}

extension FocusState: EnvironmentResolvable {
    /// Hands this `@FocusState` the focus manager of the environment its view
    /// renders in — the same reflection pass that fills the `@Environment`
    /// boxes, for the same reason.
    ///
    /// Kept separate from the store's `focusManager` so the precedence the
    /// `.focused` / `.defaultFocus` modifiers rely on is unchanged: a
    /// modifier-wired manager still wins, which is what lets
    /// `isolatedForBackground()` hand a modal backdrop a different one.
    package func resolveEnvironment(_ environment: EnvironmentValues) {
        store.environmentManager = environment.focusManager
    }
}

// MARK: - Seeing Through the Wrapper (the READ direction)

// Probe: Tools/SwiftUIProbes/Modified groups (GROUP-WRAPPERS)/.
/// Names its content so a container asking for a z-index or an alignment guide
/// can look through this wrapper instead of stopping at it. It also hands on
/// the members of a group it is written on, each inside a copy of it, as
/// SwiftUI puts a modifier written on a group round each member.
@MainActor extension _FocusedModifier: ContentRewrapping {
    /// A copy of it round `view`, a member of the group it is written on.
    func rewrapping<V: View>(_ view: V) -> any View { rewrappingFormRow(view) }

    var wrappedContent: Content { content }

    /// Its content's context: the focus identity it assigns (``SingleContentWrapper/wrappedContentContext(_:)``).
    func wrappedContentContext(_ context: RenderContext) -> RenderContext? { modifiedContext(context) }
}

/// `.focused` written on a form row binds the control in the row the form lays
/// out, which keeps its place, as SwiftUI's form keeps a modified row.
@MainActor extension _FocusedModifier: FormRowRewrapping {
    func rewrappingFormRow<V: View>(_ row: V) -> any View {
        _FocusedModifier<V, Value>(content: row, store: store, value: value)
    }
}

// Probe: Tools/SwiftUIProbes/Modified groups (GROUP-WRAPPERS)/.
/// Names its content so a container asking for a z-index or an alignment guide
/// can look through this wrapper instead of stopping at it. It also hands on
/// the members of a group it is written on, each inside a copy of it, as
/// SwiftUI puts a modifier written on a group round each member.
@MainActor extension _DefaultFocusModifier: ContentRewrapping {
    /// A copy of it round `view`, a member of the group it is written on.
    func rewrapping<V: View>(_ view: V) -> any View { rewrappingFormRow(view) }

    var wrappedContent: Content { content }

    /// Its content is laid out in its own context (``SingleContentWrapper/wrappedContentContext(_:)``).
    func wrappedContentContext(_ context: RenderContext) -> RenderContext? { context }
}

// MARK: - Removal Transitions

/// Each draws its content unchanged, at its own identity, so a removal transition
/// written inside it plays — see `DrawsContentUnchanged`.
@MainActor extension _FocusedModifier: DrawsContentUnchanged {}
@MainActor extension _DefaultFocusModifier: DrawsContentUnchanged {}

extension FocusState: FrameworkDynamicProperty {}

/// Bound for each place a view value is drawn at, as `@Namespace` is: a copy
/// at a second place in one pass takes a store of its own, keyed by that
/// place, so a closure made in the first place's body moves the first
/// place's focus. Resolved after it (`EnvironmentResolvable`), into the
/// store the copy now holds.
extension FocusState: PlaceBoundIdentity {
    package static func bindRenderIdentity(
        at address: UnsafeMutableRawPointer, path: String, propertyIndex: Int, pass: UInt32
    ) -> Bool {
        let state = unsafe address.assumingMemoryBound(to: Self.self)
        let storeID = "focusstate::\(path)::\(propertyIndex)"
        let store = unsafe state.pointee.store
        if store.stamp.isSecondPlace(path, in: pass) {
            let own = FocusStateStore<Value>(emptyValue: store.emptyValue)
            own.storeID = storeID
            own.stamp.stamp(path, in: pass)
            unsafe state.pointee = FocusState(store: own)
            return true
        }
        store.storeID = storeID
        store.stamp.stamp(path, in: pass)
        return false
    }
}

// MARK: - Default Focus in a Form

// Probe: Tools/SwiftUIProbes/Form rows.
/// A default focus written on a form row goes around the row the form lays
/// out, which keeps its place, as SwiftUI's form keeps a row under the
/// modifiers measured.
@MainActor extension _DefaultFocusModifier: FormRowRewrapping {
    func rewrappingFormRow<V: View>(_ row: V) -> any View {
        _DefaultFocusModifier<V, Value>(content: row, store: store, value: value, priority: priority)
    }
}

extension FocusState: _BoundFromTheWalk {}
extension FocusState: _DecidedDuringTheWalk {}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension _FocusedModifier: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension _FocusedModifier: GridRowProviding where Content: GridRowProviding {}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension _DefaultFocusModifier: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension _DefaultFocusModifier: GridRowProviding where Content: GridRowProviding {}
