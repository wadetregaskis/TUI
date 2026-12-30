//  🖥️ TUI — A Terminal UI framework for Swift
//  _TableContentView.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIFoundation
import TUILists

// MARK: - Table Content View

/// Simple view that renders pre-computed lines.
struct _TableContentView: View, Renderable, Layoutable {
    let lines: [String]

    /// Each line's visible width, as the table measured it once making them:
    /// `lines.map(\.strippedLength)`.
    let lineWidths: [Int]

    /// The breathing row's cells, already positioned among `lines` — the header
    /// above and the container around shift them along with the lines.
    var runs: [AnimatedCellRun] = []

    /// The rows' opacity claims, positioned the same way and travelling the same
    /// route: a `Table` paints its rows' ink, its selection marks and its still
    /// backgrounds itself, and a translucent one of any of those owes a blend.
    var claims: [OpacityRegion] = []

    /// What the rows' view cells registered — their controls' hit regions and
    /// any overlay one raised — positioned the same way, so the container
    /// carries them to where the cells are drawn. See ``_TableRowPayload``.
    var payload = _TableRowPayload()

    /// The cells after each line, between the rows and the table's trailing
    /// edge, which the rows draw rather than the container (`TableTrailingInset`).
    var trailingCells = 0

    var body: Never {
        fatalError("_TableContentView renders via Renderable")
    }

    /// The size the rows draw at, without drawing them: each line a cell
    /// wider for the inset (`TableRowInset`) and ``trailingCells`` wider for the
    /// trailing one, and none at all for no lines. The container that holds them
    /// measures them every frame, and measured by rendering, every line was
    /// inset — a new string — only to be counted.
    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        guard !lines.isEmpty else { return ViewSize.fixed(0, 0) }
        return ViewSize.fixed((lineWidths.max() ?? 0) + 1 + trailingCells, lines.count)
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        // The table's leading inset cell, drawn as part of each row
        // (`TableRowInset`): everything here moves one cell along. The inset
        // adds exactly one cell to every line, so the widths are known.
        // And the trailing cells after it (`TableTrailingInset`).
        let inset = lineWidths.map { $0 + 1 }
        let widths = inset.map { $0 + trailingCells }
        let width = widths.max() ?? 0
        var buffer = FrameBuffer(
            lines: lines.map { TableTrailingInset.inset(TableRowInset.inset($0), cells: trailingCells) }, width: width,
            uniformWidth: widths.allSatisfy { $0 == width }, lineWidths: widths)
        // A measure pass draws nothing, so a run left on it would describe
        // cells that were never on screen — and keep the clock alive from a
        // pass that produced no frame. A claim on a measure buffer is harmless
        // by comparison, but it is the same statement about cells nobody drew.
        guard !context.isMeasuring else { return buffer }
        /// The width of the line `row` is on, after the leading inset.
        func insetWidth(_ row: Int) -> Int { inset.indices.contains(row) ? inset[row] : 0 }
        buffer.animatedCells = runs.map {
            let run = TableRowInset.inset($0)
            return TableTrailingInset.inset(run, cells: trailingCells, lineWidth: insetWidth(run.offsetY))
        }
        buffer.opacityRegions = claims.map {
            let claim = TableRowInset.inset($0)
            return TableTrailingInset.inset(claim, cells: trailingCells, lineWidth: insetWidth(claim.offsetY))
        }
        buffer.hitTestRegions = payload.hitTestRegions.map { $0.shifted(byX: 1, y: 0) }
        buffer.overlays = payload.overlays.map { $0.shifted(byX: 1, y: 0) }
        // The rows' text is inked in the foreground style, so a shadowed one's
        // shadows are cast from the rows' glyphs — not from a focused row's
        // fill (`ShapeStyle.shadow(_:)`).
        guard let paint = context.environment.foregroundStyle else { return buffer }
        return buffer.castingShadows(of: paint, context: context, owner: Self.self, glyphsOnly: true)
    }
}
