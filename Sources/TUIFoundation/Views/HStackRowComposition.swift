//  🖥️ TUI — A Terminal UI framework for Swift
//  HStackRowComposition.swift
//
//  An eager row's layout, made once a pass at its place: the row's measure
//  lays its children out, and its draw, which follows at the same width, laid
//  them out again — every child measured a second time, the per-pass measure
//  memo serving each the answer the first pass had just stored, and the
//  arrays of the layout built again around them. On the `churn` stress page,
//  where every row changes on every frame so no row is drawn from a memo, that
//  second layout was 5.8% of the main thread. The draw now takes the layout
//  its measure made wherever the memo would have served it the same sizes.
//
//  The draw still resolves its own children. A resolution is not only a
//  function of the row's value: it records the arm of an `if` it draws, and
//  asks what is still leaving, and does both only when it draws. What the
//  draw resolved is checked against what the layout was made for.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIView

/// What an eager row's measure laid out: its children, the gaps between them
/// and the layout `_HStackCore.resolvedLayout` made of them, with what the
/// measure was asked under that a later ask at the same place and width can
/// still differ in. Kept for the pass by
/// ``RenderCache/composedOncePerPass(for:context:readsLayout:environment:tally:where:_:)``,
/// whose key holds the place, the width and the row's value.
///
/// The environment is trusted, as the per-pass measure memo trusts it: what
/// lays a row out is its children's measures, which the memo serves any ask
/// at the same place, width, value and height the same answer under whatever
/// environment asks — a draw under a scroll view's window (published for the
/// draw alone) included — and the distribution, which reads only those. A
/// row whose gaps or guides its children state is not kept: those are asked
/// of the children in the context, not measured.
final class HStackRowComposition {
    let children: [ChildView]
    let gaps: StackGaps
    let layout: ResolvedRowLayout
    /// The measure's `context.availableHeight`, which its children were
    /// measured under.
    let availableHeight: Int
    let hasExplicitWidth: Bool
    let hasExplicitHeight: Bool
    /// Whether an ask under a taller height would measure every child as this
    /// layout did: every answer it was built from natural, and none of them a
    /// child's minimum or a squeeze (``ResolvedRowLayout/childrenAreNatural``
    /// sees no minimum).
    let holdsAtAnyTallerHeight: Bool

    init(
        children: [ChildView], gaps: StackGaps, layout: ResolvedRowLayout, probedBelowIdeal: Bool,
        context: RenderContext
    ) {
        self.children = children
        self.gaps = gaps
        self.layout = layout
        self.availableHeight = context.availableHeight
        self.hasExplicitWidth = context.hasExplicitWidth
        self.hasExplicitHeight = context.hasExplicitHeight
        self.holdsAtAnyTallerHeight = !probedBelowIdeal && layout.childrenAreNatural
    }

    /// Whether an ask in `context` of `children` would lay them out as this
    /// did: they are the children it was made for, and the per-pass measure
    /// memo would serve each of their measures the answer this layout was
    /// built from. Under the measure's own height it would serve every one;
    /// under another, a natural answer serves any budget at least as tall as
    /// it is (``ViewSize/isNaturalSize``), and nothing else does.
    @MainActor func serves(_ children: [ChildView], in context: RenderContext) -> Bool {
        guard context.hasExplicitWidth == hasExplicitWidth, context.hasExplicitHeight == hasExplicitHeight,
            context.availableHeight == availableHeight
                || (holdsAtAnyTallerHeight && layout.tallestConsumedChild <= context.availableHeight),
            children.count == self.children.count
        else { return false }
        for index in children.indices where !children[index].isChild(as: self.children[index]) { return false }
        return true
    }
}

@MainActor extension _HStackCore {
    /// The gaps between an eager row's `children` and their layout, for its
    /// measure: kept for the pass, for the draw that follows
    /// (``drawnLayout(of:context:)``) and any measure after it, where the
    /// measure asks as a draw does — at the width the context holds, with no
    /// ideal-width ask, whose mark no draw carries — and no child states a
    /// gap or a guide. Any other ask is laid out here and kept nowhere.
    func measuredLayout(
        of children: [ChildView], widthLimit: Int, asksIdealWidth: Bool, context: RenderContext
    ) -> (gaps: StackGaps, layout: ResolvedRowLayout) {
        guard !asksIdealWidth, widthLimit == context.availableWidth, let cache = context.renderCache,
            !gapsAskChildren(children), !anyAlignmentGuide(in: children)
        else {
            let gaps = gaps(between: children, context: context)
            return (
                gaps,
                resolvedLayout(
                    children, gaps: gaps, availableWidth: widthLimit, asksIdealWidth: asksIdealWidth, context: context)
            )
        }
        let composition = cache.composedOncePerPass(
            for: self, context: context, environment: .trusted, tally: .rowLayouts,
            where: { $0.serves(children, in: context) },
            {
                let gaps = gaps(between: children, context: context)
                var probedBelowIdeal = false
                let layout = resolvedLayout(
                    children, gaps: gaps, availableWidth: widthLimit, context: context,
                    probedBelowIdeal: &probedBelowIdeal)
                return HStackRowComposition(
                    children: children, gaps: gaps, layout: layout, probedBelowIdeal: probedBelowIdeal,
                    context: context)
            })
        return (composition.gaps, composition.layout)
    }

    /// Whether this row's gaps between `children` are asked of them in its
    /// context, as a row given `spacing: nil` asks a child other than a
    /// spacer that may state one (``gaps(between:context:)``).
    private func gapsAskChildren(_ children: [ChildView]) -> Bool {
        resolvesSpacingPerPair && Content._statesSpacingPreference
            && StackGaps.askChildren(children, along: .horizontal)
    }

    /// The gaps between an eager row's `children` and their layout, for its
    /// draw: what this row's measure laid out at `context`'s place and width
    /// this pass, where the draw would lay them out the same, and otherwise
    /// laid out here.
    func drawnLayout(of children: [ChildView], context: RenderContext) -> (gaps: StackGaps, layout: ResolvedRowLayout) {
        if let kept = context.renderCache?.keptTrustedComposition(
            for: self, context: context, tally: .rowLayouts,
            where: { (kept: HStackRowComposition) in kept.serves(children, in: context) })
        {
            return (kept.gaps, kept.layout)
        }
        let gaps = gaps(between: children, context: context)
        return (gaps, resolvedLayout(children, gaps: gaps, availableWidth: context.availableWidth, context: context))
    }
}
