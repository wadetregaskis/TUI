//  🖥️ TUI — A Terminal UI framework for Swift
//  FlowLayoutWindowing.swift
//
//  SCROLL-FIT P8 for `FlowLayout` (design §1c, the owner's A-SCROLLFIT-5 (a)):
//  past the lazy stack's threshold, in scroll content, a flow measures every
//  item, breaks its lines from the top as it always has, and draws those
//  lines as the rows of a lazy stack — so the scroll view's request pulls it
//  as it pulls a column, and only the items on the lines on screen are drawn.
//
//  Measuring every item is what a line break needs: a line's first item
//  depends on every item before it. A loop over equatable data keeps each
//  row's measure from frame to frame (`ValueMemo.measureMemoized`), so a frame that
//  changes neither the data nor the width builds no item to measure it; the
//  first frame, and one after a change, measures them all, with no `onAppear`
//  (a measure runs none). Lines are always the ones a top-down wrap makes.
//
//  Each item draws at the identity it draws at when the flow is drawn whole,
//  under the flow, not under its line: a line break that moves when the data
//  or the width changes moves no item's state or focus.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

/// One line of a layout drawn as the rows of a lazy stack: its items, where
/// each sits in the line, and the line's size: a windowed flow's lines, every
/// one as wide as the flow, and a windowed lazy grid's
/// (`LayoutLineWindowing.swift`).
@MainActor
struct LayoutLineRun: Identifiable {
    /// The line's place among the layout's lines.
    let id: Int
    let members: [(child: ChildView, x: Int, y: Int, size: ViewSize)]
    let width: Int
    let height: Int

    /// The line drawn: its items at their places, each at the identity it
    /// has under the layout at `parent`, not under the line, so a line break
    /// that moves moves no item's state or focus.
    func draw(parent: ViewIdentity, context: RenderContext) -> FrameBuffer {
        var items = context
        items.identity = parent
        var result = FrameBuffer(emptyWithWidth: width, height: height)
        let environment = CompositeEnvironment(context.environment)
        for member in members {
            let picture = member.child.render(
                width: member.size.width, height: member.size.height,
                context: items.placingChild(gradient: nil, x: member.x, y: member.y))
            result.compositeCarryingClaimsOverNothing(with: picture, at: (x: member.x, y: member.y), in: environment)
        }
        return result
    }
}

/// A windowed flow's line drawn as a lazy stack's row: its items at their
/// places, each at the identity it has under the flow at `parent`.
nonisolated struct _FlowLine: View, Renderable, Layoutable {
    let run: LayoutLineRun
    let parent: ViewIdentity

    @MainActor var body: Never {
        fatalError("_FlowLine renders via Renderable")
    }

    @MainActor func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        ViewSize.fixed(run.width, run.height)
    }

    @MainActor func renderToBuffer(context: RenderContext) -> FrameBuffer {
        run.draw(parent: parent, context: context)
    }
}

@MainActor extension _LayoutCore {
    /// The height a windowed flow measures its items' lines at
    /// (``windowedFlow(width:context:)``).
    static var flowItemMeasureHeight: Int { 1 << 16 }

    /// The lazy stack a `FlowLayout` of more items than a lazy stack draws
    /// whole is drawn as in scroll content, its lines broken at `width`;
    /// `nil` for any other layout, a smaller flow, or one outside scroll
    /// content, which is laid out whole as before.
    ///
    /// The stack is handed back as an existential, and this is never inlined,
    /// so the caller measures and draws it through `_VStackCore`'s generic
    /// code, the copy every `VStack` of an app's runs. Not for speed: handed
    /// back as its own type, the compiler copied the whole of the stack's
    /// windowing again for these rows, about a quarter of a megabyte in every
    /// app, which the conformance records keep whether it has a flow or not.
    @inline(never)
    func windowedFlow(width: Int, context: RenderContext) -> (any Layoutable)? {
        guard let flow = layout as? FlowLayout, context.scrollContentOriginDepth != 0,
            !context.environment.drawsContainerRowsWhole,
            ChildViewCollection.resolve(from: content, context: context).count
                > _VStackCore<EmptyView>.anchoredWindowThreshold
        else { return nil }
        // The items are measured for their lines at one height whatever the
        // pass: the scroll view's measures and its render offer the content
        // different heights, and an item's measure kept from frame to frame is
        // keyed by the height offered, so each pass would measure them all
        // again. An item's size at `.unspecified` is its own.
        var measuring = context
        measuring.availableHeight = Self.flowItemMeasureHeight
        // Those measures are kept for items that are not drawn, and an entry
        // whose view no pass marked is pruned (`RenderCache.removeInactive`):
        // the flow keeps its subtree's, as a lazy stack keeps its rows' state.
        if !context.isMeasuring {
            context.renderCache?.retainSubtree(context.identity)
            context.stateStorage?.retainSubtree(context.identity)
        }
        // Laid out once a pass at this place and width, and served to the draw
        // after the measure, and to any measure after the first: the lines are
        // sizes, and what the content's value resolves to, which the measure
        // memo would serve item by item at the same place and width whatever
        // environment asks — so trusted, as it trusts them. The draw measured
        // every item again to break the lines it had just broken: 10,000 memo
        // hits a frame for `flow-10k`, a tenth of its frame (CHAT-SHAPES). The
        // items are measured at the context's width as well as the lines'.
        let lay = { flowLines(flow, width: width, context: measuring) }
        let composed =
            context.renderCache?.composedOncePerPass(
                for: self, context: context, environment: .trusted,
                where: { (kept: FlowLineComposition) in kept.serves(width: width, in: context) }, lay) ?? lay()
        let runs = composed.runs
        let parent = context.identity
        return _VStackCore(
            alignment: .leading, spacing: flow.lineGap, overflow: .window,
            content: ForEach(runs) { _FlowLine(run: $0, parent: parent) })
    }

    /// `flow`'s lines of this layout's content, broken at `width`, its items
    /// measured in `measuring`.
    private func flowLines(_ flow: FlowLayout, width: Int, context measuring: RenderContext) -> FlowLineComposition {
        let subviews = LayoutSubviews(
            children: resolveChildViews(from: content, context: measuring), context: measuring,
            placements: LayoutPlacements(), rowIDs: FlattenedRowIDs<AnyHashable>(content: content, children: []),
            mayStateSpacing: Content._statesSpacingPreference)
        let lines = flow.lines(of: subviews, width: width)
        let widest = lines.map(\.width).max() ?? 0
        let flowWidth = min(widest, width)
        let runs = lines.enumerated().map { ordinal, line in
            let lineX = flow.alignment.horizontal.childOffset(childWidth: line.width, in: flowWidth)
            return LayoutLineRun(
                id: ordinal,
                members: line.members.map { member in
                    (
                        child: subviews.children[member.index], x: lineX + member.x,
                        y: flow.alignment.vertical.childOffset(childHeight: member.size.height, in: line.height),
                        size: member.size
                    )
                },
                width: flowWidth, height: line.height)
        }
        return FlowLineComposition(width: width, availableWidth: measuring.availableWidth, runs: runs)
    }
}

/// A windowed flow's lines, as one pass keeps them at the flow's place
/// (`RenderCache.composedOncePerPass`): broken at `width`, the items
/// measured in a context `availableWidth` wide.
@MainActor
final class FlowLineComposition {
    let width: Int
    let availableWidth: Int
    let runs: [LayoutLineRun]

    init(width: Int, availableWidth: Int, runs: [LayoutLineRun]) {
        self.width = width
        self.availableWidth = availableWidth
        self.runs = runs
    }

    /// Whether these are the lines a flow broken at `width` in `context` has.
    func serves(width: Int, in context: RenderContext) -> Bool {
        self.width == width && availableWidth == context.availableWidth
    }
}
