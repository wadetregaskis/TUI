//  🖥️ TUI — A Terminal UI framework for Swift
//  FocusManagerRecovery.swift
//
//  Where focus goes when the focused control can no longer hold it, and the one
//  walk of the focus ring that answer shares with Tab. Beside `Focus.swift`, which
//  is at its file-length limit, and needing nothing private to it.
//
//  Created by Wade Tregaskis
//  License: MIT

extension FocusManager {
    /// The first focusable element strictly `direction` of `anchor` in `ring`, wrapping
    /// round once when `wrap` is set — the one walk behind both Tab and recovery, so
    /// "the next control" cannot mean two different things.
    ///
    /// Over the UNFILTERED ring, so an anchor that has itself stopped being focusable
    /// still has a position to walk from.
    static func nearestFocusable(
        in ring: [Focusable], from anchor: Int, _ direction: FocusDirection, wrap: Bool
    ) -> Focusable? {
        guard !ring.isEmpty, ring.indices.contains(anchor) else { return nil }
        let step = direction == .forward ? 1 : -1
        var index = anchor
        for _ in 1..<max(2, ring.count) {
            index += step
            if !ring.indices.contains(index) {
                guard wrap else { return nil }
                index = (index + ring.count) % ring.count
            }
            if index == anchor { return nil }
            if ring[index].canBeFocused { return ring[index] }
        }
        return nil
    }

    /// Where the end of a pass moves the keyboard when it dropped the focus and
    /// the section holding the keyboard has nothing to focus: the first section
    /// that has, for the auto-focus that follows to focus it. `nil` otherwise,
    /// and where nothing has.
    ///
    /// Only for a focus that was dropped — since the last pass ended, by the
    /// pass's own walk or by its end (`focusOnEntry`, what held it as the end
    /// began), or earlier with nowhere found for it then
    /// (``FocusScopeRegistry/focusIsOwed``) — never for one nothing ever held,
    /// and never away from a modal section. A
    /// section that leaves the tree hands the keyboard to the first one left,
    /// and when that one has nothing to focus, nor anything else then, nothing
    /// held the focus from then on, though controls came back: a split view's
    /// focused divider, gone as its columns collapsed into a stack of text, was
    /// back when they widened again with nothing focused.
    func owedFocusSection(_ focusOnEntry: String?) -> String? {
        guard focusOnEntry != nil || focusScopes.focusAtPassEnd != nil || focusScopes.focusIsOwed,
            currentFocusedID == nil, !suppressesAutoFocus, !activeSectionIsModal,
            let activeID = activeSectionIdentifier,
            section(id: activeID)?.focusables.contains(where: \.canBeFocused) != true
        else { return nil }
        return sectionIDs.first { id in
            !passiveSectionIDs.contains(id) && section(id: id)?.focusables.contains(where: \.canBeFocused) == true
        }
    }

    /// Notes, as a pass ends, where the focus is and whether it is owed (see
    /// ``owedFocusSection(_:)``): dropped since the last pass ended, or owed
    /// then, and held by nothing now.
    func noteFocusAtPassEnd(_ focusOnEntry: String?) {
        let dropped = focusOnEntry != nil || focusScopes.focusAtPassEnd != nil
        focusScopes.focusIsOwed = currentFocusedID == nil && (focusScopes.focusIsOwed || dropped)
        focusScopes.focusAtPassEnd = currentFocusedID
    }

    /// A control that focus recovery chose, and the section it is registered in, which
    /// is not the active one when a handoff names a control elsewhere.
    struct RecoveryTarget {
        let element: Focusable
        let sectionID: String
        // B35.
        /// Whether the focus it takes over was the manager's own untouched
        /// choice (``FocusScopeRegistry/autoFocusedID``), so the neighbour it
        /// recovers to is the manager's choice too. A handoff never is:
        /// the app named it.
        var isAutomatic = false
    }

    /// Where focus goes when the element `droppedID` can no longer hold it.
    ///
    /// Its handoff first (`.focusHandoff(_:_:)`, followed along a chain: see
    /// ``handoffTarget(from:)``), then its neighbour in the active section's ring
    /// (``neighbourTarget(after:)``). `nil` when neither gives anything; the caller
    /// then falls back to the section's first focusable. `.defaultFocus` is resolved
    /// by the caller, ahead of whatever this returns.
    func recoveryTarget(after droppedID: String) -> RecoveryTarget? {
        if let handoff = handoffTarget(from: droppedID) { return handoff }
        guard let section = activeSection, let neighbour = neighbourTarget(after: droppedID) else { return nil }
        return RecoveryTarget(
            element: neighbour, sectionID: section.id, isAutomatic: focusScopes.autoFocusedID == droppedID)
    }

    // B35.
    /// Focuses `target`, which recovery chose for a focus that was dropped: as
    /// the manager's own choice where the focus it takes over was one
    /// (``RecoveryTarget/isAutomatic``), so it stays nobody's until something
    /// happens to it, and as an explicit focus otherwise.
    ///
    /// ``unregister(_:)``'s recovery. The end of a pass makes the same choice
    /// inline; unregister used to focus explicitly whatever it recovered to, so
    /// an app unregistering the untouched first control left its neighbour
    /// counting as held where a pass's end left it the manager's. The automatic
    /// move also leaves a pending focus intent standing, as every automatic
    /// move does (``focusPreservingPendingIntent(_:automatically:)``).
    func focusRecovered(_ target: RecoveryTarget) {
        if target.isAutomatic {
            focusPreservingPendingIntent(target.element, automatically: true)
        } else {
            focus(target.element)
        }
    }

    /// The neighbour of `droppedID` in the active section's ring: the next
    /// focusable, else the previous — never round the end, which would send a
    /// control at the bottom of a dialog to its top.
    ///
    /// A control still registered this pass (a disabled `Button`) walks from where it
    /// stands. One that has LEFT this pass's ring (removed, `.hidden()`, or a disabled
    /// `.focusable()`, which does not register at all) walks from where it stood in
    /// last frame's ring, carried into this one by ``departedPosition(of:in:)``. Without
    /// that it had nowhere to walk from and went to the section's first focusable, so
    /// the two ways of being disabled sent the keyboard to different places.
    ///
    /// `nil` when the control is in neither ring, when nothing of the ring it left is
    /// still here (``departedPosition(of:in:)``), or when nothing in the section can
    /// take the focus.
    private func neighbourTarget(after droppedID: String) -> Focusable? {
        guard let ring = activeSection?.focusables else { return nil }
        if let anchor = ring.firstIndex(where: { $0.focusID == droppedID }) {
            return Self.nearestFocusable(in: ring, from: anchor, .forward, wrap: false)
                ?? Self.nearestFocusable(in: ring, from: anchor, .backward, wrap: false)
        }
        // The same rule as the walk above, from a position BETWEEN two elements rather
        // than on one: the first focusable at or after it, else the last one before it.
        guard let position = departedPosition(of: droppedID, in: ring) else { return nil }
        return ring[position...].first(where: \.canBeFocused)
            ?? ring[..<position].last(where: \.canBeFocused)
    }

    /// Records that section `id` is being activated over `leaving`: the section
    /// `deactivateSection(id:)` reverts to, and `leaving`'s ring as last frame
    /// drew it (``ringBeforeActivation``), for a control that leaves it while
    /// `id` holds the keyboard.
    func recordActivation(of id: String, over leaving: String) {
        sectionRevertTarget[id] = leaving
        ringBeforeActivation[leaving] = previousSections.first { $0.id == leaving }?.focusables.map(\.focusID)
        sweepSectionTablesIfGrown()
    }

    // HUNT-ESCAPE.
    /// Where a control that has left `ring` would stand in it: just after the nearest
    /// control that stood BEFORE it in last frame's ring and is still here, or at the
    /// top when none is.
    ///
    /// Anchored on what came before rather than after, so a control that an `if`/`else`
    /// swapped for another (which has a focus id of its own) lands on its replacement:
    /// the replacement sits between the same two neighbours. `nil` when last frame's
    /// ring for the active section did not hold the control either.
    ///
    /// Where last frame's ring lacks it, the ring the section had when another was
    /// activated over it (``ringBeforeActivation``): a control a menu's item removed,
    /// or the content of a `.contextMenu`, which registers nothing while its menu is
    /// open, left the section's ring then, not last frame.
    ///
    /// `nil` too where NONE of that ring's controls is still here: new content in
    /// the old's place (an app's page opened from its menu), whose focus the end of
    /// the pass then chooses as for a window's first content — its first control
    /// that takes the focus by itself, not a search field
    /// (``AutomaticFocusDeclining``). With nothing to anchor on, the walk could
    /// only start at the top, and the top of a searchable page is its field: the
    /// Example's Lists page, opened from its menu, started in its search field,
    /// which took the first Escape. The same choice
    /// ``chooseFocusAfresh()`` asks for, found here without being asked.
    private func departedPosition(of droppedID: String, in ring: [Focusable]) -> Int? {
        let lastRing = previousSections.first(where: { $0.id == activeSectionIdentifier })?.focusables.map(\.focusID)
        let ringBefore = activeSectionIdentifier.flatMap { ringBeforeActivation[$0] }
        guard let lastRing = [lastRing, ringBefore].lazy.compactMap({ $0 }).first(where: { $0.contains(droppedID) }),
            let lastAnchor = lastRing.firstIndex(of: droppedID)
        else { return nil }
        // One pass over this ring rather than a search per survivor: a windowed list
        // can register a long ring, and this runs on every focus loss in one.
        var positions: [String: Int] = [:]
        for (index, element) in ring.enumerated() where positions[element.focusID] == nil {
            positions[element.focusID] = index
        }
        let survivor = lastRing[..<lastAnchor].reversed().lazy.compactMap { positions[$0] }.first
        if let survivor { return survivor + 1 }
        return lastRing[(lastAnchor + 1)...].contains { positions[$0] != nil } ? 0 : nil
    }
}

// MARK: - Handoffs

extension FocusManager {
    // Made `@usableFromInline` in module split step A3.
    /// Records that the control `focusID` hands its focus to the control bound to
    /// `value` in the `@FocusState` store `store` when it can no longer hold it.
    ///
    /// Called by `FocusRegistration.register` for a control under
    /// `.focusHandoff(_:_:)`, on the render pass only and only where the control
    /// itself registered, so a control that stops registering stops declaring.
    ///
    /// `@usableFromInline`: the `@inlinable` `FocusRegistration.register(context:handler:focusID:)`
    /// reaches it.
    @usableFromInline
    func registerFocusHandoff(from focusID: String, store: String, value: AnyHashable) {
        focusHandoffs[focusID] = FocusHandoff(store: store, value: value, generation: focusRenderGeneration)
    }

    /// Drops the handoffs this pass did not declare.
    ///
    /// Called at the END of the pass, from `pruneFocusRegistry()`, which runs after
    /// `endRenderPass` has recovered the focus. So a control that stopped rendering
    /// this pass is still recovered by the handoff it declared last frame, and
    /// nothing older than that survives.
    func pruneFocusHandoffs() {
        guard !focusHandoffs.isEmpty else { return }
        focusHandoffs = focusHandoffs.filter { $0.value.generation == focusRenderGeneration }
    }

    /// Where the handoffs send the focus of `droppedID`, following the chain.
    ///
    /// Start from the control that lost the focus and take its target. If that
    /// target cannot take the focus (unfocusable, not registered this pass, or
    /// outside a modal active section), take THAT control's own handoff, and so on.
    /// Stop at the first control that can take the focus, or `nil` at a control with
    /// no handoff, a value bound to nothing, or a control already visited — ◀ and ▶
    /// naming each other while both are disabled is a cycle of two, not a hang.
    ///
    /// The chain is followed, not one hop, on purpose: a declaration keeps meaning "go
    /// there" when its target is itself disabled, and the cycle check is what makes
    /// that safe. The neighbour rule the caller falls back to is walked from
    /// `droppedID`, never from the end of the chain.
    ///
    /// Never calls `focus(id:)`, so an absent target never becomes a pending intent
    /// that would snatch the focus back when it next renders.
    private func handoffTarget(from droppedID: String) -> RecoveryTarget? {
        var visited: Set<String> = [droppedID]
        var sourceID = droppedID
        while let handoff = standingHandoff(from: sourceID),
            let binding = focusBindings[handoff.store]?[handoff.value],
            let targetID = controlsShown(of: binding).first(where: { !visited.contains($0.focusID) })?.focusID
        {
            visited.insert(targetID)
            if let target = handoffLanding(targetID) { return target }
            sourceID = targetID
        }
        return nil
    }

    /// The handoff `focusID` stands by during this pass.
    ///
    /// A control registered this pass stands by what it declared this pass, and by
    /// nothing if it stopped declaring: last frame's entry is still on the manager
    /// until the pass is pruned, and must not outlive its withdrawal. A control that
    /// is not registered stands by whatever it declared last, which after pruning can
    /// only be its last rendered frame.
    private func standingHandoff(from focusID: String) -> FocusHandoff? {
        guard let handoff = focusHandoffs[focusID] else { return nil }
        if handoff.generation == focusRenderGeneration { return handoff }
        let isRegistered = sections.contains { $0.focusables.contains { $0.focusID == focusID } }
        return isRegistered ? nil : handoff
    }

    /// `focusID` as a place a handoff may land: registered this pass, focusable, and
    /// not outside the active section while that section is modal.
    ///
    /// The modal rule rarely bites, because the page under a modal renders into a
    /// throwaway manager and is not in this ring at all. It covers the sections this
    /// manager does hold beside a modal one.
    private func handoffLanding(_ focusID: String) -> RecoveryTarget? {
        for section in sections {
            guard let element = section.focusables.first(where: { $0.focusID == focusID }) else { continue }
            let crossesModal = activeModalSectionID.map { presentationRoot(of: section.id) != $0 } ?? false
            return element.canBeFocused && !crossesModal
                ? RecoveryTarget(element: element, sectionID: section.id) : nil
        }
        return nil
    }
}
