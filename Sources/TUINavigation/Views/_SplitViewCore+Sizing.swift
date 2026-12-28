//  🖥️ TUI — A Terminal UI framework for Swift
//  _SplitViewCore+Sizing.swift
//
//  How a split view shares its extent among its panes: a fresh start, or the
//  sizes last set, rescaled and held inside the panes' bounds.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

extension _SplitViewCore {
    /// The panes' sizes for `total` cells, less the `dividerCells` the
    /// dividers take (``SplitDividerJoin/cells``): while there are as many panes as
    /// before, the sizes last set (``SplitPaneSizes/reference``), rescaled to
    /// the new total when the split itself changed size; otherwise a fresh
    /// start — a pane whose frame names an ideal extent at that, a child that
    /// sizes to its content at its natural extent, the filling children
    /// sharing the rest, or the last child taking it when none fills. Either
    /// way held inside the panes' bounds. A `hidden` pane, a collapsed one, has
    /// no cells, and the pane beside it the ones it had
    /// (``SplitPaneSizes/settle(_:hidden:bounds:)``).
    ///
    /// `across` is the extent the panes have across the split, or `nil`
    /// where a measure asks before there is one
    /// (``paneHeightsBesideOneAnother(_:proposal:dividerCells:context:)``).
    func resolvedSizes(
        _ panes: SplitPaneSizes, children: [ChildView], bounds: [SplitPaneBounds], hidden: [Bool], total: Int,
        dividerCells: Int, across: Int?, context: RenderContext
    ) -> [Int] {
        let count = children.count
        let showing = hidden.indices.filter { !hidden[$0] }
        let available = max(showing.count, total - dividerCells)
        var stored = panes.sizes
        // Another layout of the panes: the sizes of the last one are not
        // theirs. They start as they stood when last in this layout, if ever.
        if panes.layout != layout {
            panes.layout = layout
            panes.reference = nil
            panes.resolved = []
            panes.collapsed = [:]
            stored = []
        }
        let arrangement = SplitPaneSizes.Arrangement(layout: layout, count: count)
        // As many panes as some earlier frame had: they start as they stood then.
        if stored.count != count {
            panes.collapsed = [:]
            if let earlier = panes.remembered[arrangement] {
                panes.reference = earlier
                panes.resolved = earlier.sizes
                stored = earlier.sizes
            }
        }
        defer {
            if let reference = panes.reference {
                let open = SplitPaneSizes.expanded(reference.sizes, collapsed: panes.collapsed, bounds: bounds)
                panes.remembered[arrangement] = (open, open.reduce(0, +))
            }
        }
        // Its panes' height (``sizeThatFits``), each pane at its own every
        // frame until a divider moves (which sets a reference to scale from):
        // the first frame's measuring walk lays the split out in the lines
        // down to the viewport's bottom, and the sizes it left, scaled up, cut
        // the top pane.
        let fitsContent = axis == .vertical && !context.hasExplicitHeight
        if stored.count == count, stored.indices.allSatisfy({ stored[$0] >= 1 || panes.collapsed[$0] != nil }),
            !fitsContent || stored != panes.resolved || panes.reference != nil
        {
            // A divider moved since the last render, or nothing set yet: what
            // stands now is what later sizes scale from.
            if stored != panes.resolved || panes.reference?.sizes.count != count {
                panes.reference = (stored, stored.reduce(0, +))
            }
            let reference = panes.settle(
                panes.reference ?? (stored, stored.reduce(0, +)), hidden: hidden, bounds: bounds)
            panes.reference = reference
            let sizes = reference.total == available ? reference.sizes : Self.rescaled(reference.sizes, to: available)
            return Self.fitted(
                sizes, within: Self.held(bounds, hidden: hidden), total: available, givingFirst: showing.reversed())
        }
        panes.reference = nil
        panes.collapsed = [:]
        guard showing.count < count else {
            return freshSizes(children, bounds: bounds, available: available, across: across, context: context)
        }
        if fitsContent {
            // Its panes' height, which a collapsed one is not in: the others
            // each at their own.
            let shown = freshSizes(
                showing.map { children[$0] }, bounds: showing.map { bounds[$0] }, available: available,
                across: across, context: context)
            var sizes = Array(repeating: 0, count: count)
            for (index, size) in zip(showing, shown) { sizes[index] = size }
            for index in hidden.indices where hidden[index] {
                let own = children[index].measure(
                    proposal: ProposedViewSize(width: across, height: nil), context: context)
                panes.collapsed[index] = SplitPaneSizes.Kept(
                    size: max(1, bounds[index].ideal ?? own.height), total: available)
            }
            return sizes
        }
        // As every pane would start, and then the collapsed ones collapsed, so
        // that they open to where they would have started.
        let open = freshSizes(
            children, bounds: bounds, available: max(count, total - dividerCells), across: across, context: context)
        let settled = panes.settle((open, open.reduce(0, +)), hidden: hidden, bounds: bounds)
        let sizes = settled.total == available ? settled.sizes : Self.rescaled(settled.sizes, to: available)
        return Self.fitted(
            sizes, within: Self.held(bounds, hidden: hidden), total: available, givingFirst: showing.reversed())
    }

    /// `bounds` for panes of which some are `hidden`: those take no cells.
    private static func held(_ bounds: [SplitPaneBounds], hidden: [Bool]) -> [SplitPaneBounds] {
        zip(bounds, hidden).map { pane, isHidden in isHidden ? SplitPaneBounds(minimum: 0, maximum: 0) : pane }
    }

    /// The sizes a split of `children` starts at, `available` cells between
    /// them, as ``resolvedSizes`` says.
    private func freshSizes(
        _ children: [ChildView], bounds: [SplitPaneBounds], available: Int, across: Int?, context: RenderContext
    ) -> [Int] {
        let proposal =
            axis == .horizontal
            ? ProposedViewSize(width: nil, height: across) : ProposedViewSize(width: across, height: nil)
        let natural = children.map { $0.measure(proposal: proposal, context: context) }
        // A pane that names where it starts is placed there, not shared out.
        let fills = zip(natural, bounds).map { size, pane in
            pane.ideal == nil && (axis == .horizontal ? size.isWidthFlexible : size.isHeightFlexible)
        }
        var sizes = zip(natural, bounds).enumerated().map { index, pane in
            fills[index] ? 0 : max(1, pane.1.ideal ?? extent(of: pane.0))
        }
        let fixed = sizes.reduce(0, +)
        let flexibleIndices = fills.indices.filter { fills[$0] }
        // The panes that fill give and take first, then the rest; each from
        // the last.
        let order = flexibleIndices.reversed() + fills.indices.reversed().filter { !fills[$0] }
        // Given exactly its panes' height — as scroll content and `.fixedSize`
        // give it, where that is its height (``sizeThatFits``) — each pane at
        // its own: split evenly, a top pane taller than half the panes was cut.
        // Given more, with no pane to fill it, still the even split.
        if flexibleIndices.isEmpty, fixed == available {
            return Self.fitted(sizes, within: bounds, total: available, givingFirst: order)
        }
        if fixed > available || flexibleIndices.isEmpty {
            // Too little room for the natural sizes, or nothing to take the
            // rest: an even split, the remainder to the last pane.
            return Self.fitted(Self.evenly(available, among: children.count), within: bounds, total: available, givingFirst: order)
        }
        let shares = Self.evenly(available - fixed, among: flexibleIndices.count)
        for (share, index) in zip(shares, flexibleIndices) { sizes[index] = share }
        return Self.fitted(sizes.map { max(1, $0) }, within: bounds, total: available, givingFirst: order)
    }

    /// `sizes` held inside their panes' `bounds`, still summing to `total`:
    /// each clamped, then the difference taken up — or given back — by the
    /// panes in `order` that have room. Where none has, the split still fills
    /// what it was offered: the panes in `order` give way, past their bounds,
    /// down to a cell each, and any room left over goes to the first of them.
    private static func fitted(
        _ sizes: [Int], within bounds: [SplitPaneBounds], total: Int, givingFirst order: [Int]
    ) -> [Int] {
        guard bounds.count == sizes.count, !bounds.allSatisfy({ $0 == .free }) else { return sizes }
        var result = zip(sizes, bounds).map { size, pane in pane.clamp(size) }
        var excess = total - result.reduce(0, +)
        for index in order where excess != 0 {
            let room = excess > 0 ? bounds[index].maximum - result[index] : bounds[index].minimum - result[index]
            let step = excess > 0 ? min(excess, room) : max(excess, room)
            result[index] += step
            excess -= step
        }
        for index in order where excess < 0 {
            let step = max(excess, 1 - result[index])
            result[index] += step
            excess -= step
        }
        if excess > 0, let first = order.first { result[first] += excess }
        return result
    }

    /// `total` in `count` near-equal whole parts, dividing last so none is lost.
    private static func evenly(_ total: Int, among count: Int) -> [Int] {
        guard count > 0 else { return [] }
        return (0..<count).map { index in (index + 1) * total / count - index * total / count }
    }

    /// `sizes` scaled in proportion to sum to `total`, each at least a cell but
    /// for a collapsed pane, which has none, the rounding error to the last pane
    /// that shows. When clamping small panes up to 1
    /// pushes the sum past `total`, trims excess from the largest panes down to
    /// 1 so the result never overflows `total`.
    static func rescaled(_ sizes: [Int], to total: Int) -> [Int] {
        guard !sizes.isEmpty else { return [] }
        let sum = max(1, sizes.reduce(0, +))
        var scaled = sizes.map { $0 == 0 ? 0 : max(1, $0 * total / sum) }
        var excess = scaled.reduce(0, +) - total
        if excess < 0 {
            scaled[scaled.lastIndex { $0 > 0 } ?? scaled.count - 1] += -excess
        } else if excess > 0 {
            for index in scaled.indices.sorted(by: { scaled[$0] > scaled[$1] }) where excess > 0 {
                let trim = min(excess, max(0, scaled[index] - 1))
                scaled[index] -= trim
                excess -= trim
            }
        }
        return scaled
    }
}

extension _SplitViewCore {
    /// How tall each pane of a horizontal split is at the width the render
    /// gives it, offered no height, a collapsed one none: what the split's
    /// natural height is the tallest of.
    ///
    /// The widths are the render's own (``resolvedSizes``), worked out in a
    /// copy of the sizes kept, so the measure writes nothing: measured with no
    /// width proposed, each pane's lines were counted as if it were alone
    /// across the split, and a pane whose text wraps at its share was cut.
    func paneHeightsBesideOneAnother(
        _ children: [ChildView], hidden: [Bool], proposal: ProposedViewSize, dividerCells: Int,
        context: RenderContext
    ) -> [Int] {
        let kept =
            context.stateStorage?.existingStorage(
                for: StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.sizes))
            as StateBox<SplitPaneSizes>?
        let widths = resolvedSizes(
            kept?.value.copyForMeasuring() ?? SplitPaneSizes(), children: children,
            bounds: children.map { SplitPaneBounds.of($0.wrappedView, along: axis) }, hidden: hidden,
            total: max(0, proposal.width ?? context.availableWidth), dividerCells: dividerCells, across: nil,
            context: context)
        return zip(zip(children, hidden), widths).map { pane, width in
            pane.1 ? 0 : pane.0.measure(
                proposal: ProposedViewSize(width: width, height: nil),
                context: context.withAvailableSize(width: width, height: context.availableHeight)
            ).height
        }
    }
}
