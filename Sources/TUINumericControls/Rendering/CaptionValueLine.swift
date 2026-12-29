//  🖥️ TUI — A Terminal UI framework for Swift
//  CaptionValueLine.swift
//
//  The rows above a linear gauge's and a progress bar's bar: the caption at the
//  left, the current value at the right of the first.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// Hunt REST-4: the clamped line cut a gauge's "100%" to "1".
/// The caption line a linear ``Gauge`` and a ``ProgressView`` draw above
/// their bar: the caption at the left edge, the current-value label at the
/// right, at least a cell apart.
///
/// The value keeps its width and the caption gives way, shortened with an
/// ellipsis: the value is what changes, and what a reader looks for, so it is
/// the part to keep whole. Both used to keep their full widths, which made the
/// line wider than the control; a stack then clamped it at the end, cutting the
/// value, so a gauge's "100%" read "1". A caption with no room
/// left at all (a value as wide as the line, or nearly) is left out, and a
/// value wider than the line is itself shortened, as nothing else would fit.
///
/// A caption of text is one row, so that it can give way (``context(_:)``). A
/// caption of more, two views one above the other, keeps its rows, with the
/// value on the first.
enum CaptionValueLine {
    /// `context` as a caption is drawn in: its text on one line, with an
    /// ellipsis where that is cut, unless the app says how many. Left to wrap,
    /// a long caption filled the first row and lost the rest without a sign.
    static func context(_ context: RenderContext) -> RenderContext {
        guard context.environment.lineLimitPolicy == .unlimited else { return context }
        var context = context
        context.environment.lineLimit = 1
        return context
    }

    /// The rows for `caption`'s rows and `value`, each `width` cells wide;
    /// none where nothing shows.
    static func lines(caption: [String], value: String, width: Int) -> [String] {
        let last = caption.lastIndex { !$0.strippedIsBlank }
        guard width > 0, last != nil || !value.strippedIsBlank else { return [] }
        let first = line(caption: caption.first ?? "", value: value, width: width)
        return [first] + (last.map { caption[0...$0].dropFirst() } ?? []).map { line(caption: $0, value: "", width: width) }
    }

    /// The line, `width` cells wide, for `caption` and `value` (each already
    /// rendered, either possibly empty).
    static func line(caption: String, value: String, width: Int) -> String {
        guard width > 0 else { return "" }
        let value = value.truncatedToWidth(width)
        let valueWidth = value.strippedLength
        // Room for the caption: the line less the value and the cell between.
        let room = valueWidth > 0 ? width - valueWidth - 1 : width
        let caption = room > 0 ? caption.truncatedToWidth(room) : ""
        let gap = width - caption.strippedLength - valueWidth
        return caption + String(Substring.spaces(max(0, gap))) + value
    }
}
