//  🖥️ TUI — A Terminal UI framework for Swift
//  RenderContext+RetainedBranches.swift
//
//  The branches a view is not drawing this frame keep their state for when it
//  draws them again: a tab view's hidden tabs, the settings panel's.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

extension RenderContext {
    /// Keeps the state of the branches of this view labelled `labels`
    /// (``withBranchIdentity(_:)``), which it is not drawing this pass, for
    /// when it draws them again: a counter's count, a navigation stack's
    /// pushed screen, a scroll view's position. Not drawn, a branch's content
    /// would be pruned at the end of the frame, and come back started over.
    /// Each branch is its own, so what one keeps is never another's.
    ///
    /// Call it on every render pass the view draws, as
    /// ``StateStorage/retainSubtree(_:)`` asks; a measure keeps nothing.
    package func retainBranches(_ labels: some Sequence<String>) {
        guard !isMeasuring, let stateStorage else { return }
        for label in labels {
            // The branch itself as well as what is below it: a retained
            // subtree is its root's strict descendants.
            let branch = identity.branch(label)
            stateStorage.markActive(branch)
            stateStorage.retainSubtree(branch)
        }
    }
}
