//  🖥️ TUI — A Terminal UI framework for Swift
//  LayoutCore+NoSize.swift
//
//  A `Layout` of no size: one that answers a width or a height of zero, and
//  takes no room, but whose subviews are drawn all the same, past its edges.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

@MainActor extension _LayoutCore {
    // Measured: `Tools/SwiftUIProbes/Custom layout placement (LAYOUT-UNPLACED, LAYOUT-ORDER)/layoutplace.out`, the
    // "zero" cases. The owner's ruling, 2026-12-28: such a layout's subviews, placed or not, are drawn as SwiftUI
    // draws them, but one squeezed to nothing is cut: deviation L24 in
    // Documentation/SwiftUI parity/Deliberate deviations from SwiftUI.md.
    /// Has the layout place `subviews` in `bounds`, and places those it left
    /// (``LayoutSubviews/placeUnplaced(in:proposal:)``). Returns the subviews
    /// whose placements are the ones to draw.
    ///
    /// SwiftUI cuts a layout's subviews at no edge of it. Here they are cut at
    /// the layout's edges, as a stack's are, but for a layout of no size, whose
    /// every subview would be lost: they are drawn whole past it
    /// (``LayoutPlacements/drawsPast``).
    ///
    /// One of no size is one that answers a zero width or height with room to
    /// spare, and does not say it is flexible there: a `ZStackLayout` of a
    /// `Color` answers zero too, and fills what its container then gives it.
    /// A layout squeezed to nothing (a stack out of rows on a short
    /// terminal, a `.frame(height: 0)`) is cut as it always was, or its
    /// subviews would run over the views below it. Where the layout is drawn
    /// with no room on a side the two look alike, so it is asked its size
    /// again, offered plenty there.
    ///
    /// A container draws a layout in the room it measured, so on a side the
    /// layout answered zero for, what it was offered is gone by the time it is
    /// drawn. It places its subviews as offered nothing in particular there,
    /// and a subview it passes that on to takes its ideal size
    /// (``LayoutSubview/offered(_:)``).
    func placing(
        _ subviews: LayoutSubviews, in bounds: CellRect, answering answer: ViewSize, proposal: ProposedViewSize,
        cache: inout L.Cache
    ) -> LayoutSubviews {
        guard answer.isOfNoSize else {
            place(subviews, in: bounds, proposal: proposal, cache: &cache)
            return subviews
        }
        var tight: Axis.Set = []
        if proposal.width == 0 { tight.insert(.horizontal) }
        if proposal.height == 0 { tight.insert(.vertical) }
        guard !tight.isEmpty else {
            // Offered room on both sides, and still of no size.
            subviews.placements.drawsPast = true
            place(subviews, in: bounds, proposal: proposal, cache: &cache)
            return subviews
        }
        let plenty = NaturalExtent.startingBudget(forVisible: 0)
        let roomy = subviews.withRoom(plenty, on: tight)
        var roomyCache = freshCache(roomy)
        let size = layout.sizeThatFits(
            proposal: ProposedViewSize(
                width: tight.contains(.horizontal) ? plenty : proposal.width,
                height: tight.contains(.vertical) ? plenty : proposal.height),
            subviews: roomy, cache: &roomyCache)
        guard size.isOfNoSize else {
            place(subviews, in: bounds, proposal: proposal, cache: &cache)
            return subviews
        }
        let offer = ProposedViewSize(
            width: tight.contains(.horizontal) ? nil : proposal.width,
            height: tight.contains(.vertical) ? nil : proposal.height)
        // A layout may keep in its cache what it measured for the proposal it then places by.
        roomyCache = freshCache(roomy)
        _ = layout.sizeThatFits(proposal: offer, subviews: roomy, cache: &roomyCache)
        roomy.placements.drawsPast = true
        place(roomy, in: bounds, proposal: offer, cache: &roomyCache)
        // What the caller may go on to ask the layout by (its guides).
        cache = roomyCache
        return roomy
    }

    private func place(
        _ subviews: LayoutSubviews, in bounds: CellRect, proposal: ProposedViewSize, cache: inout L.Cache
    ) {
        layout.placeSubviews(in: bounds, proposal: proposal, subviews: subviews, cache: &cache)
        subviews.placeUnplaced(in: bounds, proposal: proposal)
    }
}

extension ViewSize {
    /// Whether a side is zero and stays so, whatever room there is.
    fileprivate var isOfNoSize: Bool {
        (width <= 0 && !isWidthFlexible) || (height <= 0 && !isHeightFlexible)
    }
}

@MainActor extension LayoutSubviews {
    /// These subviews, unplaced, to be measured with `extent` cells of room on
    /// `sides`, where the layout is drawn with none.
    fileprivate func withRoom(_ extent: Int, on sides: Axis.Set) -> LayoutSubviews {
        var context = context
        if sides.contains(.horizontal) { context.availableWidth = extent }
        if sides.contains(.vertical) {
            context.availableHeight = extent
            context.hasExplicitHeight = false
        }
        return LayoutSubviews(
            children: storage.children, context: context, placements: LayoutPlacements(), rowIDs: storage.rowIDs,
            sourceIndices: storage.sourceIndices, mayStateSpacing: storage.mayStateSpacing, sidesWithoutRoom: sides)
    }
}

@MainActor extension LayoutSubview {
    /// `proposal`, or in a layout of no size drawn with no room on a side,
    /// `proposal` with this subview's ideal size there where it says nothing
    /// (``LayoutSubviewsStorage/sidesWithoutRoom``).
    ///
    /// Settled here rather than left to the subview, whose room in such a
    /// layout is only a budget to answer within: one with no ideal size, that
    /// fills what it is given (a `Color`), is offered nothing and draws
    /// nothing, where it would answer the whole budget.
    func offered(_ proposal: ProposedViewSize) -> ProposedViewSize {
        let sides = storage.sidesWithoutRoom
        guard !sides.isEmpty else { return proposal }
        var offer = proposal
        let budget = NaturalExtent.startingBudget(forVisible: 0)
        if sides.contains(.horizontal), proposal.width == nil {
            let ideal = child.measure(proposal: proposal, context: context.askingIdealWidth())
            offer.width = ideal.width < budget ? ideal.width : 0
        }
        if sides.contains(.vertical), proposal.height == nil {
            var probe = context
            probe.availableWidth = offer.width ?? context.availableWidth
            let ideal = NaturalExtent.answer(along: .vertical, context: probe, startingBudget: budget) {
                child.measure(proposal: offer, context: $0)
            }
            offer.height = ideal.fillsBudget ? 0 : ideal.size.height
        }
        return offer
    }
}
