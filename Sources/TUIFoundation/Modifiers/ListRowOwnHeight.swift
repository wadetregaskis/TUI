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
/// The row is measured as a scroll view measures its content, against a
/// budget that grows until the row stops filling it (``naturalExtent(along:context:startingBudget:measure:)``):
/// a stack reports no more than the height it is offered, so a measure in
/// the list's height said a column of thirty texts was twelve lines.
///
/// The second drawing is in a measure generation of its own, with what the
/// render cache kept below the row (`identity`) dropped first, as a row of
/// several links is drawn again (``drawingRowLinksAsButtons(_:row:identity:in:)``):
/// what the first measured and drew at the list's height is not served to it.
/// So a row taller than its list costs a measure and a second drawing on each
/// frame it is drawn in, and every other row one comparison.
///
/// - Parameters:
///   - draw: Draws the row in a context.
///   - height: The height of what `draw` made.
///   - identity: The row's identity.
///   - context: The context the list draws its rows in.
///   - natural: The row's size in a context, offered its width and no height.
@MainActor
package func drawingRowAtItsOwnHeight<Drawn>(
    _ draw: (RenderContext) -> Drawn, height: (Drawn) -> Int, identity: ViewIdentity, in context: RenderContext,
    natural: (RenderContext) -> ViewSize
) -> Drawn {
    let drawn = draw(context)
    let offered = context.availableHeight
    guard height(drawn) >= offered else { return drawn }
    let measured = naturalExtent(
        along: .vertical, context: context, startingBudget: naturalExtentStartingBudget(forVisible: offered),
        measure: natural)
    let size = measured.size
    guard !measured.fillsBudget, !size.isHeightFlexible, size.height > offered else { return drawn }
    context.renderCache?.clearAffected(by: identity, includingAncestors: false)
    var whole = context
    whole.availableHeight = size.height
    return draw(whole.invalidatingMeasureMemo())
}

/// ``drawingRowAtItsOwnHeight(_:height:identity:in:natural:)`` for a row that
/// is one view, drawn and measured as that view.
@MainActor
package func drawingRowAtItsOwnHeight(
    _ view: some View, identity: ViewIdentity, in context: RenderContext
) -> FrameBuffer {
    drawingRowAtItsOwnHeight(
        { TUIView.renderToBuffer(view, context: $0) }, height: \.height, identity: identity, in: context,
        natural: { measureChild(view, proposal: ProposedViewSize(width: $0.availableWidth, height: nil), context: $0) })
}
