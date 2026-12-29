//  🖥️ TUI — A Terminal UI framework for Swift
//  Text+Fitting.swift
//
//  How a text is laid into the room it is given, and whether some of it is
//  left out.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

@MainActor
extension Text {
    /// `displayed`, this text's words as shown, whose runs are `runs`, laid
    /// into the width and height `context` offers: wrapped on word
    /// boundaries, and cut to the line limit and the height.
    ///
    /// - Returns: The lines; the blank rows between them, and after each
    ///   paragraph where one states its own (`nil` for a text that states
    ///   none); and how many lines the height has room for.
    func fitted(
        _ displayed: String, runs: [Run]?, context: RenderContext
    ) -> (wrapped: TextWrapping.Wrapped, spacing: Int, gaps: [Int]?, linesThatFit: Int) {
        let maxWidth = context.availableWidth
        let lineLimit = resolvedLineLimit(context: context)
        let spacing = resolvedLineSpacing(context: context)
        // The blank rows a paragraph's `lineHeight` puts after its lines
        // (`Text+ParagraphStyle.swift`).
        let gaps = Self.lineGaps(of: runs, in: displayed, width: maxWidth)
        // The height budget is in ROWS, but the wrap counts LINES — and with
        // spacing those differ. Convert first, or a spaced text lays out as many
        // lines as there are rows and then overflows by the gaps between them.
        let linesThatFit = LineSpacingRows.lines(
            fittingRows: context.availableHeight, spacing: spacing, gaps: gaps)
        let wrapped = TextWrapping.fitMeasured(
            displayed, width: maxWidth, maxLines: min(linesThatFit, lineLimit ?? linesThatFit),
            mode: style.truncationMode ?? context.environment.truncationMode,
            atWordBoundary: style.truncatesAtWordBoundary)
        return (wrapped, spacing, gaps, linesThatFit)
    }

    /// Whether some of this text is left out where `context` draws it, by the
    /// rules it is drawn by: for a view that draws a `Text`'s words itself,
    /// as a table does its cells'.
    package func isCut(in context: RenderContext) -> Bool {
        if localization != nil, let read = relocalized(in: context) { return read.isCut(in: context) }
        if isLive,
            let (read, _) = readingLive(
                at: context.liveFrameDate, in: LiveTextEnvironment(context.environment))
        {
            return read.isCut(in: context)
        }
        let font = resolvedFont(stating: style.font, context: context)
        let shown = shownWords(in: context.environment)
        let displayed = Self.displayString(
            shown.content, textCase: cascadedAttributes(context: context, font: font).effectiveTextCase,
            redaction: context.environment.effectiveRedactionReasons, context: context)
        return fitted(displayed, runs: shown.runs, context: context).wrapped.isCut
    }
}
