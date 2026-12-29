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
//  And the children it was made for, where the row's content is views that
//  are each one child (`View.contentIsItsElements`): resolving those gives the
//  same views at any time in the pass, and the draw resolving them again was
//  4.5% of `churn`. Any other content the draw resolves itself: a resolution
//  of it is not only a function of the row's value — it records the arm of an
//  `if` it draws, and asks what is still leaving, and does both only when it
//  draws — and what the draw resolved is checked against what the layout was
//  made for.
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
    /// Whether ``children`` are what resolving the row's content gives at any
    /// time in the pass (`View.contentIsItsElements`), so a draw may take them
    /// rather than resolve its own.
    let childrenAreTheContent: Bool
    let gaps: StackGaps
    let layout: ResolvedRowLayout
    /// The measure's `context.availableWidth`, which it was laid out at: a
    /// row's compositions are kept one to a place, whatever the width
    /// (``PassCompositionEnvironment/trusted``).
    let availableWidth: Int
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
        children: [ChildView], childrenAreTheContent: Bool, gaps: StackGaps, layout: ResolvedRowLayout,
        probedBelowIdeal: Bool, context: RenderContext
    ) {
        self.children = children
        self.childrenAreTheContent = childrenAreTheContent
        self.gaps = gaps
        self.layout = layout
        self.availableWidth = context.availableWidth
        self.availableHeight = context.availableHeight
        self.hasExplicitWidth = context.hasExplicitWidth
        self.hasExplicitHeight = context.hasExplicitHeight
        self.holdsAtAnyTallerHeight = !probedBelowIdeal && layout.childrenAreNatural
    }

    /// Whether an ask in `context` would measure this layout's children as it
    /// did: whether the per-pass measure memo would serve each of their
    /// measures the answer this layout was built from. Under the measure's own
    /// height it would serve every one; under another, a natural answer serves
    /// any budget at least as tall as it is (``ViewSize/isNaturalSize``), and
    /// nothing else does.
    func serves(in context: RenderContext) -> Bool {
        guard context.availableWidth == availableWidth, context.hasExplicitWidth == hasExplicitWidth,
            context.hasExplicitHeight == hasExplicitHeight
        else { return false }
        return context.availableHeight == availableHeight
            || (holdsAtAnyTallerHeight && layout.tallestConsumedChild <= context.availableHeight)
    }

    /// Whether `children`, as a container resolved them again, are the
    /// children this layout was made for.
    @MainActor func lays(out children: [ChildView]) -> Bool {
        guard children.count == self.children.count else { return false }
        for index in children.indices where !children[index].isChild(as: self.children[index]) { return false }
        return true
    }
}

extension View {
    /// Whether a container resolving content of this type gets its views
    /// themselves, each one child: a tuple of views none of which is a provider of
    /// children or a view of the app's own whose body may be several, or one such
    /// view. Resolving that is the tuple splice's plain path for every element
    /// (`TupleView.appendChildViews`), which reads nothing but the value, records
    /// nothing and asks no store; any other content may (an `if` records the arm
    /// it draws, an `if` without `else` asks what is leaving, a body reads the
    /// environment).
    ///
    /// Asked once per type and kept (`BodyWitnessMemo.contentIsItsElements`): a
    /// conformance cast per element, worked out on every row's measure, was 1.0%
    /// of `churn`. A pure function of the type, so the memo is the exemption the
    /// rules give one; it holds no answer a type could change.
    static var contentIsItsElements: Bool {
        unsafe BodyWitnessMemo.answer(in: BodyWitnessMemo.contentIsItsElements, for: self) {
            if let tuple = self as? any ElementwiseResolving.Type { return tuple.elementsAreEachOneChild }
            return isOneChild
        }
    }

    /// Whether a view of this type is one child, itself, to the container
    /// resolving it, whatever its value.
    fileprivate static var isOneChild: Bool {
        !(self is any ChildViewProvider.Type) && !Self._handsOverChildren
    }
}

/// A tuple of views, asked whether each of its elements is one child
/// (``View/contentIsItsElements``).
@MainActor
private protocol ElementwiseResolving {
    static var elementsAreEachOneChild: Bool { get }
}

@MainActor extension TupleView: ElementwiseResolving {
    fileprivate static var elementsAreEachOneChild: Bool {
        var all = true
        func check<T: View>(_: T.Type) {
            if all, !T.isOneChild { all = false }
        }
        repeat check((each V).self)
        return all
    }
}

@MainActor extension _HStackCore {
    /// The gaps between an eager row's `children` and their layout, for its
    /// measure: kept for the pass, for the draw that follows
    /// (``drawnRow(context:)``) and any measure after it, where the
    /// measure asks as a draw does — at the width the context holds, with no
    /// ideal-width ask, whose mark no draw carries — and no child states a
    /// gap or a guide. Any other ask is laid out here and kept nowhere, as is
    /// any under a walk that sizes rows it will not draw
    /// (``RenderCache/sizingRowsItWillNotDraw(_:)``).
    func measuredLayout(
        of children: [ChildView], widthLimit: Int, asksIdealWidth: Bool, context: RenderContext
    ) -> (gaps: StackGaps, layout: ResolvedRowLayout) {
        guard !asksIdealWidth, widthLimit == context.availableWidth, let cache = context.renderCache,
            cache.keepsRowLayouts, !gapsAskChildren(children), !AlignmentGuideQuery.vertical(alignment).mayBeExplicit(in: children)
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
            keepsView: !Content.contentIsItsElements, where: { $0.serves(in: context) && $0.lays(out: children) },
            {
                let gaps = gaps(between: children, context: context)
                var probedBelowIdeal = false
                let layout = resolvedLayout(
                    children, gaps: gaps, availableWidth: widthLimit, context: context,
                    probedBelowIdeal: &probedBelowIdeal)
                return HStackRowComposition(
                    children: children, childrenAreTheContent: Content.contentIsItsElements, gaps: gaps,
                    layout: layout, probedBelowIdeal: probedBelowIdeal, context: context)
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

    /// An eager row's children, the gaps between them and their layout, for
    /// its draw (`nil` for no children laid out): what this row's measure
    /// laid out at `context`'s place and width this pass, where the draw would
    /// lay them out the same, and otherwise resolved and laid out here. The
    /// measure's children too, where they are the row's content
    /// (``HStackRowComposition/childrenAreTheContent``); any other content is
    /// resolved here and checked against them.
    ///
    /// A composition the context serves counts as served
    /// (``RenderCache/rowLayoutCounts``) though the children resolved here
    /// turn out not to be the ones it was made for.
    func drawnRow(context: RenderContext) -> (split: StackChildren, gaps: StackGaps, layout: ResolvedRowLayout?) {
        let kept = context.renderCache?.keptTrustedComposition(
            for: self, context: context, tally: .rowLayouts,
            where: { (kept: HStackRowComposition) in kept.serves(in: context) })
        // Content that is its elements has none leaving (only an `if` keeps
        // the slot of a view that has left), so all of it is laid out.
        if let kept, kept.childrenAreTheContent {
            return (StackChildren(laidOut: kept.children, departing: []), kept.gaps, kept.layout)
        }
        // A view that has left takes no room, and is drawn where it was while
        // its removal plays (`StackGlide`).
        let split = StackChildren.children(of: content, context: context)
        let children = split.laidOut
        guard !children.isEmpty else { return (split, StackGaps(uniform: spacing), nil) }
        if let kept, kept.lays(out: children) { return (split, kept.gaps, kept.layout) }
        // Measured as they are drawn: without the scroll window where none of
        // them is at its origin (`renderClip`, WINDOW-KEY-2).
        let rowsContext = context.withholdingScrollWindow(from: [children, split.departing].joined())
        let gaps = gaps(between: children, context: rowsContext)
        return (
            split, gaps,
            resolvedLayout(children, gaps: gaps, availableWidth: context.availableWidth, context: rowsContext)
        )
    }
}
