//  🖥️ TUI — A Terminal UI framework for Swift
//  GroupedLabeledRow.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// Probe: PROBES-1014/labeledcontent (macOS 15.8).
/// A labelled row of a grouped form, laid out as SwiftUI's is (measured on
/// macOS 15.8): the label at the leading edge, a
/// fixed value at the trailing edge — each line of a value of several ending
/// there — and a field or a slider from 45% of the row, or from just after the
/// label where the label is longer, to the trailing edge. The content's text
/// is drawn in the secondary style, as SwiftUI's is.
///
/// A label too long for the row wraps in what the content leaves it, and
/// neither takes less than a quarter of the row for the other's sake.
///
/// Both a grouped `Form`'s own labelled rows and a `LabeledContent` drawn in
/// one (``LabeledContentPlacement/groupedFormRow``) are drawn by this.
struct _GroupedLabeledRow: View {
    let label: AnyView
    let content: AnyView

    /// The label and the control as one place the pointer finds the control
    /// (`_LabelledControlRow`).
    var body: some View {
        _LabelledControlRow { _GroupedLabeledRowCore(label: label, content: content) }
    }
}

/// The measuring half: where the content starts depends on whether it takes
/// what it is offered, which only asking it can tell.
private struct _GroupedLabeledRowCore: View, Renderable, Layoutable {
    let label: AnyView
    let content: AnyView

    /// Where a flexible content starts, as a share of the row: SwiftUI's 45%.
    static let flexibleStart = 0.45

    var body: Never {
        fatalError("_GroupedLabeledRowCore renders via Renderable")
    }

    /// The label as every labelled control draws it: with its separating
    /// space, or nothing at all under `.labelsHidden()`.
    private var collapsingLabel: _CollapsingLabel<AnyView> {
        _CollapsingLabel(label: label, controlDisabled: false)
    }

    // HUNT-DEPTH-2 (2026-12-05): probes at the row's own place flipped the erased types there.
    /// Where the row measures its label or its content to lay them out: a
    /// place of each one's own below the row's. The row draws them a
    /// stack's step or two in (``row(width:context:)``); measured at the
    /// row's own place, as they were, the label's `AnyView` and the
    /// content's noted their erased types at one place, two types each walk,
    /// and every walk changed it, dropping what was kept below it.
    private func probe(_ part: _GroupedLabeledRowProbe, _ context: RenderContext) -> RenderContext {
        context.withChildIdentity(type: _GroupedLabeledRowProbe.self, index: part.rawValue)
    }

    /// The least of a row a filling content keeps beside a long label: a
    /// field's caps and a word, or a short track.
    static let leastFlexible = 10

    /// Where the content starts in a row `width` wide, whether it fills, and
    /// the least the row needs: the label and what the content needs at least.
    ///
    /// The content is kept on the row. The label had all it asked for, so in a
    /// narrow form a long one left a toggle's box or a value a cell or none.
    /// Now a filling content keeps ``leastFlexible`` cells (or half a narrower
    /// row), a fixed one what it needs in the room beside the label or, where
    /// that is under a quarter of the row, in that quarter; and the label
    /// wraps in the rest. A row of fewer cells than ``leastFlexible`` has no
    /// room for words beside a control, and its label keeps what it asks for.
    private func arrangement(width: Int, context: RenderContext) -> (start: Int, fills: Bool, least: Int) {
        let labelWidth = measureChild(collapsingLabel, proposal: .unspecified, context: probe(.label, context)).width
        let rest = max(0, width - labelWidth)
        let isShared = width >= Self.leastFlexible
        let floor = isShared ? width / 4 : 0
        let contentSize = measureChild(
            content, proposal: ProposedViewSize(width: max(rest, floor), height: nil),
            context: probe(.content, context))
        let least = labelWidth + contentSize.width
        guard contentSize.isWidthFlexible else {
            guard isShared else { return (labelWidth, false, least) }
            let start = min(labelWidth, max(0, width - contentSize.width))
            return (max(start, min(labelWidth, floor)), false, least)
        }
        let share = Int(clamping: (Double(width) * Self.flexibleStart).rounded())
        let latest = isShared ? width - min(Self.leastFlexible, width / 2) : width
        return (min(latest, max(labelWidth, share)), true, least)
    }

    /// The row as drawn: the same structure whichever way the content goes, so
    /// a content that changes kind keeps its identity and its state.
    private func row(width: Int, context: RenderContext) -> some View {
        let (start, fills, _) = arrangement(width: width, context: context)
        return HStack(alignment: .top, spacing: 0) {
            // The cells before the content are held by a clear cell beneath the
            // label, not by the label's frame: a label that draws nothing —
            // `Slider(value:)`'s — takes a frame written on it away with it,
            // and a flexible content started at the row's leading edge rather
            // than at 45% of it, where SwiftUI's starts (measured,
            // `Tools/SwiftUIProbes/Form rows/unlabelled.out`).
            ZStack(alignment: .topLeading) {
                Color.clear.frame(width: start, height: 1)
                collapsingLabel.frame(width: start, alignment: .leading)
            }
            content
                // A value's text in the secondary tier, unless the app states a
                // style, which it then takes whole; a field's or a button's own
                // drawing keeps its own colour either way, as in SwiftUI
                // (`Tools/SwiftUIProbes/Foreground style on controls
                // (FGSWEEP)/fgsweep.out`).
                .defaultForegroundStyle(.palette.foregroundSecondary)
                .environment(\.unstatedMultilineTextAlignment, fills ? .leading : .trailing)
                .frame(width: max(0, width - start), alignment: .trailing)
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        guard let width = proposal.width else {
            // Offered no width: its ideal, and the height it is drawn at. A
            // column draws the row at the width it has, by the height this
            // answers, so an ideal wider than that is the height of the row
            // laid out there. The label's and the content's own heights are of
            // each with the whole width to itself: a label that just fitted it
            // was given one line, and lost its end beside the content.
            let ideal = idealSize(context: context)
            guard ideal.width > context.availableWidth else { return ideal }
            return ViewSize(
                width: ideal.width,
                height: drawnHeight(width: context.availableWidth, height: proposal.height, context: context),
                isWidthFlexible: true)
        }
        // Flexible: the row spreads across whatever it is given, so its width
        // is the least it needs (`ViewSize`'s contract for a flexible width).
        let least = arrangement(width: width, context: context).least
        let size = measureChild(row(width: width, context: context), proposal: proposal, context: context)
        return ViewSize(width: min(width, least), height: size.height, isWidthFlexible: true)
    }

    /// The lines ``row(width:context:)`` takes, offered `height` of them, from
    /// its two halves measured at the widths it gives them, without building
    /// it: a row with a filling content is asked this at every draw, that
    /// content's ideal being the width it is offered.
    private func drawnHeight(width: Int, height: Int?, context: RenderContext) -> Int {
        let start = arrangement(width: width, context: context).start
        func lines(_ part: some View, _ width: Int, _ place: _GroupedLabeledRowProbe) -> Int {
            measureChild(
                part, proposal: ProposedViewSize(width: width, height: height), context: probe(place, context)).height
        }
        return max(1, lines(collapsingLabel, start, .label), lines(content, max(0, width - start), .content))
    }

    /// The width the row lays out in without wrapping, and its height there:
    /// with the 45% split of a content that fills, so that fields and sliders
    /// keep their ideal width.
    private func idealSize(context: RenderContext) -> ViewSize {
        let labelSize = measureChild(collapsingLabel, proposal: .unspecified, context: probe(.label, context))
        let contentSize = measureChild(content, proposal: .unspecified, context: probe(.content, context))
        if contentSize.isWidthFlexible, contentSize.width > 0 {
            var needed = max(
                labelSize.width + contentSize.width,
                Int(clamping: (Double(contentSize.width) / (1.0 - Self.flexibleStart)).rounded(.up)))
            while needed
                - min(needed, max(labelSize.width, Int(clamping: (Double(needed) * Self.flexibleStart).rounded())))
                < contentSize.width
            {
                needed += 1
            }
            return ViewSize(
                width: needed, height: max(labelSize.height, contentSize.height), isWidthFlexible: true)
        }
        return ViewSize(
            width: labelSize.width + contentSize.width,
            height: max(labelSize.height, contentSize.height), isWidthFlexible: true)
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        TUIView.renderToBuffer(row(width: context.availableWidth, context: context), context: context)
    }
}

/// What a grouped form's labelled row measures to lay itself out
/// (`_GroupedLabeledRowCore.probe(_:_:)`).
private enum _GroupedLabeledRowProbe: Int {
    case label
    case content
}
