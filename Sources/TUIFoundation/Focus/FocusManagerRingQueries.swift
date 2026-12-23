//  🖥️ TUI — A Terminal UI framework for Swift
//  FocusManagerRingQueries.swift
//
//  What the focus ring holds, asked of the manager: how many sections have
//  registered (which a split view reads each time it renders, from another
//  module), the active section's ids, and a one-line summary for diagnostics.
//  Read-only queries over state kept in `Focus.swift`.
//
//  Created by Wade Tregaskis
//  License: MIT

extension FocusManager {
    /// How many sections are registered so far this frame.
    package var sectionCount: Int { sections.count }

    /// Whether the focus is where the manager put it by itself (the first
    /// control of a section, or what was left when the focus was dropped) with
    /// nothing having happened to it since: no key, no click, no move. Already
    /// `true` when that control is told it has the focus.
    ///
    /// A search field asks, to tell being handed the keyboard back, where
    /// there is nothing else to focus, from being asked for.
    package var focusIsOwnChoice: Bool {
        guard let focused = currentFocusedID else { return false }
        return focused == focusScopes.autoFocusedID
    }

    // The per-frame enumeration: "Locating things without drawing them" §5d.
    /// The active section's registered focus IDs in ring order — the
    /// per-frame enumeration. Internal: tests assert exactly what the last
    /// walk registered.
    func registeredFocusIDsInActiveSection() -> [String] {
        activeSection?.focusables.map(\.focusID) ?? []
    }

    /// The active section's focus IDs that can actually BE focused, in ring
    /// order — what an arrow or a jump key walks.
    ///
    /// Distinct from ``registeredFocusIDsInActiveSection()``, which reports
    /// everything that registered: a disabled row registers but declines focus,
    /// and a menu that overflows also registers its `ScrollView`. Either would
    /// make "jump to the last item" land somewhere that is not an item.
    func focusableIDsInActiveSection() -> [String] {
        activeSection?.focusables.filter(\.canBeFocused).map(\.focusID) ?? []
    }

    /// Diagnostic one-line summary of the focus manager's section
    /// state. Used by the gated logging across the framework when
    /// `TUI_DEBUG_FOCUS=1`; not part of the public API.
    internal func debugSectionsSummary() -> String {
        let parts = sections.map { section -> String in
            let active = section.id == activeSectionIdentifier ? "*" : ""
            let ids = section.focusables.map(\.focusID).joined(separator: ",")
            return "\(active)\(section.id)[\(ids)]"
        }
        return parts.joined(separator: " | ")
    }

    /// All registered section IDs in render order.
    var sectionIDs: [String] {
        sections.map(\.id)
    }

    /// Every registered focusable's id, in render order across all sections —
    /// the ring as it actually stands this frame. Used by tests that assert
    /// what is (and is not) reachable.
    var focusableIDs: [String] {
        sections.flatMap { $0.focusables.map(\.focusID) }
    }

    /// Invalidates the cached ``currentFocused`` lookup.
    func invalidateFocusedCache() {
        cachedFocused = nil
        cachedFocusedValid = false
    }

    /// The currently focused element, if any.
    public var currentFocused: Focusable? {
        if cachedFocusedValid { return cachedFocused }
        guard let focusedIdentifier = currentFocusedID else {
            cachedFocused = nil
            cachedFocusedValid = true
            return nil
        }
        if let section = activeSection,
            let element = section.focusables.first(where: { $0.focusID == focusedIdentifier })
        {
            cachedFocused = element
            cachedFocusedValid = true
            return element
        }
        for section in sections where section.id != activeSectionIdentifier {
            if let element = section.focusables.first(where: { $0.focusID == focusedIdentifier }) {
                cachedFocused = element
                cachedFocusedValid = true
                return element
            }
        }
        cachedFocused = nil
        cachedFocusedValid = true
        return nil
    }

    /// Returns the section with the given ID, or nil if not found.
    ///
    /// - Parameter id: The section identifier.
    /// - Returns: The focus section, or nil.
    package func section(id: String) -> FocusSection? {
        sectionsByID[id]
    }

    /// The first registered section whose id starts with `prefix`.
    func section(withPrefix prefix: String) -> FocusSection? {
        sections.first { $0.id.hasPrefix(prefix) }
    }
}
