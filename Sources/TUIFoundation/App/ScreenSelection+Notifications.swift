//  🖥️ TUI — A Terminal UI framework for Swift
//  ScreenSelection+Notifications.swift
//
//  The text of a notification, which a drag over it selects and the copy key
//  copies whole while the notification has the focus.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

// Owner, 2026-12-24 (S3): "Notification text should be selectable and copyable".
extension ScreenSelection {
    /// A notification as the last frame drew it: what a selection made on it
    /// reads.
    ///
    /// A selection on one is in the notification's own coordinates, and reads
    /// and highlights the notification's own lines, not the frame's: it stays
    /// on its text when another notification goes and this one moves up, and
    /// the page's own selection, under it, is no concern of its.
    package struct Toast {
        /// What names it from frame to frame.
        package let id: String

        /// Its cells, border and all, in the page's coordinates.
        let frame: Rect

        /// Its text's cells, in its own coordinates; `nil` for one that draws
        /// none.
        let text: Rect?

        /// Its lines, as drawn, with no highlight.
        package let lines: [String]

        /// Its regions, in its own coordinates: where its texts and pictures are.
        package let regions: [HitTestRegion]

        /// Its message as it was written, before it was wrapped; `nil` for one
        /// that draws views in place of a message.
        let message: String?

        /// The notification `id` names, drawn as `buffer` at (`x`, `y`) of the page.
        package init(id: String, buffer: FrameBuffer, x: Int, y: Int, message: String?) {
            self.id = id
            self.frame = Rect(x: x, y: y, width: buffer.width, height: buffer.height)
            // The views in place of a message may be several, each with its own.
            var text: Rect?
            for region in buffer.hitTestRegions where region.handlerID == .notificationText {
                let cells = Rect(x: region.offsetX, y: region.offsetY, width: region.width, height: region.height)
                text = text?.union(cells) ?? cells
            }
            self.text = text
            self.lines = buffer.lines
            self.regions = buffer.hitTestRegions
            self.message = message
        }

        /// What the copy key copies while it has the focus and nothing is
        /// selected: its message, or, of the views in its place, the text they draw.
        var wholeText: String {
            if let message { return message }
            guard let text else { return "" }
            let corner = Point(x: text.x, y: text.y)
            return ScreenSelection.text(
                of: Selection(anchor: corner, head: corner, clip: text, shape: .stream, unit: .box, text: ""), in: lines)
        }
    }

    /// The notification at `point`, a cell of the page: the one on top.
    func toast(at point: Point) -> Toast? {
        toasts.last { $0.frame.contains(point) }
    }

    /// The notification `selection` is on, or `nil` for one on the page, a
    /// sheet or an alert.
    private func toast(of selection: Selection) -> Toast? {
        selection.toast.flatMap { id in toasts.first { $0.id == id } }
    }

    /// The lines `selection` reads: its notification's, or the frame's.
    func lines(of selection: Selection) -> [String] {
        selection.toast == nil ? frameLines : toast(of: selection)?.lines ?? []
    }

    /// The regions of what `selection` reads (``lines(of:)``).
    func regions(of selection: Selection) -> [HitTestRegion] {
        selection.toast == nil ? frameRegions : toast(of: selection)?.regions ?? []
    }

    /// `point`, a cell of the page, in the coordinates `selection` keeps: its
    /// notification's, or the page's own.
    func onSurface(_ point: Point, of selection: Selection) -> Point {
        guard let toast = toast(of: selection) else { return point }
        return toast.onSurface(point)
    }

    /// The copy key, pressed: copies the selection while it is drawn, or with
    /// none the whole text of the notification that has the focus. `false`
    /// where none has it, or it has no text, so that the key goes on.
    package func copyFromFocusedToast() -> Bool {
        guard let id = focusedToast(), let text = toasts.first(where: { $0.id == id })?.wholeText, !text.isEmpty
        else { return false }
        if current?.isHighlighted == true { return copySelection() }
        copy(text, [])
        return true
    }
}

extension ScreenSelection.Toast {
    /// `point`, a cell of the page, as a cell of the notification.
    func onSurface(_ point: ScreenSelection.Point) -> ScreenSelection.Point {
        ScreenSelection.Point(x: point.x - frame.x, y: point.y - frame.y)
    }
}
