//  🖥️ TUI — A Terminal UI framework for Swift
//  StackWindowAssembly.swift
//
//  A lazy column's walk, finished: the first row that does not fit whole,
//  drawn clipped, and the rows it placed aligned and stacked. Moved out of
//  `VStack.swift`, which had reached the file-length ceiling.
//
//  Created by Wade Tregaskis
//  License: MIT

@MainActor extension _VStackCore {
    /// The saturated tail of the classic append-while-fits walk: the first
    /// row that does not fit whole is rendered CLIPPED at the cell — the
    /// eager stack's convention, and the one the measure reports
    /// (`windowSizeThatFits` answers the LIMIT when it breaks there, so the
    /// two agree to the line). The row is partially VISIBLE, so its lifecycle
    /// firing is correct. When only (part of) the spacing shows, that space
    /// is accounted as an explicit blank block — `appendVertically` drops the
    /// spacing of an EMPTY buffer — and the row is NOT rendered: it would
    /// show zero lines, and rendering it would fire its lifecycle for an
    /// invisible row.
    func appendSaturatedTail(
        _ child: ChildView, measuredHeight: Int, spacingToApply: Int, currentHeight: Int,
        availableHeight: Int,
        into collected: inout [(buffer: FrameBuffer, spacingBefore: Int, child: ChildView?)],
        context: RenderContext
    ) {
        let remaining = availableHeight - currentHeight - spacingToApply
        if remaining > 0 {
            let buffer = child.render(
                width: context.availableWidth, height: measuredHeight, context: context)
            let clipped = buffer.clamped(toWidth: buffer.width, height: remaining)
            collected.append((clipped, spacingToApply, child))
        } else if spacingToApply > 0 {
            let spacingShown = min(spacingToApply, availableHeight - currentHeight)
            collected.append((FrameBuffer(emptyWithHeight: spacingShown), 0, nil))
        }
    }

    /// `.window` PASS 2: align the collected children and stack them.
    ///
    /// The column hugs its widest *placed* child, Spacer or not: a Spacer fills
    /// a column's height, never its width (as in the eager stack), and a
    /// width-flexible child has already rendered at the full width, so when one
    /// is present the widest buffer IS the fill. A `nil` child marks a spacer's
    /// blank slot, which is never aligned.
    /// The explicit-guide run over the rows a lazy column actually placed, or
    /// `nil` — the common answer, which is why the question is asked before the
    /// three arrays that would carry it are built. See ``AlignmentGuideQuery/mayBeExplicit(in:)``.
    func placedGuideRun(
        _ collected: [(buffer: FrameBuffer, spacingBefore: Int, child: ChildView?)],
        fixedExtent: Int?, minimumExtent: Int, context: RenderContext
    ) -> AlignmentGuideRun? {
        let query = AlignmentGuideQuery.horizontal(alignment)
        guard collected.contains(where: { $0.child?.mayHaveExplicitGuide(query) == true }) else { return nil }
        let placed = collected.compactMap { entry in entry.child.map { ($0, entry.buffer) } }
        return AlignmentGuideRun.horizontal(
            placed.map(\.0),
            sizes: placed.map { (width: $0.1.width, height: $0.1.height) },
            alignment: alignment,
            fixedExtent: fixedExtent,
            minimumExtent: minimumExtent,
            context: context)
    }

    func assembleWindow(
        _ collected: [(buffer: FrameBuffer, spacingBefore: Int, child: ChildView?)],
        isRow: @autoclosure () -> @MainActor (WindowedRow) -> Bool, context: RenderContext
    ) -> FrameBuffer {
        let maxWidth = collected.map(\.buffer.width).max() ?? 0

        // Explicit guides resolve over the children this stack actually PLACED.
        // A lazy stack stops at the first row that will not fit, so the run is
        // the realized rows, which is why a guide is best used on content whose
        // realized set is stable. (SwiftUI's lazy stacks ignore explicit guides
        // altogether, measured; decisions-GUIDE A-GUIDE-1.) A run wider than
        // the space the column was given is placed as the eager column places
        // it: every guide on one line, each row padded to that space, not to
        // the run, and what hangs past its edge drawn past it (decisions
        // B-GUIDE-1) — padded to the run, a push of up to 2^20 cells built a
        // line that long for each row, every frame (decisions B-GUIDE-2).
        let guideRun = placedGuideRun(
            collected, fixedExtent: nil, minimumExtent: maxWidth, context: context)

        // A row the change put in fades in; one with a removal of its own
        // plays it where it was (`WindowedRowFade`).
        var fade = WindowedRowFade(context: context)
        var zOrder = WindowedZOrder()
        var result = FrameBuffer()
        var placedIndex = 0
        for (buffer, spacingToApply, child) in collected {
            guard let child else {
                result.appendVertically(buffer, spacing: spacingToApply)
                continue
            }
            defer { placedIndex += 1 }
            let y = result.height + FrameBuffer.appliedGap(spacingToApply, after: result.height, before: buffer.height)
            let buffer = fade.drawn(
                buffer, WindowedRow(child, under: context.identity),
                x: guideRun?.offsets[placedIndex] ?? Self.gradientX(childWidth: buffer.width, extent: maxWidth, alignment: alignment), y: y)
            let alignedBuffer =
                guideRun.map {
                    buffer.placedHorizontallyDrawingOverhang(
                        inWidth: min($0.extent, max(0, context.availableWidth)), offset: $0.offsets[placedIndex],
                        isMeasuring: context.isMeasuring)
                } ?? buffer.horizontallyAligned(toWidth: maxWidth, alignment: alignment)
            zOrder.append(alignedBuffer, of: child, to: &result, spacing: spacingToApply)
        }
        // Drawn again in ascending z-index where a drawn row has one of its own
        // (`WindowedZOrder`).
        return fade.finish(drawingOver: zOrder.finish(result, context: context), isRow: isRow())
    }
}
