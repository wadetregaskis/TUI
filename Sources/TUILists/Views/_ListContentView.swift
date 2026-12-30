//  🖥️ TUI — A Terminal UI framework for Swift
//  _ListContentView.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIFoundation
import TUIView

// MARK: - List Content View

/// Simple view that renders pre-computed lines.
struct _ListContentView: View, Renderable {
    var lines: [String]

    /// The breathing rows' cells, already positioned among `lines` — the
    /// container shifts them past its border along with the lines themselves.
    var runs: [AnimatedCellRun] = []

    /// The rows' own claims — the selection marks and the still backgrounds the
    /// list paints, positioned and travelling the same way. The rows' CONTENT
    /// claims for itself and arrives separately (`PopulatedRenderState.contentClaims`).
    var claims: [OpacityRegion] = []

    /// Every line's width but the filler's, where the composer made them all
    /// one, so the buffer is built without measuring them again.
    var knownWidth: Int?

    /// How many empty lines at the end only fill the list's height.
    var fillerLines = 0

    var body: Never {
        fatalError("_ListContentView renders via Renderable")
    }

    /// Empty lines added up to `height`.
    mutating func fill(toHeight height: Int) {
        guard lines.count < height else { return }
        fillerLines += height - lines.count
        lines.append(contentsOf: repeatElement("", count: height - lines.count))
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        var buffer = knownWidth.map { width in
            let known = lines.count - fillerLines
            return FrameBuffer(
                lines: lines, width: known > 0 ? width : 0, uniformWidth: fillerLines == 0 || known == 0,
                lineWidths: Array(repeating: width, count: known) + Array(repeating: 0, count: fillerLines))
        } ?? FrameBuffer(lines: lines)
        // A measure pass draws nothing, so a run left on it would describe
        // cells that were never on screen — and keep the clock alive from a
        // pass that produced no frame.
        guard !context.isMeasuring else { return buffer }
        buffer.animatedCells = runs
        buffer.opacityRegions = claims
        return buffer
    }
}
