//  🖥️ TUI — A Terminal UI framework for Swift
//  PopupPresentedSync.swift
//
//  Two-way sync between a pop-up's `isOpen` flag and its `isPresented:` binding,
//  shared by menu-style `Picker` and pop-up `Menu` so both follow one state
//  transition rule.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIView

/// Two-way `isPresented:` synchronization state for a pop-up surface whose
/// open flag is stored on a reference handler or state box.
///
/// Keeping `isOpen`, `presentedBinding`, and `lastBoundPresented` together
/// ensures programmatic changes, user dismissals, and disabled/empty guards
/// follow one rule across menu-style `Picker` and pop-up `Menu`.
package struct PopupPresentedSync {
    /// What the caller must do once ``beginSync(binding:canOpen:context:)``
    /// finishes updating the binding ledger — returned rather than invoked as a
    /// closure so setting `handler.isOpen` or `state.isOpen` never overlaps the
    /// mutating access to this struct.
    package enum SyncAction {
        case none
        case open
        case close
    }

    /// Whether the pop-up is currently open. Changing it updates
    /// ``lastBoundPresented`` and writes back to ``presentedBinding`` when the
    /// binding holds a different value.
    package var isOpen = false {
        didSet {
            guard oldValue != isOpen else { return }
            lastBoundPresented = isOpen
            if let presentedBinding, presentedBinding.wrappedValue != isOpen {
                presentedBinding.wrappedValue = isOpen
            }
        }
    }

    /// The pop-up's `isPresented:` binding, as of the latest render pass.
    package var presentedBinding: Binding<Bool>?

    /// The last value synced with ``presentedBinding``.
    package var lastBoundPresented: Bool?

    package init() {}

    /// Reconciles ``isOpen`` with `binding` for the current render pass.
    ///
    /// Call outside measuring passes. When `binding` is non-nil, records a
    /// render side effect on `context.environment.volatileReadTracker`.
    ///
    /// - Parameters:
    ///   - binding: The pop-up's current `isPresented:` binding, or `nil`.
    ///   - canOpen: Whether the pop-up is allowed to open this frame (for
    ///     example enabled and non-empty).
    ///   - context: The render context for the current frame.
    /// - Returns: Whether the caller should open, close, or leave ``isOpen``
    ///   as it is.
    @MainActor
    package mutating func beginSync(
        binding: Binding<Bool>?, canOpen: Bool, context: RenderContext
    ) -> SyncAction {
        presentedBinding = binding
        guard let binding else {
            lastBoundPresented = nil
            return .none
        }
        context.environment.volatileReadTracker?.recordRenderSideEffect()
        let bound = binding.wrappedValue
        if bound != lastBoundPresented {
            lastBoundPresented = bound
            if bound, canOpen, !isOpen {
                return .open
            } else if !bound, isOpen {
                return .close
            } else if bound, !canOpen {
                binding.wrappedValue = false
                lastBoundPresented = false
            }
        } else if bound != isOpen {
            binding.wrappedValue = isOpen
            lastBoundPresented = isOpen
        }
        return .none
    }
}
