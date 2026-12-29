//  🖥️ TUI — A Terminal UI framework for Swift
//  FocusScope.swift
//
//  `.focusScope(_:)`, `.prefersDefaultFocus(_:in:)` and `ResetFocusAction`:
//  which control in a part of the screen should take the focus by default,
//  and putting it back there on request.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

// MARK: - Modifiers

extension View {
    /// Creates a focus scope that limits default focus preferences.
    ///
    /// Mirrors SwiftUI's `focusScope(_:)`. Pass the namespace to
    /// ``View/prefersDefaultFocus(_:in:)`` on the control inside that should
    /// take the focus by default, and to ``ResetFocusAction`` to put the focus
    /// back there:
    ///
    /// ```swift
    /// struct Settings: View {
    ///     @Namespace private var settings
    ///     @Environment(\.resetFocus) private var resetFocus
    ///
    ///     var body: some View {
    ///         VStack {
    ///             Toggle("Wrap lines", isOn: $wraps)
    ///             TextField("Name", text: $name)
    ///                 .prefersDefaultFocus(in: settings)
    ///             Button("Start over") { resetFocus(in: settings) }
    ///         }
    ///         .focusScope(settings)
    ///     }
    /// }
    /// ```
    ///
    /// - Parameter namespace: The namespace that scopes default focus
    ///   preferences.
    /// - Returns: A view that sets the namespace of descendants for default
    ///   focus.
    nonisolated public func focusScope(_ namespace: Namespace.ID) -> some View {
        _FocusScopeModifier(content: self, namespace: namespace)
    }

    /// Indicates that the view should receive focus by default for a given
    /// namespace.
    ///
    /// Mirrors SwiftUI's `prefersDefaultFocus(_:in:)`. The first focusable
    /// control in this view is the preferred one, within the namespace's
    /// ``View/focusScope(_:)`` — or the whole screen, where no view applies
    /// that scope.
    ///
    /// - **Initially:** on the frame the preference first appears, if nothing
    ///   holds the focus by then — at launch, when a sheet holding it is
    ///   presented, or later — the preferred control takes it, rather than the
    ///   first control on the screen or in the sheet. Where nothing held the
    ///   focus, it is drawn focused in that very frame. The focus manager's own
    ///   first-control choice does not count as holding it until something
    ///   happens to it: the user moves the focus, clicks or scrolls it, or
    ///   presses a key while it holds the focus, or the app or a
    ///   `.defaultFocus(_:_:priority:)` puts the focus somewhere. A focus put
    ///   somewhere that way is left alone. Once applied, the preference is
    ///   spent until its scope leaves the screen and comes back.
    /// - **On request:** ``ResetFocusAction`` moves the focus back to it.
    ///
    /// If several controls in one scope prefer it, the first in the tree wins.
    ///
    /// - Parameters:
    ///   - prefersDefaultFocus: Whether this view prefers to receive focus by
    ///     default. Default `true`.
    ///   - namespace: The namespace of the focus scope within which this view
    ///     prefers default focus.
    /// - Returns: A modified view that sets whether it prefers to be focused by
    ///   default.
    nonisolated public func prefersDefaultFocus(
        _ prefersDefaultFocus: Bool = true, in namespace: Namespace.ID
    ) -> some View {
        _PrefersDefaultFocusModifier(content: self, prefers: prefersDefaultFocus, namespace: namespace)
    }
}

// MARK: - ResetFocusAction

/// An action that asks the focus system to reevaluate default focus. Mirrors
/// SwiftUI's `ResetFocusAction`.
///
/// Read it with `@Environment(\.resetFocus)` and call it with the namespace
/// of a ``View/focusScope(_:)``:
///
/// ```swift
/// @Environment(\.resetFocus) private var resetFocus
///
/// Button("Start over") { resetFocus(in: settings) }
/// ```
public struct ResetFocusAction {
    /// The focus system it acts on, from the environment it was read in.
    private weak let focusManager: FocusManager?

    init(focusManager: FocusManager?) {
        self.focusManager = focusManager
    }

    /// Asks the focus system to reevaluate the default focus item.
    ///
    /// The focus system reevaluates default focus when the currently focused
    /// item is within the provided namespace's scope, or when nothing holds
    /// the focus: it moves to the control that prefers default focus there
    /// (``View/prefersDefaultFocus(_:in:)``), or to the scope's first control
    /// when none does. A focus elsewhere is left where it is. With no
    /// ``View/focusScope(_:)`` for the namespace, the scope is the whole
    /// screen.
    ///
    /// - Parameter namespace: The namespace of the ``View/focusScope(_:)``
    ///   within which to reevaluate default focus.
    @MainActor
    public func callAsFunction(in namespace: Namespace.ID) {
        focusManager?.resetFocus(in: namespace)
    }
}

extension EnvironmentValues {
    /// Call this to send the focus back to a scope's default control.
    /// Mirrors SwiftUI's `\.resetFocus`.
    ///
    /// See ``ResetFocusAction``.
    public var resetFocus: ResetFocusAction {
        ResetFocusAction(focusManager: focusManager)
    }
}

// MARK: - The registry

// Made `@usableFromInline` in module split step A3.
/// The focus scopes and default-focus preferences a pass declared, and which
/// of them have had their one initial say.
///
/// `@usableFromInline`: the `@inlinable` `FocusRegistration.register(context:handler:focusID:)`
/// reaches it.
@usableFromInline
final class FocusScopeRegistry {
    /// Where each scope rendered, this walk.
    private var scopes: [Namespace.ID: ViewIdentity] = [:]

    /// The preferred control of each namespace, this walk: the first claimed.
    private var preferences: [Namespace.ID: String] = [:]

    /// The namespaces of ``preferences``, in the order they were claimed —
    /// tree order, so the first of two preferences due at once wins.
    private var preferenceOrder: [Namespace.ID] = []

    /// Namespaces a `.prefersDefaultFocus` was rendered for this walk, before
    /// any control claimed it, mapped to the declaring view's identity.
    private var offered: [Namespace.ID: ViewIdentity] = [:]

    /// The last pass's scopes and preferences: what a ``ResetFocusAction``
    /// called between frames reads.
    private(set) var settledScopes: [Namespace.ID: ViewIdentity] = [:]
    private(set) var settledPreferences: [Namespace.ID: String] = [:]

    /// Namespaces seen on screen, whose initial preference has been applied
    /// or passed up, mapped to their declaring view's identity. Dropped when
    /// that view leaves the tree (not while it renders behind a modal backdrop).
    private var applied: [Namespace.ID: ViewIdentity] = [:]

    /// Whether the focus was dropped and nothing could be given it, so the
    /// manager still owes it, to the first control that can take it once there
    /// is one (`FocusManager.owedFocusSection(_:)`); and what held the focus as
    /// the last pass ended, which tells a focus dropped during the next pass's
    /// walk (a collapsing split view's divider) from one nothing held. Both set
    /// at the end of each pass (`FocusManager.noteFocusAtPassEnd(_:)`); beside
    /// ``autoFocusedID`` as the other records of the manager's own choices.
    var focusIsOwed = false
    var focusAtPassEnd: String?

    // B35.
    /// The control the focus manager focused by itself — the first of a
    /// section, the first left when the focus was dropped, or the neighbour an
    /// untouched choice recovers to when it leaves, at a pass's end or
    /// unregistered by the app (`FocusManager.focusRecovered(_:)`) — while nothing
    /// has happened to that focus since: not a focus anyone asked for, so a
    /// preference that comes due later may take its place.
    ///
    /// Kept across frames, and ended by the first real focus event: any move
    /// of the focus (`FocusManager.focusedID`'s `didSet`, which a Tab, a click
    /// on another control, an app's write and `.defaultFocus` all go through),
    /// an explicit focus of this very control (`FocusManager.focus(_:)`, a
    /// click on it), or any key offered to it
    /// (`FocusManager.noteInputToFocusedControl()`), or a press or wheel over it
    /// that a handler took (`FocusManager.notePointerInput(_:consumed:regions:)`),
    /// so the focus never moves from under someone typing or scrolling.
    var autoFocusedID: String?

    /// The focused control, once input has reached it since it took the focus
    /// (`FocusManager.noteInputToFocusedControl()`), until the focus moves on:
    /// a text control named here is mid-edit, and the pointer does not take the
    /// focus from it (`FocusManager.focusFollowingPointer(id:)`).
    var inputHeldID: String?

    /// The focus moved to `focusID`, by any path: whatever standing the
    /// control it left had, as chosen by the manager (``autoFocusedID``) or as
    /// reached by input (``inputHeldID``), ends.
    func focusMoved(to focusID: String?) {
        if focusID != autoFocusedID { autoFocusedID = nil }
        if focusID != inputHeldID { inputHeldID = nil }
    }

    /// Starts a walk: this walk's declarations replace the last walk's.
    func beginWalk() {
        scopes.removeAll(keepingCapacity: true)
        preferences.removeAll(keepingCapacity: true)
        preferenceOrder.removeAll(keepingCapacity: true)
        offered.removeAll(keepingCapacity: true)
    }

    func declareScope(_ namespace: Namespace.ID, at identity: ViewIdentity) {
        scopes[namespace] = identity
    }

    func noteOffer(_ namespace: Namespace.ID, at identity: ViewIdentity) {
        offered[namespace] = identity
    }

    // Made `@usableFromInline` in module split step A3.
    /// `@usableFromInline`: the `@inlinable` `FocusRegistration.register(context:handler:focusID:)`
    /// reaches it.
    @usableFromInline
    func declarePreference(_ namespace: Namespace.ID, focusID: String) {
        guard preferences[namespace] == nil else { return }
        preferences[namespace] = focusID
        preferenceOrder.append(namespace)
    }

    /// Whether the automatic first-control focus should wait for the end of
    /// the pass, because a scope or a preference that has not had its say yet
    /// is on screen: the preferred control then takes the focus directly,
    /// rather than the first control taking it and losing it in one frame.
    var holdsAutoFocus: Bool {
        scopes.keys.contains { applied[$0] == nil } || offered.keys.contains { applied[$0] == nil }
    }

    /// Whether `focusID` is the first control declared preferred this walk,
    /// in tree order, whose initial say is still due: the one ``endPass(isLive:)``
    /// would give the focus first. Where nothing holds the focus as it
    /// registers, it takes it then, rather than once the walk is done, so the
    /// frame it first appears in draws it focused.
    func isDuePreference(_ focusID: String) -> Bool {
        guard let first = preferenceOrder.first(where: { applied[$0] == nil }) else { return false }
        return preferences[first] == focusID
    }

    /// Ends the pass. Returns the preferred controls whose initial say is due,
    /// in tree order, and marks everything seen as having had it.
    func endPass(isLive: (ViewIdentity) -> Bool) -> [String] {
        let due = preferenceOrder.filter { applied[$0] == nil }.compactMap { preferences[$0] }
        var nextApplied = applied.filter { isLive($0.value) }
        for (namespace, identity) in scopes { nextApplied[namespace] = identity }
        for (namespace, identity) in offered where nextApplied[namespace] == nil { nextApplied[namespace] = identity }
        applied = nextApplied
        settledScopes = scopes
        settledPreferences = preferences
        return due
    }
}

// MARK: - FocusManager

extension FocusManager {
    /// Gives the initial focus to a preferred control whose scope appeared
    /// this pass, if nothing holds the focus but what the manager chose for
    /// itself — on this pass or an earlier one, untouched since (see
    /// ``FocusScopeRegistry/autoFocusedID``). Called by ``endRenderPass()``
    /// after `.defaultFocus` has had its say and before the first-focusable
    /// fallback.
    func resolveScopeDefaults() {
        let due = focusScopes.endPass { identity in
            self.stateStorage?.isLiveThisPass(identity) == true
        }
        guard pendingFocusID == nil, activeSectionIdentifier != resignedSectionID else { return }
        for focusID in due {
            guard currentFocusedID == nil || currentFocusedID == focusScopes.autoFocusedID else { return }
            guard canReceiveDefault(focusID) else { continue }
            focus(id: focusID)
        }
    }

    // B35.
    /// Input reached the focused control: a key offered to it, or taken by an
    /// `onKeyPress` on its way there, or a press or wheel over it that a
    /// handler took (``notePointerInput(_:consumed:regions:)``). From now on
    /// its focus counts as held, even where the manager chose it, so a
    /// preference that comes due later leaves it alone.
    package func noteInputToFocusedControl() {
        focusScopes.autoFocusedID = nil
        // And an edit it holds against a wandering pointer, if it takes text.
        focusScopes.inputHeldID = currentFocusedID
    }

    // B35.
    /// A mouse press or wheel that a handler took, over the control the
    /// manager focused by itself, is input that reached it, as a key offered to
    /// it is. A click on a control mostly focuses it, which ends the
    /// choice already (``focus(_:)``); a wheel scrolls a list without asking
    /// for the focus, so a scope that appeared later took the focus from under
    /// someone scrolling.
    ///
    /// "Over" is any region at the pointer that carries the control's focus
    /// id, whichever handler took the event — a row's button inside an
    /// automatically focused list is input to the list too. Only a press and a
    /// wheel: hovering is not input, and the rest of a held gesture follows a
    /// press that already was. A click elsewhere that moves no focus leaves the
    /// choice the manager's.
    ///
    /// - Parameters:
    ///   - event: The event, in the screen's coordinates, as dispatched.
    ///   - consumed: Whether a handler took it.
    ///   - dispatcher: The dispatcher it went through, holding the last
    ///     frame's regions.
    package func notePointerInput(_ event: MouseEvent, consumed: Bool, regions dispatcher: MouseEventDispatcher) {
        guard consumed, event.phase == .pressed || event.phase == .scrolled,
            let chosen = focusScopes.autoFocusedID,
            dispatcher.matchingRegions(at: event.x, y: event.y, includingWheelOnly: true)
                .contains(where: { $0.focusID == chosen })
        else { return }
        noteInputToFocusedControl()
    }

    /// Reevaluates default focus in `namespace`'s scope — see
    /// ``ResetFocusAction/callAsFunction(in:)``.
    func resetFocus(in namespace: Namespace.ID) {
        let scope = focusScopes.settledScopes[namespace]
        if let focused = focusedIdentity, let scope, focused != scope, !scope.isAncestor(of: focused) {
            return
        }
        if let preferred = focusScopes.settledPreferences[namespace], canReceiveDefault(preferred) {
            focus(id: preferred)
        } else if let scope, let first = firstFocusableID(inside: scope) {
            focus(id: first)
        }
    }

    /// Whether `focusID` is in this pass's ring, can take the focus, and is
    /// reachable from where the focus is: while a modal holds the keyboard,
    /// only its own controls are.
    private func canReceiveDefault(_ focusID: String) -> Bool {
        let candidates = activeModalSectionID.map { sections(presentedIn: $0) } ?? sections
        return candidates.contains { section in
            section.focusables.contains { $0.focusID == focusID && $0.canBeFocused }
        }
    }

    /// The first control in the ring that rendered inside `scope`, preferring
    /// the active section's.
    package func firstFocusableID(inside scope: ViewIdentity) -> String? {
        let ordered = (activeSection.map { [$0] } ?? []) + sections.filter { $0.id != activeSection?.id }
        let reachable = activeModalSectionID.map { modal in
            ordered.filter { presentationRoot(of: $0.id) == modal }
        } ?? ordered
        for section in reachable {
            for element in section.focusables where element.canBeFocused {
                guard let identity = renderedIdentity(ofFocusID: element.focusID) else { continue }
                if identity == scope || scope.isAncestor(of: identity) { return element.focusID }
            }
        }
        return nil
    }
}

// MARK: - The offer a preferring view makes

// Made `@usableFromInline` in module split step A3.
/// The preference `.prefersDefaultFocus(_:in:)` offers the first focusable
/// control below it, which claims it through `FocusRegistration` — the same
/// shape as `FocusHandoffOffer`, for the same reason: the preferred control's
/// focus id is its own, and only it knows it.
///
/// `@usableFromInline`: the `@inlinable` `FocusRegistration.register(context:handler:focusID:)`
/// reaches it.
@usableFromInline
final class PreferredFocusOffer {
    let namespace: Namespace.ID

    /// Whose it is. `nil` until the first focusable registers below the modifier.
    private var claimant: ViewIdentity?

    init(namespace: Namespace.ID) {
        self.namespace = namespace
    }

    // Made `@usableFromInline` in module split step A3.
    /// The namespace if `identity` may claim the preference — because nothing
    /// has yet, or because this identity already did. Render pass only.
    ///
    /// `@usableFromInline`: the `@inlinable` `FocusRegistration.register(context:handler:focusID:)`
    /// reaches it.
    @usableFromInline
    func claim(_ identity: ViewIdentity) -> Namespace.ID? {
        if let claimant, claimant != identity { return nil }
        claimant = identity
        return namespace
    }
}

/// Compared by the namespace, as ``AssignedFocusID`` is by its id: the control
/// that claims it is never kept.
extension PreferredFocusOffer: _EnvironmentRenderComparing {
    package var renderProjection: (any Equatable)? { namespace }
}

extension EnvironmentValues {
    private struct PreferredFocusOfferKey: EnvironmentKey {
        static var defaultValue: PreferredFocusOffer? { nil }
    }

    // Made `@usableFromInline` in module split step A3.
    /// The default-focus preference offered to the first focusable in the
    /// subtree, set by `.prefersDefaultFocus(_:in:)`.
    ///
    /// `@usableFromInline`: the `@inlinable` `FocusRegistration.register(context:handler:focusID:)`
    /// reaches it.
    @usableFromInline
    var preferredFocusOffer: PreferredFocusOffer? {
        get { self[PreferredFocusOfferKey.self] }
        set { self[PreferredFocusOfferKey.self] = newValue }
    }
}

// MARK: - The modifier views

/// Declares its scope each render, and draws its content unchanged at its own
/// identity — the identity the focus is tested against.
nonisolated struct _FocusScopeModifier<Content: View>: View {
    let content: Content
    let namespace: Namespace.ID

    @MainActor var body: Never {
        fatalError("_FocusScopeModifier renders via Renderable")
    }
}

@MainActor extension _FocusScopeModifier: Renderable {
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        if !context.isMeasuring { declare(context: context) }
        return TUIView.renderToBuffer(content, context: context)
    }

    /// Declares the scope, and journals the declaration so a served subtree
    /// makes it again: a scope is per-frame presence, like a focus section.
    private func declare(context: RenderContext) {
        context.stateStorage?.markActive(context.identity)
        let identity = context.identity
        let namespace = namespace
        FocusScopeRegistrar.declare(namespace, at: identity, context: context)
        context.environment.volatileReadTracker?.recordReplayableEffect()
        guard let journal = context.recordingEffectJournal else { return }
        journal.append(
            EffectJournal.Entry(
                kind: FocusScopeRegistrar.kind, channelToken: context.environment.keyChannelToken
            ) { replay in
                FocusScopeRegistrar.declare(namespace, at: identity, context: replay)
            })
    }
}

@MainActor extension _FocusScopeModifier: Layoutable {
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: context)
    }
}

/// The one declaration `.focusScope(_:)` makes, shared by the live render and
/// by a value memo replaying it — see `EffectJournal`.
enum FocusScopeRegistrar {
    static let kind = EffectJournal.Kind("focusScope")

    /// Refuses the throwaway managers, as every focus declaration does: a
    /// backdrop's scope is a picture of one.
    @MainActor
    static func declare(_ namespace: Namespace.ID, at identity: ViewIdentity, context: RenderContext) {
        guard let manager = context.environment.focusManager,
            !manager.isBackdrop, !manager.suppressesAutoFocus
        else { return }
        if let storage = context.stateStorage { manager.stateStorage = storage }
        manager.focusScopes.declareScope(namespace, at: identity)
    }
}

/// Puts a fresh ``PreferredFocusOffer`` in the environment on every render.
nonisolated struct _PrefersDefaultFocusModifier<Content: View>: View {
    let content: Content
    let prefers: Bool
    let namespace: Namespace.ID

    @MainActor var body: Never {
        fatalError("_PrefersDefaultFocusModifier renders via Renderable")
    }
}

@MainActor extension _PrefersDefaultFocusModifier: Renderable {
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        guard prefers, !context.isMeasuring else {
            return TUIView.renderToBuffer(content, context: context)
        }
        context.announceDefaultFocusPreference(in: namespace)
        // A fresh offer per render: the claim is this render's. The control
        // that claims it declines the memos (an offered declaration), so no
        // subtree holding the claim is ever served — which is also why this
        // needs no journal entry.
        let offer = PreferredFocusOffer(namespace: namespace)
        let env = context.environment.setting(\.preferredFocusOffer, to: offer)
        return TUIView.renderToBuffer(content, context: context.withDerivedEnvironment(env))
    }
}

extension RenderContext {
    /// Says that a control drawn below this context's view this walk will prefer the
    /// focus in `namespace` (`.prefersDefaultFocus(_:in:)`), so that no control
    /// drawn before it takes the focus by itself in the meantime
    /// (``FocusScopeRegistry/holdsAutoFocus``). What the modifier says as it draws;
    /// a container whose preferred control is not its first, a dialog's default
    /// button, says it before it draws any, so the controls before it do not take
    /// the focus for a frame.
    @MainActor
    package func announceDefaultFocusPreference(in namespace: Namespace.ID) {
        stateStorage?.markActive(identity)
        guard let manager = environment.focusManager, !manager.isBackdrop, !manager.suppressesAutoFocus else {
            return
        }
        if let storage = stateStorage { manager.stateStorage = storage }
        manager.focusScopes.noteOffer(namespace, at: identity)
    }
}

@MainActor extension _PrefersDefaultFocusModifier: Layoutable {
    /// Measures as its content, with no offer: a measure pass registers
    /// nothing, so nothing would claim it.
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        measureChild(content, proposal: proposal, context: context)
    }
}

// MARK: - Seeing Through the Wrappers (the READ direction)

// Probe: Tools/SwiftUIProbes/Modified groups (GROUP-WRAPPERS)/.
/// Each names its content so a container asking for a z-index or an alignment
/// guide can look through it instead of stopping at it. It also hands on the
/// members of a group it is written on, each inside a copy of it, as SwiftUI
/// puts a modifier written on a group round each member.
@MainActor extension _FocusScopeModifier: ContentRewrapping {
    /// A copy of it round `view`, a member of the group it is written on.
    func rewrapping<V: View>(_ view: V) -> any View { rewrappingFormRow(view) }

    var wrappedContent: Content { content }

    /// Its content is laid out in its own context (``SingleContentWrapper/wrappedContentContext(_:)``).
    func wrappedContentContext(_ context: RenderContext) -> RenderContext? { context }
}

@MainActor extension _PrefersDefaultFocusModifier: ContentRewrapping {
    /// A copy of it round `view`, a member of the group it is written on.
    func rewrapping<V: View>(_ view: V) -> any View { rewrappingFormRow(view) }

    var wrappedContent: Content { content }

    /// Its content is laid out in its own context (``SingleContentWrapper/wrappedContentContext(_:)``).
    func wrappedContentContext(_ context: RenderContext) -> RenderContext? { context }
}

// MARK: - Removal Transitions

/// Each draws its content unchanged, at its own identity, so a removal transition
/// written inside it plays — see `DrawsContentUnchanged`.
@MainActor extension _FocusScopeModifier: DrawsContentUnchanged {}
@MainActor extension _PrefersDefaultFocusModifier: DrawsContentUnchanged {}

extension MouseEventDispatcher {
    // B35.
    /// ``dispatch(_:)``, then ``FocusManager/notePointerInput(_:consumed:regions:)``:
    /// the app's mouse funnel in one call, so an event that reached the
    /// control the manager focused by itself ends that choice's standing.
    ///
    /// - Parameters:
    ///   - event: The event, in the screen's coordinates.
    ///   - focusManager: The manager whose automatic choice it may end.
    /// - Returns: Whether a handler consumed it, or a drag sent the pointer's
    ///   tooltip away: a frame is owed for either.
    @MainActor
    package func dispatch(_ event: MouseEvent, noting focusManager: FocusManager) -> Bool {
        let consumed = dispatch(event)
        focusManager.notePointerInput(event, consumed: consumed, regions: self)
        if event.phase == .dragged, pointerMovedSincePress, tooltipState?.notePointerDrag() == true { return true }
        return consumed
    }
}

// MARK: - In a Form

// Probe: Tools/SwiftUIProbes/Form rows.
/// A focus scope, or a preference for the default focus in one, written on a
/// form row goes around the row the form lays out, which keeps its place, as
/// SwiftUI's form keeps a row under the modifiers measured.
@MainActor extension _FocusScopeModifier: FormRowRewrapping {
    func rewrappingFormRow<V: View>(_ row: V) -> any View {
        _FocusScopeModifier<V>(content: row, namespace: namespace)
    }
}

@MainActor extension _PrefersDefaultFocusModifier: FormRowRewrapping {
    func rewrappingFormRow<V: View>(_ row: V) -> any View {
        _PrefersDefaultFocusModifier<V>(content: row, prefers: prefers, namespace: namespace)
    }
}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension _FocusScopeModifier: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension _FocusScopeModifier: GridRowProviding where Content: GridRowProviding {}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension _PrefersDefaultFocusModifier: ChildViewProvider where Content: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension _PrefersDefaultFocusModifier: GridRowProviding where Content: GridRowProviding {}
