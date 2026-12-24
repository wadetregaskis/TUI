//  🖥️ TUI — A Terminal UI framework for Swift
//  StateStorage+LeftBranches.swift
//
//  How the state of the branches conditionals leave goes: queued as each
//  conditional flips, and dropped in one sweep of the storage before anything
//  draws again. Dropped at each flip, a frame in which five hundred rows'
//  `if`/`else`s changed arm swept every stored value, tracked value and
//  animation record five hundred times, each test a climb of the entry's
//  identity chain (hunt 11-20, VIEWS-6).
//
//  Why the drop may wait: within one walk a conditional takes the same arm
//  every time it draws, since the view values it draws from are the walk's,
//  so nothing draws a branch left until the next walk; and a correction that
//  draws a subtree again with another answer, which may take the branch back,
//  sweeps first (``StateStorage/settleLeftBranch(beforeDrawing:)``), as does
//  a conditional drawn with no walk around it. The next walk's start, a walk
//  made again and the pass's end sweep, so a branch left has lost its state
//  before it can draw again, as SwiftUI's removed views start afresh.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

/// How many sweeps dropped a subtree's state — one branch's, a dismissed
/// presentation's, or every branch a walk left — and how many entries they
/// visited between them (``StateStorage/branchDropCounts``): for a test that
/// counts what a frame of many flips costs.
package struct BranchDropCounts: Equatable, Sendable {
    /// Sweeps of the storage's tables.
    package var sweeps = 0
    /// Entries the sweeps asked about: stored values and tracked values.
    package var visits = 0
}

extension StateStorage {
    /// Whether a branch left in this walk is still to be swept.
    var hasLeftBranches: Bool { !leftBranches.isEmpty }

    /// Drops the state of `branch`, the branch a conditional has just left —
    /// everything below it and at it, as
    /// ``invalidateDescendants(of:includingItself:)`` with `includingItself`
    /// does — in one sweep with every other branch left before anything draws
    /// again (``sweepLeftBranches()``).
    func dropLeftBranch(_ branch: ViewIdentity) {
        leftBranches.insert(branch)
        droppedSubtrees.append((branch, true))
    }

    /// Notes that `branch`, the branch a conditional has just left, has gone
    /// from the screen though its state is kept (`keepsStateWhileHidden()`):
    /// not live this pass (``isLiveThisPass(_:)``), so that what a view has
    /// once each time it appears, as its `.defaultFocus`, it has again when it
    /// comes back.
    func noteHiddenBranch(_ branch: ViewIdentity, includingItself: Bool = true) {
        droppedSubtrees.append((branch, includingItself))
    }

    /// Sweeps the branches left so far if `branch`, about to draw, is one of
    /// them: a subtree drawn again in the walk that left it, with another
    /// answer, or a conditional drawn with no walk around it.
    func settleLeftBranch(beforeDrawing branch: ViewIdentity) {
        guard !leftBranches.isEmpty, leftBranches.contains(branch) else { return }
        sweepLeftBranches()
    }

    /// Drops the state of every branch left since the last sweep, in one
    /// pass over each table.
    ///
    /// Asked of every entry is whether it lies at a branch left or below one:
    /// the roots indexed once (``RetainedSubtreeIndex``, the prune's own),
    /// so an entry's chain is climbed once and every entry sharing an
    /// ancestor already judged stops there, rather than one climb per branch.
    func sweepLeftBranches() {
        guard !leftBranches.isEmpty else { return }
        let left = leftBranches
        leftBranches.removeAll(keepingCapacity: true)
        // One branch, the frame one `if` flips in: the climb to its depth
        // alone, with no index to build.
        if left.count == 1, let branch = left.first {
            dropState { $0 == branch || branch.isAncestor(of: $0) }
            return
        }
        var below = RetainedSubtreeIndex(roots: Array(left), expectedChecks: values.count &+ trackedValues.count)
        dropState { left.contains($0) || below.retains($0) }
    }
}
