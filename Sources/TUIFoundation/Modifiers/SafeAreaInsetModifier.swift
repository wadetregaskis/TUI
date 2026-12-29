//  🖥️ TUI — A Terminal UI framework for Swift
//  SafeAreaInsetModifier.swift
//
//  `safeAreaInset(edge:alignment:spacing:content:)` and `safeAreaBar`: a bar
//  beside a view, which is inset by the bar's extent.
//
//  What this is NOT is a safe area. In SwiftUI the inset also grows the
//  modified view's safe area, so a scroll view runs under the bar and a style
//  background extends beneath it. TUI has no safe area for a view to run
//  under (decisions doc B6), so the bar sits beside the content — the layout
//  SwiftUI gives every view that does not ignore the safe area, and what the
//  ported code that asks for an input bar or a side panel is asking for.
//
//  Created by Wade Tregaskis
//  License: MIT

/// Lays `inset` beside `base` on `edge`, with `base` proposed what is left.
nonisolated struct SafeAreaInsetModifier<Base: View, Inset: View>: View {
    /// The modified view.
    let base: Base

    /// The bar.
    let inset: Inset

    /// The edge the bar is anchored to.
    let edge: Edge

    /// Where the bar goes across the stacking axis: the horizontal component
    /// for a top or bottom bar, the vertical one for a leading or trailing bar.
    let alignment: Alignment

    /// Cells between the view and the bar.
    let spacing: Int

    @MainActor var body: Never {
        fatalError("SafeAreaInsetModifier renders via Renderable")
    }

    /// Whether the bar stacks above or below the view, rather than beside it.
    @MainActor private var stacksVertically: Bool { edge == .top || edge == .bottom }

    /// Whether the bar comes first along the stacking axis.
    @MainActor private var insetLeads: Bool { edge == .top || edge == .leading }

    /// The sizes the two children get for `proposal`: the bar first, at its
    /// natural extent along the stacking axis and the full extent across it,
    /// then the view, proposed what the bar and the spacing leave.
    ///
    /// One function for both passes, so the measure and the render cannot
    /// disagree about what either child was offered.
    @MainActor private func plan(_ proposal: ProposedViewSize, context: RenderContext)
        -> (inset: ViewSize, baseProposal: ProposedViewSize, baseContext: RenderContext, gap: Int)
    {
        let insetProposal =
            stacksVertically
            ? ProposedViewSize(width: proposal.width, height: nil)
            : ProposedViewSize(width: nil, height: proposal.height)
        let insetSize = measureChild(
            inset, proposal: insetProposal, context: LayerComposite.layerContext(context, modifierType: Self.self))
        let along = stacksVertically ? insetSize.height : insetSize.width
        // No bar, no spacing: an empty inset leaves the view where it was.
        // Held as every stated length is: `spacing: .max` overflowed the sums
        // below, and `.min` the subtraction (hunt 11-20, FMOD-2).
        let gap = along > 0 ? spacing.heldToStatedLength : 0
        let baseProposal =
            stacksVertically
            ? ProposedViewSize(width: proposal.width, height: proposal.height.map { max(0, $0 - along - gap) })
            : ProposedViewSize(width: proposal.width.map { max(0, $0 - along - gap) }, height: proposal.height)
        // The room it has is less by the bar's too, which is what a view
        // proposed no length is laid out in: a text beside a bar was measured
        // at the whole width and drawn beside the bar, a line taller.
        var baseContext = context
        if stacksVertically {
            baseContext.availableHeight = max(0, context.availableHeight - along - gap)
        } else {
            baseContext.availableWidth = max(0, context.availableWidth - along - gap)
        }
        return (insetSize, baseProposal, baseContext, gap)
    }
}

@MainActor extension SafeAreaInsetModifier: Layoutable {
    /// The two children's union: summed along the stacking axis, the larger of
    /// the two across it — measured in SwiftUI, a bar wider than its view
    /// makes the result the bar's width.
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        let (insetSize, baseProposal, baseContext, gap) = plan(proposal, context: context)
        let baseSize = measureChild(base, proposal: baseProposal, context: baseContext)
        if stacksVertically {
            return ViewSize(
                width: max(baseSize.width, insetSize.width),
                // A negative spacing overlaps the two, down to nothing and no
                // further.
                height: max(0, baseSize.height + gap + insetSize.height),
                isWidthFlexible: baseSize.isWidthFlexible || insetSize.isWidthFlexible,
                isHeightFlexible: baseSize.isHeightFlexible)
        }
        return ViewSize(
            width: max(0, baseSize.width + gap + insetSize.width),
            height: max(baseSize.height, insetSize.height),
            isWidthFlexible: baseSize.isWidthFlexible,
            isHeightFlexible: baseSize.isHeightFlexible || insetSize.isHeightFlexible)
    }
}

@MainActor extension SafeAreaInsetModifier: Renderable {
    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        let proposal = ProposedViewSize(
            width: max(0, context.availableWidth), height: max(0, context.availableHeight))
        let (insetSize, _, baseContext, gap) = plan(proposal, context: context)

        // The view at the modifier's own identity, so adding a bar moves no
        // `@State`; the bar at the layer identity `.overlay` uses.
        let baseBuffer = TUIView.renderToBuffer(base, context: baseContext)

        var insetContext = LayerComposite.layerContext(context, modifierType: Self.self)
        if stacksVertically {
            insetContext.availableHeight = insetSize.height
        } else {
            insetContext.availableWidth = insetSize.width
        }
        let insetBuffer = TUIView.renderToBuffer(inset, context: insetContext)

        // Laid out along the stacking axis, bar first or last; across it the
        // bar by `alignment` and the view centred, as SwiftUI centres it.
        let width: Int
        let height: Int
        let basePosition: (x: Int, y: Int)
        let insetPosition: (x: Int, y: Int)
        if stacksVertically {
            width = max(baseBuffer.width, insetBuffer.width)
            // Floored as the measure is: `spacing: -3` between two one-row
            // views made a height of -1, and the blank buffer below trapped.
            height = max(0, baseBuffer.height + gap + insetBuffer.height)
            let baseX = HorizontalAlignment.center.childOffset(childWidth: baseBuffer.width, in: width)
            let insetX = alignment.horizontal.childOffset(childWidth: insetBuffer.width, in: width)
            basePosition = (baseX, insetLeads ? insetBuffer.height + gap : 0)
            insetPosition = (insetX, insetLeads ? 0 : baseBuffer.height + gap)
        } else {
            width = max(0, baseBuffer.width + gap + insetBuffer.width)
            height = max(baseBuffer.height, insetBuffer.height)
            let baseY = VerticalAlignment.center.childOffset(childHeight: baseBuffer.height, in: height)
            let insetY = alignment.vertical.childOffset(childHeight: insetBuffer.height, in: height)
            basePosition = (insetLeads ? insetBuffer.width + gap : 0, baseY)
            insetPosition = (insetLeads ? 0 : baseBuffer.width + gap, insetY)
        }

        let composite = CompositeEnvironment(context.environment)
        var result = FrameBuffer(emptyWithWidth: width, height: height)
        result.compositeCarryingClaimsOverNothing(with: baseBuffer, at: basePosition, in: composite)
        if gap < 0 {
            // Over the view's edge, which shows through what the bar leaves clear.
            result.composite(drawnCellsOf: insetBuffer, at: insetPosition, in: composite)
        } else {
            result.compositeCarryingClaimsOverNothing(with: insetBuffer, at: insetPosition, in: composite)
        }
        return result
    }
}

extension View {
    /// Puts a bar of your own along the top or bottom of this view.
    ///
    /// ```swift
    /// MessageList()
    ///     .safeAreaInset(edge: .bottom, spacing: 0) {
    ///         ComposeBar()
    ///     }
    /// ```
    ///
    /// The view is inset by the bar's height and proposed what is left; the
    /// bar is offered the full width and placed across it by `alignment`.
    /// SwiftUI also grows the view's safe area by the bar, so a scroll view
    /// runs under it; TUI has no safe area, and the bar sits beside the
    /// view instead — see the compatibility notes.
    ///
    /// - Parameters:
    ///   - edge: The vertical edge to put the bar on.
    ///   - alignment: Where the bar goes across the view's width. Default
    ///     `.center`.
    ///   - spacing: Cells between the view and the bar; `nil`, the default, is
    ///     none, as SwiftUI measures it.
    ///   - content: The bar.
    /// - Returns: A view with the bar beside it.
    nonisolated public func safeAreaInset<V: View>(
        edge: VerticalEdge, alignment: HorizontalAlignment = .center, spacing: Int? = nil,
        @ViewBuilder content: () -> V
    ) -> some View {
        SafeAreaInsetModifier(
            base: self, inset: content(), edge: edge == .top ? .top : .bottom,
            alignment: Alignment(horizontal: alignment, vertical: .center), spacing: spacing ?? 0)
    }

    /// Puts a bar of your own down the leading or trailing side of this view.
    ///
    /// The horizontal twin of ``safeAreaInset(edge:alignment:spacing:content:)-(VerticalEdge,_,_,_)``:
    /// the view is inset by the bar's width, and the bar is offered the full
    /// height and placed across it by `alignment`.
    ///
    /// - Parameters:
    ///   - edge: The horizontal edge to put the bar on.
    ///   - alignment: Where the bar goes across the view's height. Default
    ///     `.center`.
    ///   - spacing: Cells between the view and the bar; `nil`, the default, is
    ///     none.
    ///   - content: The bar.
    /// - Returns: A view with the bar beside it.
    nonisolated public func safeAreaInset<V: View>(
        edge: HorizontalEdge, alignment: VerticalAlignment = .center, spacing: Int? = nil,
        @ViewBuilder content: () -> V
    ) -> some View {
        SafeAreaInsetModifier(
            base: self, inset: content(), edge: edge == .leading ? .leading : .trailing,
            alignment: Alignment(horizontal: .center, vertical: alignment), spacing: spacing ?? 0)
    }

    /// Puts a bar along the top or bottom of this view, much as an inset does.
    ///
    /// SwiftUI's `safeAreaBar` is ``safeAreaInset(edge:alignment:spacing:content:)-(VerticalEdge,_,_,_)``
    /// that also extends the scroll edge effects
    /// (``View/scrollEdgeEffectStyle(_:for:)``) of the views it insets. Content
    /// never runs under a bar here, so there is no effect to extend, and the two
    /// lay out alike.
    ///
    /// - Parameters:
    ///   - edge: The vertical edge to put the bar on.
    ///   - alignment: Where the bar goes across the view's width.
    ///   - spacing: Cells between the view and the bar; `nil` is none.
    ///   - content: The bar.
    /// - Returns: A view with the bar beside it.
    nonisolated public func safeAreaBar<V: View>(
        edge: VerticalEdge, alignment: HorizontalAlignment = .center, spacing: Int? = nil,
        @ViewBuilder content: () -> V
    ) -> some View {
        safeAreaInset(edge: edge, alignment: alignment, spacing: spacing, content: content)
    }

    /// Puts a bar down the leading or trailing side of this view — the
    /// horizontal twin of ``safeAreaBar(edge:alignment:spacing:content:)-(VerticalEdge,_,_,_)``.
    ///
    /// - Parameters:
    ///   - edge: The horizontal edge to put the bar on.
    ///   - alignment: Where the bar goes across the view's height.
    ///   - spacing: Cells between the view and the bar; `nil` is none.
    ///   - content: The bar.
    /// - Returns: A view with the bar beside it.
    nonisolated public func safeAreaBar<V: View>(
        edge: HorizontalEdge, alignment: VerticalAlignment = .center, spacing: Int? = nil,
        @ViewBuilder content: () -> V
    ) -> some View {
        safeAreaInset(edge: edge, alignment: alignment, spacing: spacing, content: content)
    }
}

// MARK: - Each Member of a Group

// Measured: `Tools/SwiftUIProbes/Modified groups (GROUP-WRAPPERS)/`.
/// SwiftUI puts a modifier written on a group round each of its members
/// (measured), so the container round the group still lays out, lists or lays
/// out as form rows each member, this modifier on each.
@MainActor extension SafeAreaInsetModifier: ContentRewrapping {
    var wrappedContent: Base { base }

    /// A copy of it round `view`, a member of the group it is written on.
    func rewrapping<V: View>(_ view: V) -> any View {
        SafeAreaInsetModifier<V, Inset>(base: view, inset: inset, edge: edge, alignment: alignment, spacing: spacing)
    }
}

/// Hands the members of a group it is written on to the container round it,
/// each inside a copy of it (``ContentRewrapping``).
@MainActor extension SafeAreaInsetModifier: ChildViewProvider where Base: ChildViewProvider {}

/// Body deliberately empty: ``GridRowProviding`` has the whole implementation
/// for a ``ContentRewrapping`` wrapper.
@MainActor extension SafeAreaInsetModifier: GridRowProviding where Base: GridRowProviding {}
