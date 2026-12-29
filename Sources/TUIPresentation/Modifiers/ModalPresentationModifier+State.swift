//  🖥️ TUI — A Terminal UI framework for Swift
//  ModalPresentationModifier+State.swift
//
//  What a sheet's presenter keeps between frames, in `StateStorage` at its own
//  identity: the indices it keeps it at, and the boxes themselves.
//
//  Created by LAYERED.work
//  License: MIT

import TUIChrome
import TUIFoundation

/// StateStorage property indices for ``ModalPresentationModifier``. A free enum
/// because the modifier is generic (which can't hold static stored properties).
enum ModalPresentationStateIndex {
    static let dragHandler = 0
    static let dismissalGate = 1
    /// The largest size a sticky ``PresentationSizing`` has given the sheet,
    /// for as long as it stays presented (`KeptSheetSize`).
    static let keptSheetSize = 2
    /// The detent a sheet with no selection binding rests at, once the reader
    /// has moved it (`SheetDetentState`).
    static let detentState = 3
    /// The grabber's focus id and its handler (`SheetGrabber`).
    static let grabberFocusID = 4
    static let grabber = 5
    /// Whether the sheet has taken the focus since it was presented, and for
    /// which item (`PresentationEntry`): a live sheet takes it on entry only.
    static let entry = 6
    static let toolbar = 7
    /// The sheet's keyboard stops, their focus ids and handlers
    /// (`DialogDrag+Keyboard.swift`).
    static let resizeFocusID = 8
    static let resizeStop = 9
    static let moveFocusID = 10
    static let moveStop = 11
    /// The box the presented content's `\.dismiss` runs (`DismissAction.forPresentation`).
    static let dismiss = 12
}

@MainActor extension ModalPresentationModifier {
    /// On a dismissed frame, tears down what the sheet left if it was up
    /// until now: its focus section, where that holds the keyboard — which
    /// reverts the focus to the page's section and restores its remembered
    /// focus, so the page does not jump to its first element, which a
    /// `ScrollView` would then scroll to — and what the presenter keeps for it
    /// (``startOver(context:)``).
    ///
    /// Only the first frame after a dismissal has either: the section is the
    /// one holding the keyboard, or the presenter's entry names the content it
    /// drew (``PresentationEntry/contentIdentity``), which the start-over
    /// clears. That frame declares a render side effect, which no memo can
    /// make again. Every other dismissed frame does nothing here and declares
    /// nothing, so the memos above a closed sheet can store; declared on every
    /// frame, it kept every row carrying a sheet from being stored.
    func tearDownIfJustDismissed(sectionID: String, context: RenderContext) {
        let focusManager = context.environment.focusManager
        let holdsSection = focusManager?.wouldDeactivateSection(id: sectionID) ?? false
        guard holdsSection || existingPresentationEntry(context: context)?.contentIdentity != nil else { return }
        context.environment.volatileReadTracker?.recordRenderSideEffect()
        focusManager?.deactivateSection(id: sectionID)
        // Presented again, it is a new sheet.
        startOver(context: context)
    }

    /// Empties what the presenter keeps for the sheet it presents, so the
    /// next is a new sheet: it opens where an undragged one does, its sticky
    /// sizing starts again from its content, it rests at the bound detent or
    /// the smallest, and a live one takes the focus again, and may dock.
    ///
    /// On the frame the sheet closes
    /// (``tearDownIfJustDismissed(sectionID:context:)``), rather than left to
    /// the end of the pass's prune: a presenter whose identity something else
    /// keeps — a row of a list, which keeps every row's state, or the root of
    /// a test harness — was never pruned, and a sheet presented again came
    /// back as it was left.
    ///
    /// The content's own state goes too, once, on the frame the sheet closes,
    /// as a branch an `if` leaves loses its own
    /// (``PresentationEntry/contentIdentity``) — an `item:` sheet's for every
    /// item it was presented for (``PresentationEntry/keptItems``). The same
    /// containers keep it: a sheet presented again from a `List` or `Table`
    /// row, a lazy stack's row or a toolbar item came back with its content's
    /// `@State` as it was left, and what its modifier said now — a
    /// `State(initialValue:)` made from it — was never read.
    func startOver(context: RenderContext) {
        startOverPresenter(context: context)
        if let entry = existingPresentationEntry(context: context) {
            if let content = entry.contentIdentity {
                context.stateStorage?.invalidateDescendants(of: content, includingItself: true)
                entry.contentIdentity = nil
            }
            entry.keptItems.dropAll(in: context.stateStorage)
        }
    }

    /// Empties what the presenter keeps for the sheet ITSELF — where it was
    /// dragged, its sticky size, its detent, its entry and its toolbar rows —
    /// but not its content's state (``startOver(context:)``).
    private func startOverPresenter(context: RenderContext) {
        DialogDrag.reset(context: context, propertyIndex: StateIndex.dragHandler)
        existingKeptSheetSize(context: context)?.size = nil
        existingDetentState(context: context)?.chosen = nil
        if let entry = existingPresentationEntry(context: context) {
            entry.hasEntered = false
            entry.isKeptOffTheDock = false
            entry.rowsShortOfDetent = nil
        }
        // Presented again, its toolbar rows are seeded again.
        (context.stateStorage?.existingStorage(
            for: StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.toolbar))
            as StateBox<PresentationToolbarItems>?)?.value.startOver()
    }

    // Kept item contents: the owner's ruling SHEET-ITEM-STATE (2026-11-16).
    /// Starts the sheet over (``startOverPresenter(context:)``) when it is
    /// presented for another item than it was, and keeps the content of the
    /// item it leaves (``KeptItemContents``): an `item:` sheet switched to
    /// another item is never closed — its binding stays non-`nil` — but the
    /// item's id is its content's identity, so another item is another
    /// content, with state of its own; and switched back, an item's content
    /// is as it was left.
    /// Every frame, it keeps the items left behind out of the pass's prune.
    ///
    /// All but the hold off the dock (`PresentationEntry.isKeptOffTheDock`),
    /// which is about where the PRESENTER's row sits, and another item does
    /// not move it. Cleared here, every switch docked the next item's sheet,
    /// whose dock pushed the row out again: drawn, gone with the focus on the
    /// page, a modal again — two frames of flicker, and an appearance and a
    /// disappearance more, on every switch.
    func startOver(forItem itemKey: String, context: RenderContext) {
        let entry = presentationEntry(context: context)
        if entry.itemKey != itemKey {
            let isKeptOffTheDock = entry.isKeptOffTheDock
            startOverPresenter(context: context)
            entry.isKeptOffTheDock = isKeptOffTheDock
            entry.keptItems.leave(entry.itemKey, drawnAt: entry.contentIdentity, for: itemKey, context: context)
            entry.contentIdentity = nil
            entry.itemKey = itemKey
        }
        entry.keptItems.retain(in: context.stateStorage)
    }
}

private typealias StateIndex = ModalPresentationStateIndex

@MainActor extension ModalPresentationModifier {
    /// The presenter's drag handler for moving and resizing the sheet.
    func dragHandler(context: RenderContext) -> _DialogDragHandler? {
        context.stateStorage?.storage(
            for: StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.dragHandler),
            default: _DialogDragHandler()
        ).value
    }

    /// The presenter's record of the largest size a sticky sizing has kept.
    func keptSheetSize(context: RenderContext) -> KeptSheetSize? {
        context.stateStorage?.storage(
            for: StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.keptSheetSize),
            default: KeptSheetSize()
        ).value
    }

    /// The same record, if a sticky sizing ever made one — to empty
    /// (``startOver(context:)``).
    func existingKeptSheetSize(context: RenderContext) -> KeptSheetSize? {
        (context.stateStorage?.existingStorage(
            for: StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.keptSheetSize))
            as StateBox<KeptSheetSize>?)?.value
    }

    /// The presenter's record of the detent the reader moved the sheet to.
    func detentState(context: RenderContext) -> SheetDetentState {
        context.stateStorage?.storage(
            for: StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.detentState),
            default: SheetDetentState()
        ).value ?? SheetDetentState()
    }

    /// The same record, if the sheet was ever presented — to empty.
    func existingDetentState(context: RenderContext) -> SheetDetentState? {
        (context.stateStorage?.existingStorage(
            for: StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.detentState))
            as StateBox<SheetDetentState>?)?.value
    }

    /// The presenter's record of whether the sheet has taken the focus since
    /// it was presented.
    func presentationEntry(context: RenderContext) -> PresentationEntry {
        context.stateStorage?.storage(
            for: StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.entry),
            default: PresentationEntry()
        ).value ?? PresentationEntry()
    }

    /// Notes, in the presenter's entry, the identity its content is drawn at
    /// this frame (``PresentationEntry/contentIdentity``): kept from the first
    /// frame the content is drawn there, for the frame it goes.
    func notePresentedContent(at identity: ViewIdentity, context: RenderContext) {
        let entry = presentationEntry(context: context)
        if entry.contentIdentity == nil { entry.contentIdentity = identity }
    }

    /// The toolbar items the presentation hosts at its edges, kept for its
    /// life (``PresentationToolbarItems``).
    func presentationToolbar(context: RenderContext) -> PresentationToolbarItems {
        context.stateStorage?.storage(
            for: StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.toolbar),
            default: PresentationToolbarItems()
        ).value ?? PresentationToolbarItems()
    }

    /// The same record, if the sheet was ever presented — to empty.
    func existingPresentationEntry(context: RenderContext) -> PresentationEntry? {
        (context.stateStorage?.existingStorage(
            for: StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.entry))
            as StateBox<PresentationEntry>?)?.value
    }
}
