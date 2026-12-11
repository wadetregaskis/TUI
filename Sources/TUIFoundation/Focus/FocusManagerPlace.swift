//  🖥️ TUI — A Terminal UI framework for Swift
//  FocusManagerPlace.swift
//
//  Where the focus rests, as a value a window keeps while another is in front
//  of it. Moving the focus back to one is in `Focus.swift`, beside the focus
//  state it sets.
//
//  Created by Wade Tregaskis
//  License: MIT

extension FocusManager {
    /// Where the focus rests: the active section and the focused element in
    /// it. What a window keeps while another is in front of it, for
    /// ``move(to:enteringSection:)`` when it comes back.
    package struct Place: Equatable {
        /// The active section's identifier.
        package let sectionID: String?

        /// The focused element's identifier.
        package let focusedID: String?

        /// Active modal sections when this window left the front, so dismissing a
        /// modal behind another window still reverts to its presenting section.
        let modalSectionIDs: Set<String>
        let sectionPresenters: [String: String]
        let modalReverts: [String: String]
        let revertFocusMemory: [String: String]
    }

    /// Where the focus rests now.
    package var place: Place {
        let modals = modalSectionIDs.union(previousModalSectionIDs)
        guard !modals.isEmpty else {
            return Place(
                sectionID: activeSectionIdentifier, focusedID: currentFocusedID,
                modalSectionIDs: [], sectionPresenters: [:], modalReverts: [:], revertFocusMemory: [:])
        }
        let presenters = previousSectionPresenters.merging(sectionPresenters) { _, new in new }
        var reverts: [String: String] = [:]
        var memory: [String: String] = [:]
        for id in modals {
            if let target = sectionRevertTarget[id] {
                reverts[id] = target
                if let saved = sectionFocusMemory[target] {
                    memory[target] = saved
                }
            }
        }
        return Place(
            sectionID: activeSectionIdentifier, focusedID: currentFocusedID,
            modalSectionIDs: modals, sectionPresenters: presenters,
            modalReverts: reverts, revertFocusMemory: memory)
    }

    /// Re-seeds the modal ownership and revert tables preserved in `place`
    /// when a covered window returns to the front.
    func restorePlace(_ place: Place) {
        guard !place.modalSectionIDs.isEmpty else { return }
        previousModalSectionIDs.formUnion(place.modalSectionIDs)
        for (child, host) in place.sectionPresenters where previousSectionPresenters[child] == nil {
            previousSectionPresenters[child] = host
        }
        for (modal, target) in place.modalReverts where sectionRevertTarget[modal] == nil {
            sectionRevertTarget[modal] = target
        }
        for (target, saved) in place.revertFocusMemory where sectionFocusMemory[target] == nil {
            sectionFocusMemory[target] = saved
        }
    }
}
