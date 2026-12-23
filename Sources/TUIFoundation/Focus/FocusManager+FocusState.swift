//  🖥️ TUI — A Terminal UI framework for Swift
//  FocusManager+FocusState.swift
//
//  The focus manager's side of `@FocusState`: which control a store's value
//  is bound to, and moving the focus when the value is set.
//
//  Created by Wade Tregaskis
//  License: MIT

extension FocusManager {
    /// The value whose bound control currently holds focus, for a store — the
    /// getter behind `@FocusState`. `nil` (the empty value) when none does.
    func focusedValue(forStore store: String) -> AnyHashable? {
        guard let focused = currentFocusedID, let map = focusBindings[store] else { return nil }
        return map.first { $0.value.focusID == focused }?.key
    }

    /// Moves focus to the control bound to `value` for a store, or — when
    /// `value` is `nil` (the empty value) — relinquishes focus if one of the
    /// store's controls currently holds it. The setter behind `@FocusState`,
    /// called from event closures (outside a render pass).
    func setFocusValue(_ value: AnyHashable?, forStore store: String) {
        pendingFocusValues[store] = nil
        let map = focusBindings[store] ?? [:]
        if let value, let binding = map[value] {
            focus(id: binding.focusID)
        } else if let value {
            // No control bound to it has registered yet: it may be appearing in
            // this pass (``pendingFocusValues``).
            pendingFocusValues[store] = (value, focusRenderGeneration)
        } else if let focused = currentFocusedID, map.values.contains(where: { $0.focusID == focused }) {
            relinquishFocus()
            // And the section stays without one until the user puts the focus
            // somewhere (owner ruling O-12 (a), 2026-11-21).
            resignedSectionID = activeSectionIdentifier
        }
    }

    // SwiftUI's behaviour, measured on macOS 15.8:
    // `Tools/SwiftUIProbes/Focus moved between queued keys`.
    /// Whether a value set to a `@FocusState` waits for its control to be drawn:
    /// a field shown by the key that focuses it, or a lazy stack's row out of
    /// view. The run loop then draws before it reads another key
    /// (`ActivationHold`), which would go to whatever had the focus before. A
    /// control already drawn takes the focus at once, and nothing waits.
    package var awaitsBoundControl: Bool { !pendingFocusValues.isEmpty }

    /// Keeps the value set on pass `write` for `store` waiting through this
    /// pass's end, if it still waits: an app's lazy stack is still searching
    /// its rows for the control bound to it (`StackBoundFocusSeek.swift`).
    /// A newer write has replaced it if it is not there.
    func keepPendingFocusValue(ofStore store: String, write: UInt64) {
        guard pendingFocusValues[store]?.generation == write else { return }
        keptPendingFocusValues[store] = write
    }

    /// Drops the value set on pass `write` for `store`, if it still waits:
    /// the focus has moved since, and a late find must not take it.
    func dropPendingFocusValue(ofStore store: String, write: UInt64) {
        guard pendingFocusValues[store]?.generation == write else { return }
        pendingFocusValues[store] = nil
    }
}
