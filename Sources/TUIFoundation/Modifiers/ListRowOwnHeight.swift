//  🖥️ TUI — A Terminal UI framework for Swift
//  ListRowOwnHeight.swift
//
//  A list row is drawn in the height the list was offered, which is all a row
//  that fills its height can go by. A row taller than that (a message that
//  wraps to thirty lines in a list of twelve) was cut to it, and every height
//  the list scrolls by is the drawn row's, so the lines past the cut were
//  shown at no offset. Such a row is drawn again at the height it measures.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

/// Draws a list row at the height it has of its own, where that is more than the
/// list offered it.
package enum ListRowOwnHeight {
    /// Draws a list row with `draw`, and where the height offered cut it, again
    /// at its own height.
    ///
    /// Only a row that came back as tall as the offer can have been cut by it, so
    /// only such a row is measured, and only one that measures taller, and does
    /// not fill whatever height it is given, is drawn again: a row with a
    /// `Spacer` in a column, a `Color` or a `TextEditor` would be as tall as
    /// anything it was offered, and keeps the list's height, as before. The
    /// height the rows' container publishes (`containerRelativeFrame`) is not
    /// this one, and stays the list's.
    ///
    /// How the row is measured is ``ListRowOwnHeight/ownHeight(in:asking:)``: in the
    /// drawing's own context first, which is what the list asks a row it
    /// measures, so the two share an answer, and a row memoised by its element
    /// keeps it from frame to frame.
    ///
    /// The second drawing is in a measure generation of its own, with the
    /// buffers the render cache kept below the row (`identity`) dropped first, as
    /// a row of several links is drawn again (``RowEditRestrictions/drawingRowLinksAsButtons(_:row:identity:in:)``):
    /// what the first measured and drew at the list's height is not served to it.
    /// The sizes stay, the row's own among them, for `kept` to find.
    ///
    /// What a row costs, then. One shorter than the offer, which is every row of
    /// a list more than a few lines high, costs a comparison, and where `kept` is
    /// given a look in the size memo that finds nothing. One as tall as the offer
    /// is measured the first time it is drawn, and one taller is drawn again as
    /// well; while the row's memo holds what that found, both are served: the
    /// taller row is drawn once, at its own height, which is the drawing its memo
    /// keeps. A row with no memo (`kept` is `nil`) pays on each frame it is drawn
    /// in.
    ///
    /// A list that wants a row's height and nothing else (the rows it draws for
    /// its scroll bar's extent, most of them out of sight) passes `heightAlone`.
    /// A row the offer cut is then not drawn again: its height is written there,
    /// the cut drawing handed back, and what that drawing kept below the row
    /// dropped, as before a second drawing, so that the row drawn whole on a
    /// later frame is served none of it. A row its memo knows to be taller is
    /// drawn at its own height as ever, which is the one drawing it costs.
    ///
    /// - Parameters:
    ///   - draw: Draws the row in a context.
    ///   - height: The height of what `draw` made.
    ///   - identity: The row's identity.
    ///   - context: The context the list draws its rows in.
    ///   - heightAlone: Where to say the row's own height in place of drawing the
    ///     row at it; `nil` to have the row drawn whole.
    ///   - kept: The row's size in a context, offered its width and no height,
    ///     where a memo still holds it from an earlier ask, and `nil` where the
    ///     row would have to be measured; `nil` for a row with no such memo.
    ///   - natural: The row's size in a context, offered its width and no height.
    @MainActor
    package static func drawing<Drawn>(
        _ draw: (RenderContext) -> Drawn, height: (Drawn) -> Int, identity: ViewIdentity, in context: RenderContext,
        heightAlone: RowHeightAlone? = nil, kept: ((RenderContext) -> ViewSize?)? = nil,
        natural: (RenderContext) -> ViewSize
    ) -> Drawn {
        // A row of several links is drawn twice through here: each drawing says.
        heightAlone?.lines = nil
        let offered = context.availableHeight
        func atItsOwn(_ lines: Int) -> RenderContext {
            var whole = context
            whole.availableHeight = lines
            return whole.invalidatingMeasureMemo()
        }
        // Found taller on an earlier frame, and the same row since: its drawing
        // in the list's height would only be thrown away again.
        let known = kept.flatMap { ownHeight(in: context, asking: $0) }
        if let known, known > offered { return draw(atItsOwn(known)) }
        let drawn = draw(context)
        guard height(drawn) >= offered else { return drawn }
        guard let own = known ?? ownHeight(in: context, asking: natural), own > offered else { return drawn }
        context.renderCache?.clearAffected(by: identity, keepingSizes: true, includingAncestors: false)
        if let heightAlone {
            heightAlone.lines = own
            return drawn
        }
        return draw(atItsOwn(own))
    }

    /// The height a list row has of its own, as `ask` gives the row's size in a
    /// context, offered its width and no height: 0 for a row that fills whatever
    /// height it is given, which has none, and `nil` where `ask` cannot say.
    ///
    /// Asked in `context` first, the one the row is drawn in. An answer no height
    /// shaped (``ViewSize/isNaturalSize``) is the row's own at any height, and
    /// settles it: a `Text`, or a row of them, says how many lines it wraps to
    /// whatever it is offered.
    ///
    /// Any other answer may be the offer's: a stack reports no more than the
    /// height it is offered, so a measure in the list's height said a column of
    /// thirty texts was twelve lines. Such a row is asked as a scroll view asks
    /// its content, against a budget that grows until the row stops filling it
    /// (``NaturalExtent/answer(along:context:startingBudget:measure:)``).
    @MainActor
    private static func ownHeight(in context: RenderContext, asking ask: (RenderContext) -> ViewSize?) -> Int? {
        guard var size = ask(context) else { return nil }
        if !size.isNaturalSize {
            var unanswered = false
            let measured = NaturalExtent.answer(
                along: .vertical, context: context,
                startingBudget: NaturalExtent.startingBudget(forVisible: context.availableHeight)
            ) { probe in
                if let answer = ask(probe) { return answer }
                // No lines, which is under any budget, so the ladder ends here.
                unanswered = true
                return ViewSize(width: 0, height: 0)
            }
            if unanswered { return nil }
            if measured.fillsBudget { return 0 }
            size = measured.size
        }
        return size.isHeightFlexible ? 0 : size.height
    }

    /// ``ListRowOwnHeight/drawing(_:height:identity:in:heightAlone:kept:natural:)``
    /// for a row that is one view, drawn and measured as that view.
    @MainActor
    package static func drawing(
        _ view: some View, identity: ViewIdentity, in context: RenderContext, heightAlone: RowHeightAlone? = nil
    ) -> FrameBuffer {
        drawing(
            { TUIView.renderToBuffer(view, context: $0) }, height: \.height, identity: identity, in: context,
            heightAlone: heightAlone,
            natural: { measureChild(view, proposal: ProposedViewSize(width: $0.availableWidth, height: nil), context: $0) })
    }
}
