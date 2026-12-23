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
        return map.first { entry in controlsShown(of: entry.value).contains { $0.focusID == focused } }?.key
    }

    /// The controls of `binding` that are on screen, as far as is known. Once
    /// a pass has drawn everything, and an `onChange` or an `onAppear` runs,
    /// that is those it drew: one it didn't has gone, though it still has the
    /// focus until the pass ends, as when a window puts another list in place
    /// of the one that had it. While the pass is drawing, one it hasn't come to
    /// yet counts too.
    func controlsShown(of binding: FocusBinding) -> [FocusBinding.Control] {
        guard binding.controls.count > 1, stateStorage?.effectStage.isStaging != true else { return binding.controls }
        let drawn = binding.controls.filter { $0.generation == focusRenderGeneration }
        return drawn.isEmpty ? binding.controls : drawn
    }

    /// Moves focus to the control bound to `value` for a store, or — when
    /// `value` is `nil` (the empty value) — relinquishes focus if one of the
    /// store's controls currently holds it. The setter behind `@FocusState`,
    /// called from event closures (outside a render pass).
    func setFocusValue(_ value: AnyHashable?, forStore store: String) {
        pendingFocusValues[store] = nil
        let map = focusBindings[store] ?? [:]
        if let value, let binding = map[value] {
            focus(id: focusTarget(of: binding))
        } else if let value {
            // No control bound to it has registered yet: it may be appearing in
            // this pass (``pendingFocusValues``).
            pendingFocusValues[store] = (value, focusRenderGeneration)
        } else if let focused = currentFocusedID, map.values.contains(where: { $0.contains(focused) }) {
            relinquishFocus()
            // And the section stays without one until the user puts the focus
            // somewhere (owner ruling O-12 (a), 2026-11-21).
            resignedSectionID = activeSectionIdentifier
            // Nor does closing a sheet put it back where it was as an earlier
            // one opened.
            if let section = activeSectionIdentifier { sectionFocusMemory[section] = nil }
        }
    }

    /// The control a value set, or a default, puts the focus on: one that has
    /// it already, else the first that can take it, else the first.
    func focusTarget(of binding: FocusBinding) -> String {
        let controls = controlsShown(of: binding)
        if let focused = currentFocusedID, controls.contains(where: { $0.focusID == focused }) { return focused }
        guard controls.count > 1 else { return controls[0].focusID }
        let able = controls.first { control in
            sections.contains { section in
                section.focusables.contains { $0.focusID == control.focusID && $0.canBeFocused }
            }
        }
        return (able ?? controls[0]).focusID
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
