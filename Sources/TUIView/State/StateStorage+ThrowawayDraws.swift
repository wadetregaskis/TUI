//  🖥️ TUI — A Terminal UI framework for Swift
//  StateStorage+ThrowawayDraws.swift
//
//  A row a lazy stack draws only to look at it — to find the row a waiting
//  focus value binds, or the next row Tab can stop at — keeps none of the
//  state its drawing made, unless the look keeps the row. A lazy stack keeps
//  the state of a row that has been on screen once it has scrolled off, as
//  SwiftUI's does; a row that never was has none to keep. Kept, a search of
//  100,001 rows left the state of every row it reached: 230 MB, and a frame's
//  end slower by the prune walking it.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

/// What a draw nobody keeps made in the state storage: the keys of the values
/// and tracked values it stored for the first time, and the conditionals it
/// recorded a branch for first (``StateStorage/beginThrowawayDraw()``).
package struct ThrowawayDraw {
    var keys: [StateStorage.StateKey] = []
    var trackedKeys: [StateStorage.StateKey] = []
    var conditionals: [ViewIdentity] = []
}

extension StateStorage {
    /// Notes that what is drawn until ``endThrowawayDraw(keeping:)`` is drawn
    /// only to be looked at: the state it makes for the first time goes with
    /// it unless the look keeps it. State that was there before, a row's that
    /// has been on screen, is left as it is.
    package func beginThrowawayDraw() {
        throwawayDraws.append(ThrowawayDraw())
    }

    /// Whether a draw nobody keeps is under way. A memo keeps no buffer of
    /// what is drawn in one (``RenderCache/isStorable(buffer:context:readVolatile:invalidatedDuringRender:)``).
    package var isDrawingThrowaway: Bool { !throwawayDraws.isEmpty }

    /// Ends what ``beginThrowawayDraw()`` began, removing the state the draw
    /// made unless `keeping`; kept inside another such draw, it is that one's
    /// to keep or remove. Never traps: a ``reset()`` in the middle of a draw
    /// has emptied the list already.
    package func endThrowawayDraw(keeping: Bool) {
        guard let draw = throwawayDraws.popLast() else { return }
        if keeping {
            guard !throwawayDraws.isEmpty else { return }
            throwawayDraws[throwawayDraws.count - 1].keys += draw.keys
            throwawayDraws[throwawayDraws.count - 1].trackedKeys += draw.trackedKeys
            throwawayDraws[throwawayDraws.count - 1].conditionals += draw.conditionals
            return
        }
        removeValues(forKeys: draw.keys)
        removeTrackedValues(forKeys: draw.trackedKeys)
        dropConditionalRecords(at: draw.conditionals)
    }

    /// Notes `key`, a value or a tracked value just stored for the first time,
    /// as made by the innermost throwaway draw.
    func noteMadeInThrowawayDraw(_ key: StateKey, tracked: Bool = false) {
        if tracked {
            throwawayDraws[throwawayDraws.count - 1].trackedKeys.append(key)
        } else {
            throwawayDraws[throwawayDraws.count - 1].keys.append(key)
        }
    }

    /// Notes that the conditional at `identity` recorded its first branch in
    /// the innermost throwaway draw.
    func noteConditionalInThrowawayDraw(_ identity: ViewIdentity) {
        throwawayDraws[throwawayDraws.count - 1].conditionals.append(identity)
    }
}
