//  🖥️ TUI — A Terminal UI framework for Swift
//  DeferredListRow.swift
//
//  A list row drawn from one of a container's children when the list first
//  reads it, rather than as the list extracts its rows.
//
//  Created by Wade Tregaskis
//  License: MIT

extension LazyListRowContent {
    /// The list row `child` draws, as a box that renders it when the list first
    /// reads it: at the identity the child has in `context`, with what a list asks
    /// of any row — its size without drawing it, its badge, where it sits in a
    /// ramp, its raised background when it is the focused, selected row, the
    /// separator guides it states and its type-select text.
    ///
    /// - Parameters:
    ///   - child: The child, as the container's walk resolved it.
    ///   - listRow: Which row of the enclosing LIST this is — what a refusal
    ///     (`.deleteDisabled()`) or a separator guide inside it reports against.
    ///   - context: The context the child is drawn under, before its own identity
    ///     step, which the child applies itself.
    ///   - placedByRamp: Whether a ramp spanning the list places the row by the
    ///     list's row pitch (``ListRowRamp``) — `false` where `context` already
    ///     places it exactly.
    ///   - ownID: The id the row says it is (``LazyListRowContent/ownID``): its
    ///     element's, for one of a `ForEach` row's several views.
    package static func deferred(
        of child: ChildView, listRow: Int, context: RenderContext, placedByRamp: Bool = true, ownID: AnyHashable? = nil
    ) -> LazyListRowContent {
        context.renderCache?.rowWork.listed &+= 1  // see `RowWork.listed`
        let carriesBadge = child.wrappedView.rowCarriesBadge
        let rowIdentity = child.identity(under: context)
        let box = LazyListRowContent(
            identity: rowIdentity,
            ownID: ownID,
            carriesBadge: carriesBadge,
            measure: {
                let size = child.measure(
                    proposal: ProposedViewSize(width: context.availableWidth, height: nil), context: context)
                return (size, context.availableWidth)
            },
            // The badge off the child's view, as the render reads it below, for a
            // hugging list's walk, which need not draw the row to ask.
            badge: carriesBadge ? { ListRowBadge.extract(fromRow: child.wrappedView) } : nil,
            render: { placement, prominence, heightAlone in
                var rowContext = context
                if placedByRamp { rowContext.gradientFrame = placement ?? rowContext.gradientFrame }
                if prominence != .standard { rowContext.environment.backgroundProminence = prominence }
                context.environment.listRowEditRestrictions?.currentRowIndex = listRow
                // A row of two links or more draws them as buttons, each its own
                // stop (``RowEditRestrictions/drawingRowLinksAsButtons(_:row:identity:in:)``).
                // And a row taller than the list at its own height
                // (``ListRowOwnHeight/drawing(_:height:identity:in:heightAlone:kept:natural:)``).
                let buffer = RowEditRestrictions.drawingRowLinksAsButtons({ drawing in
                    ListRowOwnHeight.drawing(
                        { child.render(width: $0.availableWidth, height: $0.availableHeight, context: $0) },
                        height: \.height, identity: rowIdentity, in: drawing, heightAlone: heightAlone,
                        natural: {
                            child.measure(proposal: ProposedViewSize(width: $0.availableWidth, height: nil), context: $0)
                        })
                }, row: listRow, identity: rowIdentity, in: rowContext)
                // Cleared after, as every row clears it, so what draws next
                // outside a row reports against none.
                context.environment.listRowEditRestrictions?.currentRowIndex = nil
                // The separator guides this view states (decisions A47, B-D6L-3).
                child.reportSeparatorGuides(
                    size: (buffer.width, buffer.height), row: listRow, context: rowContext)
                return (buffer, ListRowBadge.extract(fromRow: child.wrappedView))
            })
        box.typeSelectProbe = TypeSelectReading.probe(statedBy: child.wrappedView) { readsValue in
            if let plain = Self.typeSelectText(ofPlainText: child.wrappedView, context: context) {
                return .whole(plain)
            }
            if let labelled = TypeSelectReading.text(ofLabelledRow: child.wrappedView, context: context) { return .whole(labelled) }
            var probe = context
            probe.isMeasuring = true
            // Where type select reads the view first, what its views say without
            // being drawn (`TypeSelectReading.reading(ofRowValue:context:)`).
            if readsValue,
                let read = TypeSelectReading.reading(ofRowValue: child.wrappedView, context: child.renderContext(under: probe))
            {
                return read
            }
            return .whole(
                Self.typeSelectText(
                    drawnIn: child.render(width: context.availableWidth, height: context.availableHeight, context: probe)))
        }
        box.measureProbe = { purpose in
            var probe = context
            probe.isMeasuring = true
            if purpose == .copy, let label = child.wrappedView.copiedOutlineLabel {
                return TUIView.renderToBuffer(
                    label, context: child.renderContext(under: probe).withChildIdentity(erasedType: type(of: label), index: 0))
            }
            return measured(for: purpose, row: listRow, restrictions: context.environment.listRowEditRestrictions) {
                child.render(width: context.availableWidth, height: context.availableHeight, context: probe)
            }
        }
        // Whether a `scrollTo` key is a tag on or in the row, asked only when no
        // row's id is the key.
        box.tagProbe = { key in NestedSeek.holds(key, in: child, context: context) }
        return box
    }

    /// A list row drawn as a measure for `purpose` by `draw`
    /// (``LazyListRowContent/measureProbe``): for its refusals, inside
    /// ``RowEditRestrictions/probingRefusals(ofRow:_:)``, so what it refuses
    /// reports against row `row` — and not at all, `nil`, with no `restrictions`
    /// to report to; for a copy, as it stands.
    package static func measured(
        for purpose: RowMeasurePurpose, row: Int, restrictions: RowEditRestrictions?, draw: () -> FrameBuffer
    ) -> FrameBuffer? {
        switch purpose {
        case .copy:
            return draw()
        case .refusals:
            guard let restrictions else { return nil }
            var drawn: FrameBuffer?
            restrictions.probingRefusals(ofRow: row) { drawn = draw() }
            return drawn
        }
    }

    // Owner's ruling PL-LINKFACE (a), applied to lone rows on 2026-12-01: a lone
    // row's link is followed from the row. HUNT-FITWIDTH: drawn unstamped, its link
    // was a button a list sized to fit measured as its words, and cut.
    /// The one row `content` makes when it is the whole content of a list, or of a
    /// list's section, and is neither a loop nor several views — `List {
    /// Text("Notifications").badge(5) }`, `Section("Sync") { Toggle(…) }` — drawn
    /// when the list reads it; `nil` when it draws nothing at all, an `EmptyView`,
    /// which is no row.
    ///
    /// Drawn at `context`'s own identity, the list's or the section's, where it
    /// always was. Measured to tell nothing from a row — a content whose height
    /// can grow is a row, as it was drawn at the list's height — and, under a ramp
    /// spanning the list, to place it: one row is the whole of what the ramp spans,
    /// so its own height is the extent.
    ///
    /// Drawn as row `listRow` of the list, as ``LazyListRowContent/deferred(of:listRow:context:placedByRamp:ownID:)``
    /// draws each row of several: stamped as the row drawing
    /// (``RowEditRestrictions/currentRowIndex``), so what it holds reports to the
    /// list as a row's does (its link, followed from the row; its context menu,
    /// its drag and its refusals), and a row of two links or more draws them as
    /// buttons (``RowEditRestrictions/drawingRowLinksAsButtons(_:row:identity:in:)``). Drawn
    /// unstamped, its link was a button that a list sized to fit measured as its
    /// words, and cut.
    package static func lone<V: View>(of content: V, listRow: Int, context: RenderContext) -> LazyListRowContent? {
        let measured = measureChild(
            content, proposal: ProposedViewSize(width: context.availableWidth, height: nil), context: context)
        guard measured.height > 0 || measured.isHeightFlexible else { return nil }
        var rowContext = context
        if context.gradientFrame != nil {
            rowContext = context.placingChild(
                gradient: context.gradientContentFrame(width: context.availableWidth, height: max(1, measured.height)),
                x: 0, y: 0)
        }
        let badge = ListRowBadge.extract(from: content)
        context.renderCache?.rowWork.listed &+= 1  // see `RowWork.listed`
        return LazyListRowContent(
            identity: context.identity, carriesBadge: badge != nil,
            measure: {
                // Measured again for a list sized to fit, whose walk counts the
                // row's links as they are measured: the size above was taken before
                // the walk named the row, so it counted none. In a generation of
                // its own, so that size is not served to it.
                guard context.environment.listRowEditRestrictions?.measuringRow != nil else {
                    return (measured, context.availableWidth)
                }
                let fresh = measureChild(
                    content, proposal: ProposedViewSize(width: context.availableWidth, height: nil),
                    context: context.invalidatingMeasureMemo())
                return (fresh, context.availableWidth)
            },
            badge: { badge },
            render: { _, prominence, heightAlone in
                var drawn = rowContext
                if prominence != .standard { drawn.environment.backgroundProminence = prominence }
                // Stamped as every row is, and cleared after.
                context.environment.listRowEditRestrictions?.currentRowIndex = listRow
                defer { context.environment.listRowEditRestrictions?.currentRowIndex = nil }
                let buffer = RowEditRestrictions.drawingRowLinksAsButtons(
                    { ListRowOwnHeight.drawing(content, identity: context.identity, in: $0, heightAlone: heightAlone) },
                    row: listRow, identity: context.identity, in: drawn)
                return (buffer, badge)
            })
    }
}
