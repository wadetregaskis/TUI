//  🖥️ TUI — A Terminal UI framework for Swift
//  CoveredNavigationRoot.swift
//
//  The flag a `NavigationStack` sets on its root while a screen is pushed
//  over it, and what a lazy container does under it: draws none of its rows,
//  and keeps their state for the pop (A-NAVHIDDEN-1 (b), owner, 2026-11-30).
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

extension EnvironmentValues {
    private struct IsCoveredByPushedScreenKey: EnvironmentKey {
        static let defaultValue = false
    }

    // Owner's ruling A-NAVHIDDEN-1 (b), 2026-11-30: no covered lazy rows drawn; recorded in
    // Documentation/SwiftUI parity/Deliberate deviations from SwiftUI.md.
    /// Whether this subtree is a `NavigationStack`'s root, or a pushed screen,
    /// under another: drawn off-screen, its buffer dropped, only so that its body runs
    /// (its `@State`, its `.navigationDestination(for:)` closures and its title
    /// stay current, as SwiftUI's covered root's do).
    ///
    /// Under it every lazy container — the lazy stacks and grids, `List` and
    /// `Table` — draws none of its rows and keeps their state, and a
    /// `ScrollView` keeps its position (``RenderContext/drawsNoLazyRows()``).
    /// SwiftUI evaluates no covered `List`'s or `Table`'s rows; it does
    /// evaluate a covered lazy stack's and grid's changed rows, so for those
    /// this is a deliberate deviation.
    ///
    /// Set on the context a covered screen is drawn in
    /// (`NavigationCoordinator.renderCovered`), and nowhere else. The screen
    /// on top is drawn from the stack's own context, without it.
    package var isCoveredByPushedScreen: Bool {
        get { self[IsCoveredByPushedScreenKey.self] }
        set { self[IsCoveredByPushedScreenKey.self] = newValue }
    }
}

extension RenderContext {
    /// Whether a lazy container drawn here draws none of its rows, because it
    /// is in a navigation stack's covered root (``EnvironmentValues/isCoveredByPushedScreen``);
    /// when it is, keeps everything the container holds for when it is drawn
    /// again.
    ///
    /// A container that is told `true` returns at once, measuring `.zero` (or
    /// what it measures without building a row) and drawing an empty buffer:
    /// no row is built, re-checked, measured or drawn, so none of a row's
    /// `onChange`, `.task`, `onAppear` or registrations runs until the pop,
    /// whose frame draws the rows with the state they had.
    ///
    /// Kept on the render path, as a window keeps the rows it skips: the
    /// container's own state (its scroll position, its focus memory, a lazy
    /// stack's window) by marking its identity, its rows' `@State` and
    /// `onChange` baselines by retaining its subtree, and its rows' memo
    /// entries by retaining them in the render cache, so the pop's frame can
    /// serve them.
    ///
    /// The read is declared as one no memo keys on
    /// (``VolatileReadTracker/recordCoverableUnkeyedRead()``): what a memo above the
    /// container stores here lacks the rows, and served after the pop, or
    /// under a modal's backdrop, it would draw a list with none.
    @MainActor package func drawsNoLazyRows() -> Bool {
        guard environment.isCoveredByPushedScreen else { return false }
        environment.volatileReadTracker?.recordCoverableUnkeyedRead()
        if !isMeasuring {
            stateStorage?.markActive(identity)
            stateStorage?.retainSubtree(identity)
            renderCache?.retainSubtree(identity)
        }
        return true
    }

    /// What a covered `List` or `Table` measures (``drawsNoLazyRows()``): the
    /// space it is offered, flexibly, as either measures by default without
    /// building a row, so the views around it in the covered root are laid out
    /// where they were. A hugging or a pulled one, which asks its rows for its
    /// size, asks none of them here.
    package func coveredCollectionSize(proposal: ProposedViewSize) -> ViewSize {
        ViewSize(
            width: fillingWidth(proposal: proposal), height: proposal.height ?? availableHeight,
            isWidthFlexible: true, isHeightFlexible: true)
    }
}
