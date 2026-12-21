//  🖥️ TUI — A Terminal UI framework for Swift
//  LayoutLineWindowing.swift
//
//  A lazy grid in scroll content, windowed as a lazy stack is: a layout whose
//  subviews fall into lines of a count it knows before measuring any
//  (`LineWindowedLayout`: ``LazyVGrid``'s), on more than one line, is drawn as
//  the rows of a lazy stack, one row a line. So the scroll view's request
//  pulls it as it pulls a column, and only the lines on screen are drawn,
//  however few the lines: a grid of cards beside an animation draws the cards
//  in sight. Past the lazy stack's threshold only those, and the few a lazy
//  stack samples, are measured too: the cost of a frame follows the viewport,
//  not the item count.
//
//  Unlike a flow's (`FlowLayoutWindowing.swift`), a grid's line breaks need no
//  item measured: line `k` holds items `k × n` up to `(k + 1) × n`, so a line
//  is built and laid out only when the stack asks for it, by the layout
//  itself, over that line's items alone, at the grid's width. Each item draws
//  at the identity it has when the grid is laid out whole, under the grid,
//  not under its line, so its state and focus are the same either way, and
//  survive its line being scrolled away and back (the stack keeps its
//  subtree's state).
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

/// How a ``LineWindowedLayout`` falls into lines at one proposal.
package struct LayoutLineShape: Sendable {
    /// The subviews on each line; the last may hold fewer.
    package let perLine: Int
    /// The width each line is laid out at: the whole layout's, so every line
    /// resolves the tracks the whole layout would.
    package let width: Int
    /// The lines between two lines.
    package let spacing: Int

    package init(perLine: Int, width: Int, spacing: Int) {
        self.perLine = perLine
        self.width = width
        self.spacing = spacing
    }
}

/// A layout whose subviews fall into lines down the page of a count it knows
/// before measuring any, each line laid out by the layout alone as it lays
/// that line out among the rest: a vertical lazy grid. In scroll content, one
/// of more than one line is drawn as a lazy stack of its lines
/// (`LayoutLineWindowing.swift`).
package protocol LineWindowedLayout: Layout {
    /// How the layout's `subviewCount` subviews fall into lines when offered
    /// `proposal`, or `nil` to be laid out whole.
    func lineShape(proposal: ProposedViewSize, subviewCount: Int) -> LayoutLineShape?
}

/// A windowed layout's line's place among the lines, as the id of its row in
/// the lazy stack the lines are drawn as: a key no `ForEach` id spells, so a
/// `scrollTo` of an item's id is never taken for a line.
package struct LayoutLineKey: IdentityKeySpelling {
    let line: Int

    package var identityKey: String { "\u{1}layout-line-\(line)" }
}

/// A windowed layout's line as the element of the loop its rows are made by.
/// Not `Equatable`, so the loop keeps no row by it: a line's items change with
/// the content, which its place does not say.
package struct LayoutLine: Identifiable {
    package let id: LayoutLineKey
    /// The lines it is one of, which the stack they are drawn as asks for the
    /// line an item lies in (`_VStackCore.layoutLines`).
    let lines: LayoutLines
}

/// The loop a windowed layout's lines are drawn by, one row a line.
typealias LayoutLineRows = ForEach<LazyMapCollection<Range<Int>, LayoutLine>, LayoutLineKey, _LayoutLine>

/// Where among a windowed layout's items the last one asked about lay: where
/// the next is looked for first (``LayoutLines/line(holdingKey:)``), kept at
/// the layout's identity. A reference, so moving it writes no state.
@MainActor
final class LayoutLineSearchHint {
    var ordinal = 0
}

/// A layout's subviews as lines, for the rows of the lazy stack they are drawn
/// as to lay out one at a time, at the identity the layout has (`parent`).
@MainActor
final class LayoutLines {
    let layout: any LineWindowedLayout
    let children: ChildViewCollection
    let shape: LayoutLineShape
    let parent: ViewIdentity
    let rowIDs: FlattenedRowIDs<AnyHashable>
    let mayStateSpacing: Bool
    let hint: LayoutLineSearchHint

    init(
        layout: any LineWindowedLayout, children: ChildViewCollection, shape: LayoutLineShape, parent: ViewIdentity,
        rowIDs: FlattenedRowIDs<AnyHashable>, mayStateSpacing: Bool, hint: LayoutLineSearchHint
    ) {
        self.layout = layout
        self.children = children
        self.shape = shape
        self.parent = parent
        self.rowIDs = rowIDs
        self.mayStateSpacing = mayStateSpacing
        self.hint = hint
    }

    /// How many lines there are.
    var count: Int { (children.count + shape.perLine - 1) / shape.perLine }

    /// The line holding the item a loop keys `key`, or `nil` when none does:
    /// what the stack the lines are drawn as goes by to find the row a focused
    /// control lies in, whose path names the item, not the line. Searched
    /// outward from the last one asked about, by the loop's keys, building no
    /// item: the focus moves an item or a row at a time, so the next is near.
    func line(holdingKey key: String) -> Int? {
        if let line = line(holdingRawKey: key) { return line }
        // A path's step spells a loop's key after the loop's place among the
        // content's views (`ChildView`'s `providerSlot`), digits and a `#`,
        // when the loop has siblings.
        guard let mark = key.firstIndex(of: "#"), mark > key.startIndex, key[..<mark].allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return line(holdingRawKey: String(key[key.index(after: mark)...]))
    }

    private func line(holdingRawKey key: String) -> Int? {
        let count = children.count
        guard count > 0 else { return nil }
        let start = min(hint.ordinal, count - 1)
        func found(_ ordinal: Int) -> Int {
            hint.ordinal = ordinal
            return ordinal / shape.perLine
        }
        for distance in 0..<count {
            let after = start + distance
            let before = start - distance
            if after >= count, before < 0 { break }
            if after < count, children.key(at: after) == key { return found(after) }
            if distance > 0, before >= 0, children.key(at: before) == key { return found(before) }
        }
        return nil
    }

    /// The ordinals of `line`'s subviews among the layout's.
    func ordinals(of line: Int) -> Range<Int> {
        let start = min(line * shape.perLine, children.count)
        return start..<min(start + shape.perLine, children.count)
    }

    /// The context `line`'s items measure and draw in: the line's own, at the
    /// layout's identity.
    private func itemContext(_ context: RenderContext, items: [ChildView]) -> RenderContext {
        var itemContext = context
        itemContext.identity = parent
        return itemContext.withholdingScrollWindow(from: items)
    }

    /// The proposal each line is laid out at.
    private var proposal: ProposedViewSize { ProposedViewSize(width: shape.width, height: nil) }

    /// `line`'s size, laid out by the layout alone.
    func size(of line: Int, context: RenderContext) -> ViewSize {
        let items = ordinals(of: line).map { children[$0] }
        let subviews = subviews(items, context: itemContext(context, items: items))
        return Self.size(layout, subviews: subviews, proposal: proposal)
    }

    /// `line` laid out: its items, where each lands, and its size.
    func run(of line: Int, context: RenderContext) -> LayoutLineRun {
        let items = ordinals(of: line).map { children[$0] }
        let itemContext = itemContext(context, items: items)
        let subviews = subviews(items, context: itemContext)
        let size = Self.place(layout, subviews: subviews, proposal: proposal)
        let members = subviews.placements.entries.map { entry in
            let child = items[entry.index]
            // Measured only for the side the placement left open: a size it
            // states whole is the item's, and asking would build it again.
            if let width = entry.proposal.width, let height = entry.proposal.height {
                return (child: child, x: entry.x, y: entry.y, size: ViewSize.fixed(width, height))
            }
            let measured = child.measure(proposal: entry.proposal, context: itemContext)
            return (
                child: child, x: entry.x, y: entry.y,
                size: ViewSize.fixed(
                    entry.proposal.width ?? measured.width, entry.proposal.height ?? measured.height)
            )
        }
        return LayoutLineRun(
            id: line, members: members, width: max(0, size.width), height: max(0, size.height))
    }

    /// Looks for `search`'s key among `line`'s items, as a stack looks among
    /// its rows (`_VStackCore.locateSizeThatFits`): by each item's own key,
    /// never building one a loop keys, and, while the search may go deeper,
    /// below each in turn. The items are the layout's rows, a level of them:
    /// a `scrollTo` of an item's id builds no item.
    func locate(_ search: ScrollKeyLocate, in line: Int, context: RenderContext) {
        let items = ordinals(of: line).map { children[$0] }
        if items.contains(where: { $0.matchesSeekKey(search.key) }) {
            search.found = true
            return
        }
        guard search.depth > 0 else {
            if !items.isEmpty { search.hasDeeperRows = true }
            return
        }
        search.depth -= 1
        defer { search.depth += 1 }
        var searching = context
        searching.identity = parent
        for item in items {
            _ = item.measure(proposal: proposal, context: searching)
            if search.found { return }
        }
    }

    private func subviews(_ items: [ChildView], context: RenderContext) -> LayoutSubviews {
        LayoutSubviews(
            children: items, context: context, placements: LayoutPlacements(), rowIDs: rowIDs,
            mayStateSpacing: mayStateSpacing)
    }

    private static func size<L: LineWindowedLayout>(
        _ layout: L, subviews: LayoutSubviews, proposal: ProposedViewSize
    ) -> ViewSize {
        var cache = layout.makeCache(subviews: subviews)
        layout.updateCache(&cache, subviews: subviews)
        return layout.sizeThatFits(proposal: proposal, subviews: subviews, cache: &cache)
    }

    /// Lays `subviews` out as one line, their placements landing in
    /// `subviews.placements`; the line's size.
    private static func place<L: LineWindowedLayout>(
        _ layout: L, subviews: LayoutSubviews, proposal: ProposedViewSize
    ) -> ViewSize {
        var cache = layout.makeCache(subviews: subviews)
        layout.updateCache(&cache, subviews: subviews)
        let size = layout.sizeThatFits(proposal: proposal, subviews: subviews, cache: &cache)
        let bounds = CellRect(x: 0, y: 0, width: max(0, size.width), height: max(0, size.height))
        layout.placeSubviews(in: bounds, proposal: proposal, subviews: subviews, cache: &cache)
        return size
    }
}

/// A windowed layout's line drawn as a lazy stack's row: its items laid out by
/// the layout, each at the identity it has under the layout.
nonisolated struct _LayoutLine: View, Renderable, Layoutable {
    let line: Int
    let lines: LayoutLines

    @MainActor var body: Never {
        fatalError("_LayoutLine renders via Renderable")
    }

    @MainActor func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        // A `scrollTo` searching below the stack's rows (`StackNestedSeek.swift`)
        // asks the line only whether the key lies among or below its items.
        if let search = ScrollKeyLocate.search(in: context), !search.marksTarget {
            lines.locate(search, in: line, context: context)
            return .zero
        }
        return lines.size(of: line, context: context)
    }

    @MainActor func renderToBuffer(context: RenderContext) -> FrameBuffer {
        lines.run(of: line, context: context).draw(parent: lines.parent, context: context)
    }
}

/// `StateStorage` property indices for a windowed layout (file-scope: a
/// generic type cannot hold static storage).
private enum LayoutLineStateIndex {
    /// The search hint (``LayoutLineSearchHint``). Negative: the box lives at
    /// the layout's own identity, at which it draws its content's views.
    /// Range -300, claimed in ``StateStorage/StateKey``'s table.
    static let searchHint = -300
}

@MainActor extension _VStackCore {
    /// The lines this stack draws a row of each, when it is the stack a
    /// windowed layout is drawn as: their views lie at this stack's identity,
    /// not under their rows', so the row a focused control lies in is the
    /// line holding its item (``LayoutLines/line(holdingKey:)``).
    var layoutLines: LayoutLines? {
        guard Content.self == LayoutLineRows.self else { return nil }
        return (content as? LayoutLineRows)?.data.first?.lines
    }
}

@MainActor extension _LayoutCore {
    /// The lazy stack a ``LineWindowedLayout`` of more than one line is drawn
    /// as in scroll content, its lines laid out at what `proposal` offers;
    /// `nil` for any other layout, one of a single line, or one outside scroll
    /// content, which is laid out whole as before.
    ///
    /// An existential, from a function never inlined, for the reason
    /// ``windowedFlow(width:context:)``'s is: so the stack is drawn by
    /// `_VStackCore`'s generic code, not a copy of it made for these rows.
    @inline(never)
    func windowedLines(proposal: ProposedViewSize, context: RenderContext) -> (any Layoutable)? {
        // The cast last: it is the one test here that costs anything, and
        // most layouts are not in scroll content.
        guard context.scrollContentOriginDepth != 0, !context.environment.drawsContainerRowsWhole,
            let lined = layout as? any LineWindowedLayout
        else { return nil }
        // Every grid of more than one line, however few its items: the stack
        // draws only the lines on screen whatever their count, measuring them
        // all where they are few, as a `LazyVStack` of rows does, so a grid of
        // cards beside an animation draws the cards in sight, not all of them.
        // One line is laid out whole: there is nothing to leave out.
        let children = resolveChildViewCollection(from: content, context: context)
        guard let shape = lined.lineShape(proposal: proposal, subviewCount: children.count), shape.perLine > 0,
            children.count > shape.perLine
        else { return nil }
        // The items' measures are kept for lines the stack measures and does
        // not draw — its samples, the lines above the band — and an entry
        // whose view no pass marked is pruned (`RenderCache.removeInactive`):
        // the layout keeps its subtree's, as a windowed flow does.
        if !context.isMeasuring { context.renderCache?.retainSubtree(context.identity) }
        let lines = LayoutLines(
            layout: lined, children: children, shape: shape, parent: context.identity,
            rowIDs: FlattenedRowIDs<AnyHashable>(content: content, children: []),
            mayStateSpacing: Content._statesSpacingPreference, hint: Self.searchHint(context: context))
        return _VStackCore(
            alignment: .leading, spacing: shape.spacing, overflow: .window,
            content: ForEach((0..<lines.count).lazy.map { LayoutLine(id: LayoutLineKey(line: $0), lines: lines) }) {
                _LayoutLine(line: $0.id.line, lines: $0.lines)
            })
    }

    /// The search hint kept at this layout's identity, or a fresh one where
    /// there is no state to keep it in.
    private static func searchHint(context: RenderContext) -> LayoutLineSearchHint {
        guard let stateStorage = context.stateStorage else { return LayoutLineSearchHint() }
        let key = StateStorage.StateKey(identity: context.identity, propertyIndex: LayoutLineStateIndex.searchHint)
        let box: StateBox<LayoutLineSearchHint> = stateStorage.storage(for: key, default: LayoutLineSearchHint())
        stateStorage.markActive(context.identity)
        return box.value
    }
}
