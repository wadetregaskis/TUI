//  🖥️ TUI — A Terminal UI framework for Swift
//  CoveredScreenKeep.swift
//
//  What spares a navigation stack's covered screens their hidden render on a
//  frame in which nothing they were rendered from has changed.
//
//  A covered screen is rendered for what its body declares and for nothing it
//  draws, and every frame of the stack walked it, the root's included: a still
//  stack eight deep ran nine bodies for each of them. This is the value memo
//  (`renderValueMemoized`) round that render, so its journal, its leases, its
//  retention and its invalidations are the ones every kept view has: a write at
//  the screen, below it or above it, or to an `@Observable` it read, drops what
//  is kept, and a hit keeps its state and says its presence again. What is new
//  is the key, below, and that the buffer kept is an empty one.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

/// Where a covered screen's entry is filed: beside a live view's memo at the
/// same identity (`plainMemoSlot`), which draws the screen when it is on top.
private let coveredScreenSlot = 0x61D8_4B35

/// What a covered screen's hidden render is kept under.
private struct CoveredScreenKey {
    /// The screen's view, as the frame has it.
    let view: AnyView
    /// Which declaration made ``view``, or `nil` for a stack's root, which the
    /// view around the stack makes.
    let declaration: UInt64?
    /// Which path the stack had: what a screen declares may read it.
    let path: UInt64
    let plans: ValueHashPlans
    let stamp: EnvironmentStamp?
}

extension CoveredScreenKey: Equatable {
    /// The path and the environment first, then the view by its fields.
    ///
    /// Closures in it are passed over, as the plain memo passes over a view's
    /// (`PlainKey`), only where the same declaration made both views: it built
    /// the same ones. A root's are the view around the stack's, whose every
    /// change drops the entry or makes it a suspect, compared strictly
    /// (``CoveredScreenRow``). A pushed screen's are not made above it but
    /// beside it, by a `navigationDestination(for:)` or a link on another
    /// screen, which reaches this one by declaring itself again: then a closure
    /// counts as changed, since it may have captured what did.
    ///
    /// A view nothing can compare (an existential in it, say) is the same only
    /// where the same declaration made it of the same path; a root like that is
    /// rendered every frame, as every root was.
    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        guard lhs.path == rhs.path, let left = lhs.stamp, let right = rhs.stamp,
            left === right || left.isEquivalent(to: right)
        else { return false }
        let sameDeclaration = lhs.declaration == rhs.declaration
        if AnyView.valuesEqual(lhs.view, rhs.view, strict: !sameDeclaration, plans: lhs.plans) { return true }
        return sameDeclaration && lhs.declaration != nil
            && lhs.view.erasedViewType == rhs.view.erasedViewType
            && lhs.plans.comparison(for: lhs.view.erasedViewType) == nil
    }
}

/// What a kept covered screen is re-checked by after a write above the stack:
/// strictly, as a plain composite is (`PlainRow`).
private struct CoveredScreenRow: Equatable {
    let view: AnyView
    let plans: ValueHashPlans

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        AnyView.valuesEqual(lhs.view, rhs.view, strict: true, plans: lhs.plans)
    }
}

extension RenderContext {
    /// Runs `render`, a covered navigation screen's hidden render at this
    /// context's identity, unless the last one still stands: the screen's
    /// `view`, this environment and the stack's `path` are the same, and nothing
    /// the render read or holds was written since.
    ///
    /// Skipped, what the render keeps alive is kept as any served view's is: its
    /// state, what it observes, and what it recorded in the effect journal
    /// against THIS context's channels. What it registered in the throwaway
    /// channels it was isolated in is not made again: nobody hears those.
    ///
    /// - Parameters:
    ///   - view: The screen's view, compared and never drawn from here.
    ///   - declaration: Which declaration made it, or `nil` for a root.
    ///   - path: Which path the stack has, by a number that moves with it.
    ///   - render: Renders the screen, and returns whether it may be left out
    ///     while nothing changes: whether it did nothing that has to be done
    ///     every frame (``VolatileReadTracker/mayRestWhileCovered``).
    @MainActor
    package func keepingCoveredScreen(
        _ view: AnyView, declaration: UInt64?, path: UInt64, render: () -> Bool
    ) {
        guard !isMeasuring, let cache = renderCache, cache.plainMemo.isOn, cache.volatileReadTracker != nil else {
            _ = render()
            return
        }
        let plans = cache.valueHashPlans
        _ = renderValueMemoized(
            key: CoveredScreenKey(
                view: view, declaration: declaration, path: path, plans: plans,
                stamp: cache.revalidation.stamps.stamp(of: environment)),
            viewType: view.erasedViewType, context: self, slot: coveredScreenSlot,
            build: { CoveredScreenRow(view: view, plans: plans) },
            render: { _, context in
                if !render() { context.environment.volatileReadTracker?.recordRenderSideEffect() }
                return FrameBuffer()
            })
    }
}
