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
    /// What each pane's drawing last said it draws along its edges
    /// (``SplitPaneEdges``), for the dividers beside it.
    static let paneEdges = 1
    static let dividerFocusIDBase = 1_000
    static let dividerHandlerBase = 2_000
    /// The recognisers of the drag on a header row a divider is drawn as,
    /// at a base offset by the divider's index.
    static let headerGestureBase = 3_000
}

// MARK: - Core

/// Lays the children along `axis` with a divider between each pair, at the
/// sizes ``SplitPaneSizes`` holds: a rule a cell wide, or, beside a pane that
/// draws a box, the box's edge, or, above a pane that starts with a header
/// row, that row (``SplitDividerJoin``).
///
/// What a pane draws along its edges is what its drawing says
/// (``SplitPaneEdges``), wherever in the pane's views the box or the header
/// row is drawn: the split lays the panes out as the last drawing of them
/// said, and where this one says otherwise, keeps what it says, which walks
/// the frame again.
struct _SplitViewCore<Content: View>: View, Renderable, Layoutable {
    let axis: Axis

    /// Which arrangement of its panes the owner draws, for an owner that draws
    /// more than one at the same identity — an inspector, at whichever edge it
    /// is placed. Sizes are kept apart for each: a pane's place and extent in
    /// one mean nothing in another.
    let layout: Int

    /// An inspector's pane, while it shows: the edge it is at, and how it
    /// collapses, or `nil` for one that does not. The pane's own views do not
    /// say (``View/splitViewPaneCollapsed(_:)``), as its split is not theirs.
    let edgePane: (edge: Edge, collapse: SplitPaneCollapse?)?
    let content: Content

    init(
        axis: Axis, layout: Int = 0, edgePane: (edge: Edge, collapse: SplitPaneCollapse?)? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.axis = axis
        self.layout = layout
        self.edgePane = edgePane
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
    /// natural height is fixed — the tallest pane's beside one another, each
    /// at the width the render shares out to it, the panes' and their
    /// dividers' one above another — and a vertical split lays each pane out
    /// at its own (``resolvedSizes``). Flexible there, it
    /// took the scroll view's viewport when its panes were shorter and the
    /// measuring ladder's first rung, 4,096 lines, when they were taller, the
    /// rows past it out of reach; and a vertical split cut its top pane even
    /// when the panes fitted.
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        let children = resolveChildViews(from: content, context: context)
        let hidden = SplitPaneCollapse.hidden(collapses(of: children))
        let fitsContent = fitsContentHeight(proposal: proposal, context: context)
        let paneProposal =
            fitsContent && axis == .vertical ? ProposedViewSize(width: proposal.width, height: nil) : .unspecified
        let natural = zip(children, hidden).map { child, isHidden in
            isHidden ? ViewSize.fixed(0, 0) : child.measure(proposal: paneProposal, context: context)
        }
        let reported = context.stateStorage?.existingStorage(for: paneEdgesKey(context)) as StateBox<[SplitPaneEdges]>?
        let dividers = SplitDividerJoin.joins(
            of: paneEdges(hidden, reported: reported?.value ?? []), along: axis,
            arrows: arrowDividers(hidden, edgeToggle(context), context: context)
        ).reduce(0) { $0 + $1.cells }
        let along = natural.reduce(0) { $0 + extent(of: $1) } + dividers
        // Beside one another, each pane is as tall as it is at its share of
        // the width, which is what it is drawn at.
        let across =
            fitsContent && axis == .horizontal && !children.isEmpty
            ? paneHeightsBesideOneAnother(
                children, hidden: hidden, proposal: proposal, dividerCells: dividers, context: context
            ).max() ?? 0
            : natural.map { crossExtent(of: $0) }.max() ?? 0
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
        let collapses = self.collapses(of: children)
        let hidden = SplitPaneCollapse.hidden(collapses)
        // The toggle of the pane at one end, an inspector's, and the divider
        // beside that pane; the split's panes are no inspector's.
        let edgeToggle = self.edgeToggle(context)
        var paneContext = context
        paneContext.environment.edgePaneToggle = nil
        let reported: StateBox<[SplitPaneEdges]> = stateStorage.storage(for: paneEdgesKey(context), default: [])
        let joins = SplitDividerJoin.joins(
            of: paneEdges(hidden, reported: reported.value), along: axis,
            arrows: arrowDividers(hidden, edgeToggle, context: context))
        var edgesDrawn: [SplitPaneEdges] = []
        panes.sizes = resolvedSizes(
            panes, children: children, bounds: bounds, hidden: hidden, total: total,
            dividerCells: joins.reduce(0) { $0 + $1.cells }, across: across, context: context)
        panes.resolved = panes.sizes
        panes.note(bounds: bounds, collapses: collapses, joins: joins)

        let composite = CompositeEnvironment(context.environment)
        var result = FrameBuffer(emptyWithWidth: width, height: height)
        // The dividers drawn over a box's edge, drawn once every pane is.
        // Each with the cells of the edge shown that a box's mark covers.
        var edges: [(mark: SplitDividerMark, at: Int, before: [Character?], after: [Character?], boxed: [Bool])] = []
        // A divider drawn as the header row of the pane after it.
        var header: SplitDividerMark?
        var offset = 0
        for (index, child) in children.enumerated() {
            let size = panes.sizes[index]
            let paneWidth = axis == .horizontal ? size : across
            let paneHeight = axis == .horizontal ? across : size
            var buffer: FrameBuffer
            if hidden[index] {
                keepState(of: child, context: paneContext)
                buffer = FrameBuffer()
                // As it was last drawn, for when it is drawn again.
                edgesDrawn.append(reported.value.indices.contains(index) ? reported.value[index] : SplitPaneEdges())
            } else {
                buffer = child.render(width: paneWidth, height: paneHeight, context: paneContext)
                edgesDrawn.append(
                    SplitPaneEdges.of(
                        buffer, along: axis, extent: size, length: across,
                        facing: (leading: index > 0, trailing: index + 1 < children.count)))
            }
            if index > 0, joins[index - 1].usesPaneAfter {
                edges[edges.count - 1].after = SplitEdgeLine.edge(
                    of: buffer, leading: true, across: axis, extent: size, length: across)
                edges[edges.count - 1].boxed = SplitPaneEdges.boxCells(
                    of: buffer, leading: true, along: axis, extent: size, length: across)
            }
            if let mark = header.take() {
                drawHeaderDivider(mark, index: index - 1, over: &buffer, length: across, context: context)
            }
            result.compositeCarryingClaimsOverNothing(
                with: buffer, at: position(offset), in: composite)
            offset += size
            guard index + 1 < children.count else { break }
            // Registered between the panes either side, so it is their stop
            // between theirs in the focus ring, wherever it is drawn.
            let mark = registerDivider(
                index: index, panes: panes, length: across,
                arrow: arrow(of: index, hidden: hidden, collapses: collapses, edgeToggle: edgeToggle, context: context),
                context: context)
            let join = joins[index]
            if join == .headerAfter {
                header = mark
                continue
            }
            guard join != .rule else {
                result.compositeCarryingClaimsOverNothing(
                    with: dividerBuffer(mark, length: across), at: position(offset), in: composite)
                offset += 1
                continue
            }
            let before =
                join.usesPaneBefore
                ? SplitEdgeLine.edge(of: buffer, leading: false, across: axis, extent: size, length: across) : []
            let boxed =
                join.usesPaneBefore
                ? SplitPaneEdges.boxCells(of: buffer, leading: false, along: axis, extent: size, length: across) : []
            edges.append((mark, join.usesPaneBefore ? offset - 1 : offset, before, [], boxed))
            // Two boxes' edges overlap in one line.
            if join == .shared { offset -= 1 }
        }
        for edge in edges {
            let line = SplitEdgeLine(across: axis, before: edge.before, after: edge.after, boxed: edge.boxed)
            drawEdgeDivider(edge.mark, line: line, at: edge.at, into: &result, environment: context.environment)
        }
        keep(edgesDrawn, in: reported, panes: panes, context: context)
        return result.clamped(toWidth: width, height: height)
    }

    /// Where what each pane last drew along its edge is kept.
    private func paneEdgesKey(_ context: RenderContext) -> StateStorage.StateKey {
        StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.paneEdges)
    }

    /// What each pane draws along its edges: what its last drawing said,
    /// `reported`, or nothing for a pane not drawn yet, or one of those
    /// `hidden`, collapsed.
    private func paneEdges(_ hidden: [Bool], reported: [SplitPaneEdges]) -> [SplitPaneEdges] {
        hidden.enumerated().map { index, isHidden in
            !isHidden && reported.indices.contains(index) ? reported[index] : SplitPaneEdges()
        }
    }

    /// Keeps `drawn`, what each pane's drawing just said it draws along its
    /// edges, in `reported`, where it differs from what the panes were laid
    /// out for: once the walk is done, as a geometry report is, so the frame
    /// is walked again with the dividers as the panes are drawn.
    ///
    /// Sizes that were a fresh start (no ``SplitPaneSizes/reference``) are
    /// let go of as well, so the walk again starts afresh with the dividers'
    /// cells as they are: an even split stays even where a box's edge turns
    /// out to be the divider, rather than scaled from the split with a rule.
    private func keep(
        _ drawn: [SplitPaneEdges], in reported: StateBox<[SplitPaneEdges]>, panes: SplitPaneSizes,
        context: RenderContext
    ) {
        guard !context.isMeasuring, drawn != reported.value, let storage = context.stateStorage else { return }
        let isFreshStart = panes.reference == nil
        storage.effectStage.perform(as: .geometry) {
            reported.value = drawn
            if isFreshStart {
                panes.startAfresh()
            }
        }
    }

    /// The toggle of the pane at the split's end, an inspector's, where
    /// `context` holds one for a pane along this split's axis.
    private func edgeToggle(_ context: RenderContext) -> PanelToggle? {
        context.environment.edgePaneToggle.flatMap { toggle in
            Self.axis(across: toggle.edge) == axis ? toggle : nil
        }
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
