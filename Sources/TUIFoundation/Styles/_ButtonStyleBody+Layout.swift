//  🖥️ TUI — A Terminal UI framework for Swift
//  _ButtonStyleBody+Layout.swift
//
//  What the built-in button styles measure.
//
//  Created by LAYERED.work
//  License: MIT

import TUICore
import TUIView

extension _ButtonStyleBody: Layoutable {
    /// The size ``renderToBuffer(context:)`` produces, without producing it.
    ///
    /// Both string branches draw exactly `chromeWidth + the fitted label`, on
    /// one line, and both numbers come from the same two helpers the render
    /// uses — so this is the render's own arithmetic, asked without the cells.
    /// `ButtonMeasureParityTests` renders the matrix and compares, because
    /// "same arithmetic" is a claim about code that has to be checked against
    /// what it actually draws.
    ///
    /// A `@ViewBuilder` label is deliberately left to render: measuring it would
    /// go through `AnyView`, where a flexible child measures to the whole
    /// available width rather than to what it draws. The SIZE is left to it,
    /// that is (``viewLabelSize(_:proposal:context:)``); the flexibility is the
    /// label's (``drawnViewFills(_:width:proposal:context:)``), as `_ToggleCore`
    /// and `_CollapsingLabel` take theirs. A label that fills
    /// — a `Spacer` between two texts, which is every navigation row — makes
    /// the button fill too, and reported rigid at the width it happened to be
    /// offered, it could not be told from a button that wide: a windowed stack
    /// of navigation links kept that width and answered a wider ask with it,
    /// and an `HStack` gave such a button its whole offer and its sibling
    /// none. Asked only of a button that drew its whole offer — one narrower
    /// than that is not filling it, keeps the answer it always had, and pays
    /// for no second measure.
    ///
    /// The labels left to their measure are the standard variant's `Text`
    /// whose row answers rigid and natural (``ViewSize/isNaturalSize``) inside
    /// its offer, and its row of any label that fills its offer: none of that
    /// flexibility is in the one, the other is the flexibility the drawing
    /// would ask the same measure about, and the drawing could only find the
    /// same size.
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        sized(in: context).measure(proposal: proposal, context: context)
    }

    /// ``sizeThatFits(proposal:context:)`` once the appearance is sized.
    private func measure(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        if let labelView = configuration.labelView {
            return viewLabelSize(labelView, proposal: proposal, context: context)
        }
        let chrome = Self.chromeWidth(for: appearance)
        let label = Self.fitLabel(
            configuration.title, into: context.availableWidth, chrome: chrome)
        let natural = chrome + label.strippedLength
        let rows = appearance.isPlain ? 1 : appearance.edges.rows
        // Both answers are the size the button chose (``ViewSize/isNaturalSize``):
        // its rows are its face's, and nothing here reads the vertical budget.
        guard !appearance.isPlain, context.environment.buttonSizing.fills else {
            return ViewSize.fixed(natural, rows).declaringNaturalSize()
        }
        // A flexible button with a face fills what it is offered, and says so.
        return ViewSize(width: max(natural, context.availableWidth), height: rows, isWidthFlexible: true)
            .declaringNaturalSize()
    }

    /// A `@ViewBuilder` label's button: drawn under the context
    /// `MeasureWalk.measureFixedByRendering` draws in (``RenderContext/fixedMeasureContext(proposal:)``)
    /// for its size, and, when it drew its whole offer, asked whether it fills
    /// of the view it drew the label in.
    ///
    /// The standard variant is drawn here rather than through
    /// `MeasureWalk.measureFixedByRendering` — the same row, resolved from the same ink,
    /// drawn by the same function its render uses — so that the row it drew
    /// is the row it asks. Every child of that row is then a view the drawing
    /// has just laid out, byte for byte, and the pass's memo serves the probe
    /// all of them: the probe measures the row and nothing in it. It used to
    /// ask a copy of the row in placeholder colours, whose caps and label
    /// wrappers the memo had never seen, and measured them all again.
    ///
    /// Unless the row's own measure, asked first, is an answer the drawing
    /// must agree with: a `Text` label's, rigid, natural and inside the offer,
    /// or any label's that fills the offer. Then the row is not drawn here at
    /// all, and a stack's second measure of the button, under the height it
    /// deals it, is served (H-99b). Such a row redrawn every frame was drawn
    /// three times a frame, twice to be measured. A rigid label other than a
    /// `Text` is measured and then drawn, the drawing taking the row's layout
    /// from that measure (`HStackRowComposition`).
    private func viewLabelSize(
        _ labelView: AnyView, proposal: ProposedViewSize, context: RenderContext
    ) -> ViewSize {
        let measureContext = context.fixedMeasureContext(proposal: proposal)
        let width = measureContext.availableWidth
        if appearance.edges.isOutline {
            let ink = viewLabelInk(context: measureContext)
            // Clamped as `renderToBuffer` clamps a `Renderable`'s buffer.
            let drawn = outlineViewFace(labelView, ink: ink, context: measureContext)
                .clamped(toWidth: width, height: measureContext.availableHeight)
            guard drawn.width >= width else { return ViewSize.fixed(drawn.width, drawn.height) }
            // The row the drawing drew, in the colours it drew it in, so the
            // pass's memo serves the probe everything in it.
            let now = outlineBreath(label: ink.label, authored: ink.authored, context: measureContext).now
            let row = outlineRow(
                labelView, lines: now.lines, label: now.label, resting: ink.label,
                fills: measureContext.environment.buttonSizing.fills)
            return ViewSize(
                width: drawn.width, height: drawn.height,
                isWidthFlexible: drawnViewFills(row, width: width, proposal: proposal, context: measureContext))
        }
        if appearance.isPlain || appearance.edges.caps == nil {
            let size = MeasureWalk.measureFixedByRendering(self, proposal: proposal, context: context)
            guard size.width >= width else { return size }
            // A `.mini` face draws its label in the whole of its offer.
            let fills =
                appearance.isPlain
                ? plainLabelFills(labelView, proposal: proposal, context: measureContext)
                : drawnViewFills(labelView, width: width, proposal: proposal, context: measureContext)
            return ViewSize(width: size.width, height: size.height, isWidthFlexible: fills)
        }
        let ink = viewLabelInk(context: measureContext)
        if appearance.edges.capsAreFace {
            // Clamped as `renderToBuffer` clamps a `Renderable`'s buffer.
            let drawn = wholeViewFace(labelView, ink: ink, context: measureContext)
                .clamped(toWidth: width, height: measureContext.availableHeight)
            guard drawn.width >= width else { return ViewSize.fixed(drawn.width, drawn.height) }
            // The row the drawing drew, in the colours it drew it in, so the
            // pass's memo serves the probe everything in it.
            let (breath, label) = wholeBreath(
                face: ink.face, label: ink.label, authored: ink.authored, context: measureContext)
            let row = wholeRow(
                labelView, label: label, face: breath.now, fills: measureContext.environment.buttonSizing.fills)
            return ViewSize(
                width: drawn.width, height: drawn.height,
                isWidthFlexible: drawnViewFills(row, width: width, proposal: proposal, context: measureContext))
        }
        let row = standardRow(labelView, ink: ink, context: measureContext)
        // What a label of this type's row did when last sized (``TypeVerdicts``):
        // one that filled, or was never sized, is measured first, and one that
        // did not fill is only drawn. A `Text`'s row is always measured first.
        let labelType = labelView.erasedViewType, isText = labelType == Text.self
        let verdicts = isText ? nil : context.renderCache?.bodyKeep.labelRowFills
        // The row measured, not drawn, where its answer is one a drawing must
        // agree with — a measure and a render agree to the cell, so it is the
        // size the drawing below would find. A rigid label measured and then
        // drawn cost `case:timeline-beside` (a fixed frame round a canvas) 5%
        // a frame, 6.5% when it was every label: hence the verdicts.
        if verdicts?.verdict(for: labelType) != false {
            let measured = measureChild(
                row.view, proposal: ProposedViewSize(width: width, height: proposal.height), context: measureContext)
            let fits = !measured.isHeightFlexible && measured.height <= measureContext.availableHeight
            // A `Text` label's row that fits: a size no budget shaped
            // (``ViewSize/isNaturalSize``), rigid, inside the offer.
            if isText, fits, measured.isNaturalSize, !measured.isWidthFlexible, measured.width <= width {
                return ViewSize.fixed(measured.width, measured.height).declaringNaturalSize()
            }
            // A row that fills its offer, whatever its label: the drawing
            // below would draw it the whole width and then ask this same
            // measure whether it fills (``drawnViewFills(_:width:proposal:context:)``),
            // which it does. A navigation row (`Text`, `Spacer`, `Text`) in a
            // link was drawn here to be measured and drawn again to be shown:
            // 16.7% of `session/notes` (REBUILD-ONCE).
            let fills = fits && measured.isWidthFlexible && measured.width >= width
            verdicts?.note(fills, for: labelType)
            if fills { return ViewSize(width: width, height: measured.height, isWidthFlexible: true) }
        }
        // Clamped as `renderToBuffer` clamps a `Renderable`'s buffer.
        let drawn = drawStandardRow(row.view, caps: row.caps, context: measureContext)
            .clamped(toWidth: width, height: measureContext.availableHeight)
        guard drawn.width >= width else { return ViewSize.fixed(drawn.width, drawn.height) }
        // A label drawn because its type's row did not fill last time, and
        // fills now, is measured first next time.
        let fills = drawnViewFills(row.view, width: width, proposal: proposal, context: measureContext)
        verdicts?.note(fills, for: labelType)
        return ViewSize(width: drawn.width, height: drawn.height, isWidthFlexible: fills)
    }

    /// Whether `drawn` — the view the style drew a `@ViewBuilder` label in,
    /// under `context`, at `width` — grows with its offer.
    ///
    /// Asked of the view the label is drawn in, at the identity it is drawn
    /// at, so a label whose filling depends on its own `@State` is asked with
    /// the state it is drawn with: the standard variant draws its label inside
    /// an `HStack` (``standardRow(_:ink:context:)``), which gives it a child
    /// identity of its own, and a label probed at any other identity bound its
    /// `@State` afresh and was reported rigid while it was drawn filling. At
    /// the width it was drawn at, stated: a nil width under the ideal-width
    /// mark would ask a different question.
    ///
    /// A probe, and measured as one (`MeasureWalk.measureChildRememberingOnlyItself`): the
    /// pass's measure memo keeps its answer and nothing it finds on the way,
    /// and serves it what the drawing just measured.
    func drawnViewFills(
        _ drawn: some View, width: Int, proposal: ProposedViewSize, context: RenderContext
    ) -> Bool {
        MeasureWalk.measureChildRememberingOnlyItself(
            drawn, proposal: ProposedViewSize(width: width, height: proposal.height), context: context
        ).isWidthFlexible
    }
}
