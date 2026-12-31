//  🖥️ TUI — A Terminal UI framework for Swift
//  FocusManagerPresentedSection.swift
//
//  How a presented surface keeps its focus section active from frame to frame
//  without taking the focus back from a surface presented on top of it. The
//  transition itself lives in `Focus.swift`, beside the focus state it moves.
//
//  Created by Wade Tregaskis
//  License: MIT

extension FocusManager {
    /// Activates a presented surface's focus section — a sheet's, an alert's, a
    /// popover's, an open menu's — which its presenter asks for on EVERY frame
    /// the surface is up.
    ///
    /// `activateSection(id:focusBoundary:)` is a transition, not an assertion:
    /// it remembers the section it leaves, drops the focus, and restores this
    /// section's memory. Asked for every frame, that is harmless only while this
    /// section is already the active one — true of a single presentation, and
    /// false the moment a second surface is presented from INSIDE the first: an
    /// alert confirming a button in a sheet, a sheet or menu opened in a
    /// popover. The outer presenter renders first. It found the inner surface's
    /// section active from the frame before and transitioned back to itself;
    /// its section had not been re-populated yet this pass, so nothing was
    /// restored and the focus went to nil. The inner presenter then transitioned
    /// back again, and its first control re-registered into that empty focus and
    /// took it. Tab inside the inner surface could never leave its first
    /// control, a text field in it was torn down and restarted every frame,
    /// dismissing it left the outer surface on its FIRST control rather than
    /// the one that opened it, and each transition's `onFocusChange` asked for
    /// another frame, so the loop never idled while both were up.
    ///
    /// Not "activate once, on presentation", which is how `NavigationStack`
    /// answers the same defect on a push. A presenter has no reliable "just
    /// presented": one whose binding turned true while an alert on the same view
    /// was up rendered into that alert's throwaway backdrop focus manager, and
    /// must claim the real one on the frame the alert goes. So everything
    /// holding the active section is still overridden, as before — a presented
    /// surface owns the focus — EXCEPT a surface presented on top of this one,
    /// directly or through a chain of surfaces each presented from inside the
    /// last. That surface hands the focus back down itself when it is dismissed
    /// (`deactivateSection(id:)` reverts to exactly the section it was activated
    /// over), so taking it back here is only ever wrong.
    ///
    /// ## Only through presented surfaces
    ///
    /// The chain is `sectionRevertTarget`, walked down from the active section —
    /// but that table records EVERY activation, not only presentations: Tab
    /// cycling between sections and a `NavigationStack` push write it too.
    /// Followed through those, a Tab that wrapped out of a screen pushed inside a
    /// sheet onto a control beside the sheet's presenter left a chain leading
    /// back to the sheet, the sheet stopped reclaiming its section, and the focus
    /// stayed behind the modal for good. So the walk passes only through sections
    /// that were marked modal, which every presenter does every frame, and stops
    /// at the first that was not.
    ///
    /// Marked on the PREVIOUS frame (``previousModalSectionIDs``): the surface on
    /// top renders later in this pass than its presenter, so its mark for this
    /// frame does not exist yet. One that left the tree without being dismissed
    /// is dropped by `endRenderPass` as a vanished active section, and this
    /// presenter reclaims the section on the next frame if that fallback chose
    /// another.
    ///
    /// ## Sections drawn inside it
    ///
    /// Nor is a section drawn inside this surface's content taken back — a
    /// navigation stack's pushed screen, a split view's column, a
    /// `.focusSection` (``isDrawn(_:inside:)``). Those are this surface's own,
    /// and were taken back on every frame: a push in a sheet left the focus on
    /// the sheet's resize stop, and Tab never reached a column of a split view
    /// in one.
    package func activatePresentedSection(id: String) {
        if let active = activeSectionIdentifier, active != id, isDrawn(active, inside: id) { return }
        if let active = activeSectionIdentifier, active != id {
            // Bounded by the table's size rather than by reaching a root: the
            // table is pruned only on dismissal, and nothing stops it holding a
            // cycle of modal sections an unbounded walk would never leave.
            // Climb non-modal child sections to their enclosing modal so a
            // sibling modal opened over a child `.focusSection` still yields.
            var section = enclosingPreviousModal(from: active)
            var remaining = sectionRevertTarget.count
            while remaining > 0, previousModalSectionIDs.contains(section),
                let below = sectionRevertTarget[section]
            {
                if below == id || isDrawn(below, inside: id) { return }
                section = enclosingPreviousModal(from: below)
                remaining -= 1
            }
        }
        isYieldingToPresentation = true
        defer { isYieldingToPresentation = false }
        activateSection(id: id, revertsClickFocus: true)
    }

    /// Runs `action` once, at the end of the first frame after which nothing
    /// presented over the page holds the keyboard: the focus is back where it
    /// was, or wherever what was presented put it. For a control told it lost
    /// the focus while ``isYieldingToPresentation``, which hears nothing more
    /// if the focus never comes back to it.
    package func whenPresentationsClose(_ action: @escaping () -> Void) {
        afterPresentations.append(action)
    }

    /// Runs what ``whenPresentationsClose(_:)`` was given, if they have.
    func runAfterPresentations() {
        guard !afterPresentations.isEmpty, !activeSectionIsModal else { return }
        let actions = afterPresentations
        afterPresentations = []
        for action in actions { action() }
    }

    /// The focus section of the presented surface holding the keyboard — a
    /// sheet's, an alert's, a dialog's, a popover's, an open menu's — looking
    /// through `section` where that is the active one, activated over it (the
    /// toasts' buttons, focused over a sheet); `nil` while none is up.
    ///
    /// Marked modal this frame or the last (``previousModalSectionIDs``): a
    /// surface presented from a toolbar marks itself later in the walk than
    /// the toasts ask, and one dismissed has already handed the active section
    /// back, so the last frame's mark never keeps a closed one.
    package func presentedSection(beneath section: String) -> String? {
        guard var active = activeSectionIdentifier else { return nil }
        if active == section {
            guard let below = sectionRevertTarget[section] else { return nil }
            active = below
        }
        return modalSectionIDs.contains(active) || previousModalSectionIDs.contains(active) ? active : nil
    }

    /// Whether the surface presented in section `id` is still up: it holds the
    /// keyboard — itself, or a section drawn inside it — or lies beneath the
    /// surface that does, through the sections each was activated over (a
    /// sheet over a sheet, the toasts' buttons focused over a sheet).
    ///
    /// For a toast posted from a presentation, which is drawn on top of it
    /// while it is up and under anything presented over it: once it has
    /// closed, the toast is handed to what is presented now
    /// (`NotificationOverlay`). Not the modal marks, which keep a surface
    /// dismissed last frame for one frame more (``presentedSection(beneath:)``):
    /// a dismissal clears its section's revert target at once.
    package func isPresentationUp(_ id: String) -> Bool {
        guard var section = activeSectionIdentifier else { return false }
        // Bounded by the table's size, as in `activatePresentedSection(id:)`:
        // nothing stops the table holding a cycle.
        var remaining = sectionRevertTarget.count + 1
        while remaining > 0 {
            if section == id || isDrawn(section, inside: id) { return true }
            guard let below = sectionRevertTarget[section] else { return false }
            section = below
            remaining -= 1
        }
        return false
    }

    /// Posts how to close the surface presented in section `id` — asked by a
    /// presenter every frame it draws the surface, as it marks the section
    /// modal.
    ///
    /// For the frame after one where it was NOT drawn: its presenter went
    /// undrawn — a row a lazy stack or a list left out of its window, when a
    /// document arrived above it — so its section vanished and
    /// ``endRenderPass()`` handed the focus back to the page. The surface has to
    /// close then, as well. Its open state lives with the presenter, which
    /// nothing drew to close it, so it came back when the row did, taking the
    /// keyboard from wherever it had gone.
    func notePresentation(id: String, dismiss: @escaping () -> Void) {
        presentationDismissals[id, default: PresentationClosing()].undrawn = dismiss
    }

    /// Closes the surface presented in section `id` last frame and not drawn
    /// in this one (see ``notePresentation(id:dismiss:)``). Called by
    /// ``endRenderPass()`` for the active section it finds gone.
    func closeUndrawnPresentation(id: String) {
        guard presentationDismissals[id] == nil, let dismiss = previousPresentationDismissals[id]?.undrawn else { return }
        previousPresentationDismissals[id] = nil
        dismiss()
    }

    /// Closes the menu presented in section `id`, if one holds it.
    package func dismissPresentedMenu(id: String) {
        (presentationDismissals[id] ?? previousPresentationDismissals[id])?.undrawn?()
    }

    /// Climbs from `start` through `presenter(of:)` until reaching a section
    /// marked modal on the previous pass (or running out of enclosing hosts).
    private func enclosingPreviousModal(from start: String) -> String {
        var current = start
        var climb = sectionPresenters.count + previousSectionPresenters.count + 1
        while climb > 0, !previousModalSectionIDs.contains(current), let host = presenter(of: current) {
            current = host
            climb -= 1
        }
        return current
    }

    /// The live non-passive section a vanished presented surface reverts to,
    /// walking `sectionRevertTarget` only through sections marked modal on the
    /// previous pass (`previousModalSectionIDs`), as ``activatePresentedSection``
    /// does, so non-modal Tab/push edges are never followed.
    func revertedPresentedSection(from vanishedID: String) -> String? {
        var current = enclosingPreviousModal(from: vanishedID)
        var remaining = sectionRevertTarget.count
        while remaining > 0, previousModalSectionIDs.contains(current),
            let below = sectionRevertTarget.removeValue(forKey: current)
        {
            if sections.contains(where: { $0.id == below }), !passiveSectionIDs.contains(below) {
                return below
            }
            current = below
            remaining -= 1
        }
        return nil
    }

    // Probe: Tools/SwiftUIProbes/Stacked presentations (HUNT-PRESENT).
    /// Posts what the surface presented in section `id` does when it goes
    /// because a surface it was presented inside is dismissed — asked by a
    /// presenter every frame it draws the surface.
    ///
    /// Not ``notePresentation(id:dismiss:)``'s closing, which is for a
    /// presenter gone undrawn: an alert's binding is set false here, as
    /// SwiftUI sets it when the sheet the alert was presented from is
    /// dismissed (measured on macOS 15.8.3). Nothing else would: its presenter is
    /// in the dismissed sheet's content, which is not drawn again, so the
    /// alert stayed presented, and came back with the sheet.
    package func noteClosingWithHost(id: String, action: @escaping () -> Void) {
        presentationDismissals[id, default: PresentationClosing()].withHost = action
    }

    /// Runs what goes with the presentation in section `presentation`, which
    /// is being dismissed: the surfaces presented inside it that hold the
    /// keyboard over it, from the active section down, each one's
    /// ``noteClosingWithHost(id:action:)``, as `onChange` actions run, during
    /// the walk.
    func closePresentations(inside presentation: String) {
        guard var section = activeSectionIdentifier else { return }
        // Bounded by the tables' size, as `isDrawn(_:inside:)` is.
        var remaining = sectionPresenters.count + previousSectionPresenters.count + 1
        while remaining > 0, section != presentation {
            (presentationDismissals[section] ?? previousPresentationDismissals[section])?.withHost?()
            guard let next = presenter(of: section) else { return }
            section = next
            remaining -= 1
        }
    }
}

/// What closes a surface presented in a focus section, posted by its presenter
/// every frame the surface is drawn.
struct PresentationClosing {
    /// What closes it when its presenter goes undrawn
    /// (``FocusManager/notePresentation(id:dismiss:)``).
    var undrawn: (() -> Void)?

    /// What it does when a surface it was presented inside is dismissed
    /// (``FocusManager/noteClosingWithHost(id:action:)``).
    var withHost: (() -> Void)?
}

// MARK: - The dock

/// How many rows a sheet docked live at the bottom of a content area
/// `contentHeight` rows tall takes from the page, or `nil` while it is not
/// docked — dismissed, or presented as a modal over the whole page.
///
/// Asked outside the walk, so it reads what decides the answer — the
/// presentation binding, the detent the sheet rests at — when it is called,
/// not when it was posted: a key that moves the sheet between two frames is
/// answered by last frame's resolver already, and never draws late.
package typealias PresentationDockResolver = @MainActor (_ contentHeight: Int) -> Int?

// MARK: - Sections drawn inside a presentation

extension FocusManager {
    /// Starts drawing the content of the modal surface whose section is
    /// `sectionID`: a section registered until ``endPresentedContent()`` is drawn
    /// inside it (``presentationRoot(of:)``). Called by the presenters, around
    /// the content alone — not the page drawn beneath, which has a manager of
    /// its own.
    func beginPresentedContent(sectionID: String) {
        presentedContentStack.append(sectionID)
    }

    /// Ends what ``beginPresentedContent(sectionID:)`` started.
    func endPresentedContent() {
        _ = presentedContentStack.popLast()
    }

    /// The focus section of the presented surface whose content is currently
    /// rendering, or `nil` outside a presentation's content.
    package var currentPresentedContentSectionID: String? {
        presentedContentStack.last
    }

    /// The surface whose content `section` was drawn in, this frame or the last.
    private func presenter(of section: String) -> String? {
        sectionPresenters[section] ?? previousSectionPresenters[section]
    }

    /// The modal section `section` belongs to: itself where it is one, or the
    /// modal it was drawn inside, through any sections between. `nil` for a
    /// section of the page.
    ///
    /// A `.focusSection`, a navigation stack's pushed screen or a split view's
    /// column inside a sheet is a section of its own, so that Tab, the arrows
    /// and the focus memory work there as they do on a page; but it holds the
    /// keyboard as the sheet does, its shortcuts are the sheet's, and Tab goes
    /// round it and the sheet's other sections and nowhere else.
    func presentationRoot(of section: String?) -> String? {
        guard var current = section else { return nil }
        // Bounded by the tables' size: nothing stops a stale entry of the last
        // frame making a cycle with one of this frame's.
        var remaining = sectionPresenters.count + previousSectionPresenters.count + 1
        while remaining > 0 {
            if modalSectionIDs.contains(current) { return current }
            guard let next = presenter(of: current) else { return nil }
            current = next
            remaining -= 1
        }
        return nil
    }

    /// Whether ``deactivateSection(id:)`` would deactivate anything: `id` is
    /// the active section, or the active one was drawn inside it.
    ///
    /// So on one frame of a dismissed presentation, the first after it was up.
    /// A dismissed presenter asks, and declares a render side effect only when
    /// it has a section to tear down: on every other frame it makes nothing a
    /// memo cannot make again, and the memos above it can store.
    package func wouldDeactivateSection(id: String) -> Bool {
        guard let active = activeSectionIdentifier else { return false }
        return active == id || isDrawn(active, inside: id)
    }

    /// Whether `section` was drawn inside the content of `presentation`, at any
    /// depth.
    func isDrawn(_ section: String, inside presentation: String) -> Bool {
        var current = section
        var remaining = sectionPresenters.count + previousSectionPresenters.count + 1
        while remaining > 0, let next = presenter(of: current) {
            if next == presentation { return true }
            current = next
            remaining -= 1
        }
        return false
    }

    /// Whether a modal holds the keyboard that `section` is not part of: a
    /// sheet presented over a navigation stack does, the sheet a navigation
    /// stack is drawn in does not.
    package func holdsKeyboard(outside section: String?) -> Bool {
        guard let modal = activeModalSectionID else { return false }
        return presentationRoot(of: section) != modal
    }

    /// The sections of the modal `root`, in the ring's order: its own and those
    /// drawn inside it.
    func sections(presentedIn root: String) -> [FocusSection] {
        sections.filter { $0.id == root || presentationRoot(of: $0.id) == root }
    }

    /// The sections drawn inside the modal `root`'s content, not counting its
    /// own: what holds the keyboard with it (`KeyEventDispatcher.extendGrab`).
    func sectionIDs(drawnInside root: String) -> Set<String> {
        var ids: Set<String> = []
        for section in sections where section.id != root && presentationRoot(of: section.id) == root {
            ids.insert(section.id)
        }
        return ids
    }
}
