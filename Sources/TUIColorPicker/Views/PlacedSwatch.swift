//  🖥️ TUI — A Terminal UI framework for Swift
//  PlacedSwatch.swift
//
//  Where a swatch grid drew each of its swatches, and what both grids do with
//  that: take clicks, and say which swatch to keep in view.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

/// A swatch of a colour grid as it was drawn: which one it is, and its cells in
/// the grid's buffer.
struct PlacedSwatch: Equatable, Sendable {
    /// The swatch's index in its grid: into the entries of a
    /// ``_SwatchGridCore``, or the palette index in a ``_Color256GridCore``.
    let index: Int
    let x: Int
    let y: Int
    let width: Int
    var height = 1

    // Decisions B89: a release off the swatch picks nothing.
    /// Makes `swatches` answer a click, and tells a scroll view around the grid
    /// what to keep in view.
    ///
    /// One handler per swatch, so that a click maps to an exact index without
    /// any event-coordinate arithmetic. A click focuses the grid and then calls
    /// `commit` with the index; a release off the swatch picks nothing.
    ///
    /// - Parameters:
    ///   - swatches: Every swatch drawn.
    ///   - cursor: The index the grid's cursor is on.
    ///   - buffer: The grid's buffer, which the regions join.
    ///   - focusID: The grid's focus id.
    ///   - dispatcher: Where the handlers are registered.
    ///   - context: The grid's render context.
    ///   - commit: Picks the swatch of that index.
    @MainActor
    static func attachRegions(
        for swatches: [Self], cursor: Int, to buffer: inout FrameBuffer, focusID: String,
        dispatcher: MouseEventDispatcher, context: RenderContext, commit: @escaping @MainActor (Int) -> Void
    ) {
        let focusManager = context.environment.focusManager
        for swatch in swatches {
            let index = swatch.index
            let handlerID = dispatcher.register(in: context) { event in
                guard event.phase == .released, event.button == .left else {
                    return event.phase == .pressed && event.button == .left
                }
                focusManager?.focus(id: focusID)
                commit(index)
                return true
            }
            dispatcher.fileClickRecognizer(.plain, for: handlerID, in: context)
            // Mouse-only: no `focusID`. Carrying it on all 256 identical
            // one-line cells is what broke arrow-key reveal —
            // `revealTarget` resolves a within-control move to the SMALLEST
            // region under the id, and with 256 of the same height that is
            // whichever came first (the top-left swatch), never the cursor.
            // Nothing else reads a region's focusID, and the click closure
            // focuses the grid explicitly, so dropping it costs nothing.
            buffer.hitTestRegions.append(swatch.region(handlerID: handlerID, focusID: nil))
        }
        publishRevealRegions(
            for: swatches, cursor: cursor, to: &buffer, focusID: focusID, dispatcher: dispatcher, context: context)
    }

    /// Publishes the two regions the reveal contract asks for — the same shape
    /// `List` and `Table` publish, and for the same reason.
    ///
    /// `FrameBuffer.revealTarget` reads the UNION of the id's regions when focus
    /// has just arrived (show the whole grid) and the SMALLEST when focus moved
    /// WITHIN the control (show only what changed — here, the swatch the arrow
    /// keys just landed on). So the grid needs exactly one whole-grid region and
    /// one cursor-sized region, not one per swatch.
    ///
    /// Both carry an inert handler: these exist to be measured, not clicked —
    /// the per-swatch regions own the mouse, and come after these in the buffer
    /// so they win the hit test.
    @MainActor
    private static func publishRevealRegions(
        for swatches: [Self], cursor: Int, to buffer: inout FrameBuffer, focusID: String,
        dispatcher: MouseEventDispatcher, context: RenderContext
    ) {
        guard let first = swatches.first else { return }
        let inert = dispatcher.registerPassive(in: context) { _ in false }
        var (left, top, right, bottom) = (first.x, first.y, first.x, first.y)
        for swatch in swatches {
            left = min(left, swatch.x)
            top = min(top, swatch.y)
            right = max(right, swatch.x + swatch.width)
            bottom = max(bottom, swatch.y + swatch.height)
        }
        buffer.hitTestRegions.insert(
            HitTestRegion(
                offsetX: left, offsetY: top, width: max(1, right - left), height: bottom - top,
                handlerID: inert, focusID: focusID),
            at: 0)
        if let swatch = swatches.first(where: { $0.index == cursor }) {
            buffer.hitTestRegions.insert(swatch.region(handlerID: inert, focusID: focusID), at: 1)
        }
    }

    private func region(handlerID: HitTestRegion.HandlerID, focusID: String?) -> HitTestRegion {
        HitTestRegion(
            offsetX: x, offsetY: y, width: width, height: height, handlerID: handlerID, focusID: focusID)
    }

    /// The focus-resolved emphasis cycle, current frame, and mark glyph shared
    /// by both swatch grids.
    struct GridMark {
        let cycle: SelectionEmphasisCycle
        let indicator: SelectionEmphasis
        let glyph: String
    }

    /// Registers `handler` (when not measuring) and resolves the emphasis cycle,
    /// current indicator frame, and mark glyph for a swatch grid.
    @MainActor
    static func resolveMark(
        for handler: any Focusable, focusID: String, context: RenderContext
    ) -> GridMark {
        if !context.isMeasuring {
            FocusRegistration.register(context: context, handler: handler, focusID: focusID)
        }
        let isFocused = FocusRegistration.isFocused(context: context, focusID: focusID)
        // The CYCLE, not this tick's colour: the cursor swatch's mark is handed
        // to the run loop rather than rebuilt by re-rendering the whole panel
        // (and the page behind it) on every tick.
        //
        // Drawing only — see `RenderContext.indicatesFocus(_:)`. The check mark
        // on the cursor swatch announces focus, so it goes with the effect; the
        // keys never read this.
        let cycle = context.environment.selectionEmphasis.cycle(context.indicatesFocus(isFocused))
        let indicator = cycle.frames[cycle.step % max(1, cycle.frames.count)]
        let glyph = context.textSpelling.isASCII ? _SwatchGridCore.asciiSelectionMark : _SwatchGridCore.selectionMark
        return GridMark(cycle: cycle, indicator: indicator, glyph: glyph)
    }

    /// Attaches the cursor swatch's animated mark run and the per-swatch mouse
    /// and reveal regions when the current pass is live.
    @MainActor
    static func attachCursorRunAndRegions(
        to buffer: inout FrameBuffer, cursor: Int, focusID: String, context: RenderContext,
        cursorRun: () -> AnimatedCellRun?, swatches: () -> [Self],
        commit: @escaping @MainActor (Int) -> Void
    ) {
        guard !context.isMeasuring else { return }
        if let run = cursorRun() {
            buffer.animatedCells = [run]
        }
        if context.environment.isEnabled, let dispatcher = context.environment.mouseEventDispatcher {
            attachRegions(
                for: swatches(), cursor: cursor, to: &buffer, focusID: focusID,
                dispatcher: dispatcher, context: context, commit: commit)
        }
    }

    /// The cursor swatch's mark for the run loop to play, so that the breath
    /// redraws one line of one swatch and not the panel around it; `nil` where
    /// the mark is still.
    ///
    /// - Parameters:
    ///   - cycle: The emphasis in force.
    ///   - ends: What the mark breathes between. Equal ends (a swatch or an ink
    ///     with no RGB) are a still mark.
    ///   - line: Which of the swatch's lines the mark is on.
    ///   - text: The line drawn with the mark in one frame's colour.
    @MainActor
    func markRun(
        _ cycle: SelectionEmphasisCycle, ends: (dim: Color, bright: Color), line: Int = 0,
        text: ((color: Color, isBold: Bool)) -> String
    ) -> AnimatedCellRun? {
        guard cycle.isAnimating, cycle.isAnimating(dim: ends.dim, bright: ends.bright) else { return nil }
        return AnimatedCellRun(
            offsetX: x, offsetY: y + line, width: width,
            // One ramp for the run: its ends do not change while it plays.
            frames: cycle.colors(dim: ends.dim, bright: ends.bright).map { text((color: $0, isBold: cycle.isFocused)) },
            frameTicks: cycle.frameTicks, clock: cycle.clock)
    }
}
