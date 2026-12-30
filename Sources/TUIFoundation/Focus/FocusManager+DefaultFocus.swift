//  🖥️ TUI — A Terminal UI framework for Swift
//  FocusManager+DefaultFocus.swift
//
//  The focus manager's side of `.defaultFocus`: a store's declared initial
//  value, and applying it once, at the end of the pass its controls register.
//  Moved out of Focus.swift whole (the file's length).
//
//  Created by LAYERED.work
//  License: MIT

extension FocusManager {
    /// Declares a store's initial-focus value (from `.defaultFocus`), stamped
    /// with the current render generation.
    func setDefaultFocusValue(
        _ value: AnyHashable, priority: DefaultFocusEvaluationPriority, forStore store: String,
        identity: ViewIdentity = ViewIdentity(path: "defaultFocus"), stateStorage: StateStorage? = nil
    ) {
        if let stateStorage { self.stateStorage = stateStorage }
        // First-write-wins: a store that re-declares every frame keeps the
        // sequence it was first given, so the order two defaults resolve in is
        // the order they appear in the TREE rather than the order this frame
        // happened to reach them.
        if focusDefaultValues[store] == nil { defaultFocusSequence += 1 }
        let sequence = focusDefaultValues[store]?.sequence ?? defaultFocusSequence
        focusDefaultValues[store] = DefaultFocusDeclaration(
            value: value, priority: priority, sequence: sequence,
            generation: focusRenderGeneration, identity: identity)
    }

    /// Whether a store has a default focus that still wants to steal the initial
    /// focus this pass, so ``register(_:inSection:)`` can hold off the automatic
    /// first-focusable choice and let the default land directly (no transient
    /// focus on the wrong control).
    var hasUnresolvedDefaultFocus: Bool { focusDefaultValues.keys.contains { appliedDefaultFocus[$0] == nil } }

    /// The value each store's `.defaultFocus` names, for the stores whose
    /// default has not had its one shot yet (``hasUnresolvedDefaultFocus``):
    /// what a column the framework windows looks for among the rows it has not
    /// drawn (`StackBoundFocusSeek.swift`), so the control bound to it has
    /// registered by the time ``resolvePendingDefaultFocus()`` looks.
    var unresolvedDefaultFocusValues: [String: AnyHashable] {
        focusDefaultValues.filter { appliedDefaultFocus[$0.key] == nil }.mapValues(\.value)
    }

    /// Keeps `store`'s default unspent through this pass's end, for one more
    /// pass, if its control has not registered by then: an app's lazy stack
    /// asks it on the pass a default is declared, where no control bound to
    /// the store has registered yet, so where the store's controls are is not
    /// known and walking its rows for the default may be for nothing (a
    /// default on a search field beside a long log). By the next pass the
    /// controls drawn on this one say which column holds the store, and only
    /// that one walks (`StackBoundFocusSeek.swift`). Once per declaration: a
    /// second ask is refused, so a default naming no row is still spent.
    /// Returns whether it holds the default.
    func holdDefaultFocus(ofStore store: String) -> Bool {
        guard defaultFocusHolds.given[store] == nil, let identity = focusDefaultValues[store]?.identity else {
            return false
        }
        defaultFocusHolds.given[store] = identity
        defaultFocusHolds.held.insert(store)
        return true
    }

    /// Keeps `store`'s default unspent through this pass's end, as
    /// ``holdDefaultFocus(ofStore:)`` does, on every pass an app's lazy stack
    /// is still searching its rows for the control bound to it
    /// (`StackBoundFocusSeek.swift`). Asked again on each.
    func keepHoldingDefaultFocus(ofStore store: String) {
        defaultFocusHolds.held.insert(store)
    }

    // Owner's ruling O-13 (a), 2026-11-21: re-apply neither priority on a render (until then
    // `.userInitiated` re-applied its default on every pass). Probe:
    // Tools/SwiftUIProbes/Default focus priority (H-70)/. Far rows: DEFAULTFOCUS-FAR.
    /// Applies each store's declared default focus — the initial focus, after
    /// which the user is in control, at either priority. Called from
    /// ``endRenderPass()`` once every `.focused` binding for the frame has
    /// registered.
    ///
    /// Neither priority is re-applied on a later pass: SwiftUI, measured on
    /// macOS 15, re-applies neither on a render, and Tab, a click or a
    /// `@FocusState` write keeps the focus where it put it.
    ///
    /// A default is a one-shot: it is consumed on the first pass
    /// it is declared, whether or not its target has a bound control yet. If the
    /// target is present it takes focus; if it is not (a conditionally-shown
    /// control, or a row an app's lazy stack has not made) the shot is spent and
    /// the automatic first-focusable stands — so the default never lies in wait
    /// to yank focus off the user's later choice. A row a column the framework
    /// windows has not drawn is present: on that pass the column looks for the
    /// row bound to the default's value and draws it
    /// (`StackBoundFocusSeek.swift`), as the column drawn
    /// whole would have drawn it.
    /// **Two live declarations resolve to ONE focus, in a defined order.** There
    /// is a single `focusedID` for the app, so applying every declaration meant
    /// the last one applied simply won — and the loop walked a `Dictionary`,
    /// whose order over `String` keys is seeded per process, so *which* one won
    /// changed from launch to launch. The losers were not merely ignored either:
    /// each was focused and then unfocused in turn, firing a spurious
    /// `onFocusReceived`/`onFocusLost` pair on a control the user never reached.
    ///
    /// The order is `.userInitiated` before `.automatic` (that is what the
    /// priority means), then declaration order — so of two ordinary defaults the
    /// one earlier in the tree wins, every run.
    ///
    /// Every declaration still SPENDS its shot on the pass it is seen,
    /// including the ones that did not win: that is the one-shot rule above, and
    /// leaving a shot unspent would let it fire later and yank focus off the
    /// user's own choice.
    ///
    /// The one exception: a default an app's lazy stack asked to hold
    /// (``holdDefaultFocus(ofStore:)``) whose control has not registered is
    /// kept for the next pass, once, and with it every default after it in
    /// that order, so the order still decides which wins. Returns whether it
    /// kept one: the first control then waits too, so the focus goes straight
    /// to the default's row a pass later, with no frame on another control.
    func resolvePendingDefaultFocus() -> Bool {
        var applied = false
        defer { defaultFocusHolds.held.removeAll() }
        for (store, declaration) in focusDefaultValues.sorted(by: DefaultFocusDeclaration.precedes) {
            if !applied, appliedDefaultFocus[store] == nil, defaultFocusHolds.held.contains(store),
                focusBindings[store]?[declaration.value] == nil
            {
                return true
            }
            guard appliedDefaultFocus[store] == nil else { continue }
            appliedDefaultFocus[store] = declaration.identity
            guard !applied, let binding = focusBindings[store]?[declaration.value] else { continue }
            // `focus(id:)` fires the old element's onFocusLost and the new one's
            // onFocusReceived (and no-ops if it is already focused).
            focus(id: focusTarget(of: binding))
            applied = true
        }
        return false
    }

    /// Drops `@FocusState` registry entries whose control did not render this
    /// pass — keeping the maps bounded to the working set — while retaining this
    /// pass's entries for the next frame's body-top reads. A default whose scope
    /// vanished loses its applied-flag, so re-presenting the scope re-applies it.
    func pruneFocusRegistry() {
        // A value set for a control that never came: kept through the pass it
        // was set in and the next, then dropped, so it cannot take the focus
        // from the user's own choice later.
        pendingFocusValues = pendingFocusValues.filter {
            $0.value.generation &+ 1 >= focusRenderGeneration || keptPendingFocusValues[$0.key] == $0.value.generation
        }
        keptPendingFocusValues.removeAll(keepingCapacity: true)
        for (store, var map) in focusBindings {
            map = map.compactMapValues { binding in
                var binding = binding
                binding.keepOnly(generation: focusRenderGeneration)
                return binding.controls.isEmpty ? nil : binding
            }
            if map.isEmpty { focusBindings[store] = nil } else { focusBindings[store] = map }
        }
        for (store, declaration) in focusDefaultValues
        where declaration.generation != focusRenderGeneration {
            focusDefaultValues[store] = nil
            if stateStorage?.isLiveThisPass(declaration.identity) != true {
                appliedDefaultFocus[store] = nil
                defaultFocusHolds.given[store] = nil
            }
        }
        if !appliedDefaultFocus.isEmpty {
            appliedDefaultFocus = appliedDefaultFocus.filter { store, identity in
                focusDefaultValues[store] != nil || stateStorage?.isLiveThisPass(identity) == true
            }
        }
        if !defaultFocusHolds.given.isEmpty {
            defaultFocusHolds.given = defaultFocusHolds.given.filter { store, identity in
                focusDefaultValues[store] != nil || stateStorage?.isLiveThisPass(identity) == true
            }
        }
        // Where controls drew, on the same rule: one that did not render this
        // pass has no cached buffers left to drop either, the cache having
        // pruned its entries for the same reason.
        let currentGeneration = focusRenderGeneration
        var staleHandlers: [ObjectIdentifier] = []
        for (handlerID, entry) in focusIdentities where entry.generation != currentGeneration {
            staleHandlers.append(handlerID)
        }
        for handlerID in staleHandlers { focusIdentities.removeValue(forKey: handlerID) }
        if !staleHandlers.isEmpty { focusIdentitiesByID = nil }
        pruneFocusHandoffs()
    }

    /// Per-handler render identity record, keyed by `ObjectIdentifier(handler)`
    /// so steady-state registration hashes a pointer rather than a long path.
    ///
    /// It holds the handler, because the address is the key: a frame may walk
    /// the page more than once, and a handler that only an earlier walk filed
    /// can go before the next. Its address could then be given to another
    /// control's handler, whose record would replace this one's, and the
    /// focus, unable to find its control, would go to the first. The record
    /// goes when the frame ends without the control (`pruneFocusRegistry`),
    /// and the handler with it.
    struct FocusIdentityEntry {
        let handler: any Focusable
        let focusID: String
        let identity: ViewIdentity
        let generation: UInt64
        let drawnBelow: Bool
        let order: UInt64
    }

    /// Where the focused control last rendered, if anything holds the focus:
    /// what SwiftUI's `onKeyPress` asks to decide whether the focus is inside
    /// its view.
    package var focusedIdentity: ViewIdentity? {
        currentFocusedID.flatMap { focusIdentityEntry(for: $0)?.identity }
    }

    /// Where the control answering to `focusID` last rendered.
    func renderedIdentity(ofFocusID focusID: String) -> ViewIdentity? {
        focusIdentityEntry(for: focusID)?.identity
    }

    /// Last-registered identity entry for `focusID` across live handlers.
    private func focusIdentityEntry(for focusID: String) -> FocusIdentityEntry? {
        if focusIdentitiesByID == nil {
            var index: [String: ObjectIdentifier] = [:]
            index.reserveCapacity(focusIdentities.count)
            for (handlerID, entry) in focusIdentities {
                if let existingID = index[entry.focusID],
                    let existing = focusIdentities[existingID],
                    existing.order > entry.order
                {
                    continue
                }
                index[entry.focusID] = handlerID
            }
            focusIdentitiesByID = index
        }
        guard let handlerID = focusIdentitiesByID?[focusID] else { return nil }
        return focusIdentities[handlerID]
    }

    /// Records where `handler` (answering to `focusID`) rendered, and the cache
    /// holding what it drew.
    package func noteFocusIdentity(
        _ identity: ViewIdentity, for handler: Focusable, focusID: String, cachedIn cache: RenderCache?,
        drawnBelow: Bool = true
    ) {
        renderCacheHandle = cache?.handle
        focusIdentityOrder &+= 1
        let handlerID = ObjectIdentifier(handler)
        if focusIdentitiesByID != nil {
            if let previous = focusIdentities[handlerID], previous.focusID != focusID {
                focusIdentitiesByID = nil
            } else {
                focusIdentitiesByID?[focusID] = handlerID
            }
        }
        focusIdentities[handlerID] = FocusIdentityEntry(
            handler: handler, focusID: focusID, identity: identity, generation: focusRenderGeneration,
            drawnBelow: drawnBelow, order: focusIdentityOrder)
    }

    /// Drops the cached buffers that draw the control answering to `focusID`,
    /// whose focus state has just changed while its buffer has not.
    func invalidateCachedRender(of focusID: String?) {
        guard let focusID, let known = focusIdentityEntry(for: focusID) else { return }
        renderCacheHandle?.cache?.clearAffected(by: known.identity, includingDescendants: known.drawnBelow)
    }
}
