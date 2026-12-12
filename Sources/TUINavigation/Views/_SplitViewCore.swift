//  🖥️ TUI — A Terminal UI framework for Swift
//  _SplitViewCore.swift
//
//  The split views' and the inspector's core: lays the panes out along an axis
//  with a one-cell divider between each pair.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

/// `StateStorage` property indices for ``_SplitViewCore``: the sizes, then a
/// focus id and a handler per divider at a base offset by its index. The core
/// renders its children at identities of their own, so its slots share an
/// identity with nothing that holds `@State`.
enum SplitPaneStateIndex {
    static let sizes = 0
    static let dividerFocusIDBase = 1_000
    static let dividerHandlerBase = 2_000
}

// MARK: - Core

/// Lays the children along `axis` with a divider between each pair, at the
/// sizes ``SplitPaneSizes`` holds: a rule a cell wide, or, beside a pane that
/// draws a box, the box's edge (``SplitDividerJoin``).
struct _SplitViewCore<Content: View>: View, Renderable, Layoutable {
    let axis: Axis

    /// Which arrangement of its panes the owner draws, for an owner that draws
    /// more than one at the same identity — an inspector, at whichever edge it
    /// is placed. Sizes are kept apart for each: a pane's place and extent in
    /// one mean nothing in another.
    let layout: Int
    let content: Content

    init(axis: Axis, layout: Int = 0, @ViewBuilder content: () -> Content) {
        self.axis = axis
        self.layout = layout
        self.content = content()
    }

    var body: Never {
        fatalError("_SplitViewCore renders via Renderable")
    }

    typealias StateIndex = SplitPaneStateIndex

    // The flexible answer was SCROLL-FIT finding P7.
    /// Fills what it is offered, as a split view in a window does; on an axis
    /// with no offer, its children's natural extent.
    ///
    /// Asked how tall it would be with nothing to stop it (a scroll view's
    /// content, `.fixedSize`: ``fitsContentHeight(proposal:context:)``), that
    /// natural height is fixed — the tallest pane's beside one another, the
    /// panes' and their dividers' one above another — and a vertical split
    /// lays each pane out at its own (``resolvedSizes``). Flexible there, it
    /// took the scroll view's viewport when its panes were shorter and the
    /// measuring ladder's first rung, 4,096 lines, when they were taller, the
    /// rows past it out of reach; and a vertical split cut its top pane even
    /// when the panes fitted.
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        let children = resolveChildViews(from: content, context: context)
        let fitsContent = fitsContentHeight(proposal: proposal, context: context)
        let paneProposal =
            fitsContent && axis == .vertical ? ProposedViewSize(width: proposal.width, height: nil) : .unspecified
        let natural = children.map { $0.measure(proposal: paneProposal, context: context) }
        let dividers = SplitDividerJoin.joins(of: children).reduce(0) { $0 + $1.cells }
        let along = natural.reduce(0) { $0 + extent(of: $1) } + dividers
        let across = natural.map { crossExtent(of: $0) }.max() ?? 0
        return ViewSize(
            width: proposal.width ?? (axis == .horizontal ? along : across),
            height: proposal.height ?? (axis == .horizontal ? across : along),
            isWidthFlexible: true, isHeightFlexible: !fitsContent)
    }

    // SCROLL-FIT.
    /// Whether the split is asked how tall it would be with nothing to stop
    /// it: no height proposed, offered the natural-extent ladder's budget,
    /// given none.
    private func fitsContentHeight(proposal: ProposedViewSize, context: RenderContext) -> Bool {
        proposal.height == nil && !context.hasExplicitHeight
            && isNaturalExtentBudget(context.availableHeight)
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        let children = resolveChildViews(from: content, context: context)
        guard !children.isEmpty, let stateStorage = context.stateStorage else { return FrameBuffer() }
        let width = max(0, context.availableWidth)
        let height = max(0, context.availableHeight)
        let total = axis == .horizontal ? width : height
        let across = axis == .horizontal ? height : width

        // Kept across the pass's prune. A divider's focus id marked the split
        // drawn, so with one pane, and no divider, its sizes went every frame:
        // an inspector hidden and shown again came back at a fresh start.
        if !context.isMeasuring { stateStorage.markActive(context.identity) }
        let panesBox: StateBox<SplitPaneSizes> = stateStorage.storage(
            for: StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.sizes),
            default: SplitPaneSizes())
        let panes = panesBox.value
        // The sizes an earlier launch kept, taken up once, before the first
        // sizes are worked out; and where to keep new ones, pointed each frame
        // at the window the split is drawn in. Turned off, the split lets go
        // of its storage, so it neither reads nor writes it.
        if !SplitPaneRestoration.isOn(in: context.environment) {
            panes.restoration = nil
        } else if let restoration = panes.restoration {
            restoration.refresh(context.environment)
        } else if let restoration = SplitPaneRestoration(context: context) {
            panes.restore(from: restoration)
        }
        let axis = axis
        let bounds = children.map { SplitPaneBounds.of($0.wrappedView, along: axis) }
        let joins = SplitDividerJoin.joins(of: children)
        panes.sizes = resolvedSizes(
            panes, children: children, bounds: bounds, total: total,
            dividerCells: joins.reduce(0) { $0 + $1.cells }, across: across, context: context)
        panes.resolved = panes.sizes
        panes.bounds = bounds

        let composite = CompositeEnvironment(context.environment)
        // The toggle of the pane at one end, an inspector's, and the divider
        // beside that pane; the split's panes are no inspector's.
        let edgeToggle = context.environment.edgePaneToggle.flatMap { toggle in
            Self.axis(across: toggle.edge) == axis ? toggle : nil
        }
        let hidingDivider = edgeToggle.map { toggle in
            toggle.edge == .leading || toggle.edge == .top ? 0 : children.count - 2
        }
        var paneContext = context
        paneContext.environment.edgePaneToggle = nil
        var result = FrameBuffer(emptyWithWidth: width, height: height)
        // The dividers drawn over a box's edge, drawn once every pane is.
        var edges: [(mark: SplitDividerMark, at: Int, before: [Character?], after: [Character?])] = []
        var offset = 0
        for (index, child) in children.enumerated() {
            let size = panes.sizes[index]
            let buffer = child.render(
                width: axis == .horizontal ? size : across, height: axis == .horizontal ? across : size,
                context: paneContext)
            if index > 0, joins[index - 1].usesPaneAfter {
                edges[edges.count - 1].after = SplitEdgeLine.edge(
                    of: buffer, leading: true, across: axis, extent: size, length: across)
            }
            result.compositeCarryingClaimsOverNothing(
                with: buffer, at: position(offset), in: composite)
            offset += size
            guard index + 1 < children.count else { break }
            // Registered between the panes either side, so it is their stop
            // between theirs in the focus ring, wherever it is drawn.
            let mark = registerDivider(
                index: index, panes: panes, length: across,
                hides: index == hidingDivider ? edgeToggle : nil, context: context)
            let join = joins[index]
            guard join != .rule else {
                result.compositeCarryingClaimsOverNothing(
                    with: dividerBuffer(mark, length: across), at: position(offset), in: composite)
                offset += 1
                continue
            }
            let before =
                join.usesPaneBefore
                ? SplitEdgeLine.edge(of: buffer, leading: false, across: axis, extent: size, length: across) : []
            edges.append((mark, join.usesPaneBefore ? offset - 1 : offset, before, []))
            // Two boxes' edges overlap in one line.
            if join == .shared { offset -= 1 }
        }
        for edge in edges {
            drawEdgeDivider(
                edge.mark, line: SplitEdgeLine(across: axis, before: edge.before, after: edge.after), at: edge.at,
                into: &result, environment: context.environment)
        }
        return result.clamped(toWidth: width, height: height)
    }

    // MARK: Geometry

    /// The axis a split lays its panes out along to have a pane at `edge`.
    static func axis(across edge: Edge) -> Axis {
        edge == .leading || edge == .trailing ? .horizontal : .vertical
    }

    func extent(of size: ViewSize) -> Int { axis == .horizontal ? size.width : size.height }
    func crossExtent(of size: ViewSize) -> Int { axis == .horizontal ? size.height : size.width }
    func position(_ offset: Int) -> (x: Int, y: Int) { axis == .horizontal ? (offset, 0) : (0, offset) }
}
