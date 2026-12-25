//  🖥️ TUI — A Terminal UI framework for Swift
//  ScreenSelection+Notifications.swift
//
//  A selection on a notification's text, followed from frame to frame and
//  highlighted on the notification itself.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

extension ScreenSelection {
    /// `buffer`, the notification `toast` as drawn this frame, with the
    /// highlight of the selection on it, where there is one and its cells still
    /// read what was selected.
    ///
    /// Drawn on the notification before it is composited, so the highlight
    /// fades and moves with it. As on the page
    /// (``takeFrame(_:width:palette:top:underPresentation:presented:)``), a
    /// selection being made follows the text, and a finished one goes for good
    /// once its cells read something else, unless its own menu is open.
    @MainActor
    func highlighting(_ toast: Toast, in buffer: FrameBuffer, palette: any Palette) -> FrameBuffer {
        guard var selection = selectionForFrame, selection.toast == toast.id else { return buffer }
        var cellCache: [Int: [Character?]] = [:]
        func cellsOf(_ row: Int) -> [Character?] {
            if let cached = cellCache[row] { return cached }
            let cells = row >= 0 && row < toast.lines.count ? Self.cells(of: toast.lines[row]) : []
            cellCache[row] = cells
            return cells
        }
        if selection.isMaking {
            selection.text = Self.text(of: selection, cells: cellsOf)
            markTextFresh()
            clearVerifiedLines()
        } else {
            let stillMatches =
                if selection.isHighlighted, matchesVerifiedLines(for: selection, in: toast.lines) {
                    true
                } else {
                    selection.isHighlighted && Self.text(of: selection, cells: cellsOf) == selection.text
                }
            guard stillMatches else {
                loseHighlight()
                return buffer
            }
            recordVerifiedLines(for: selection, in: toast.lines)
        }
        selectionForFrame = selection
        return Self.highlighting(
            selection, in: buffer, palette: palette, frames: toast.regions.textFrames,
            pictures: toast.regions.pictureRects, cells: cellsOf)
    }

    /// Keeps `drawn`, the notifications of this frame that nothing covers, to
    /// select from, the one on top last. A selection on one that has gone, or
    /// that something covers now, goes with it.
    @MainActor
    func takeToasts(_ drawn: [Toast]) {
        toasts = drawn
        if let toast = current?.toast, !drawn.contains(where: { $0.id == toast }) { loseHighlight() }
    }

    /// Drops the selection, unless its own menu is open over it, whose Copy
    /// copies what was selected: then only its highlight, until the menu goes.
    private func loseHighlight() {
        if menuAnchor == nil { clear() } else { current?.isHighlighted = false }
    }
}
