//  🖥️ TUI — A Terminal UI framework for Swift
//  RowEditRestrictions+LinkButtons.swift
//
//  A list row of two links or more, drawn again with its links as buttons.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIView

extension RowEditRestrictions {
    // 2026-11-30: a case the owner's ruling PL-LINKFACE did not cover.
    /// Draws a list row with `draw`, and again, its links as buttons, where the
    /// first drawing reported two links or more in it.
    ///
    /// A row of one `NavigationLink` draws it as its label: the row is the control,
    /// and its Return, Space or click follows the link. A row of two had both drawn
    /// so, and the list follows only the first: a click on the second followed the
    /// first, and no key reached the second. So a row of several keeps them as
    /// buttons, each a Tab stop with its own click, with a selection or without
    /// one.
    ///
    /// Known in the same frame, from the links the row reports as it draws, so the
    /// row never shows labels first. The second drawing is under an environment
    /// value (``EnvironmentValues/listRowLinksDrawAsButtons``) and a new measure
    /// generation, with what the render cache kept below the row (`identity`)
    /// dropped first, so nothing the first drawing measured or drew is served to
    /// it. Such a row is drawn twice a frame and memoised by neither drawing; a
    /// row of one link or none is drawn once, as before. The first drawing's
    /// registrations are those of the row's controls other than its links, which
    /// the second makes again under the same ids.
    package static func drawingRowLinksAsButtons<Drawn>(
        _ draw: (RenderContext) -> Drawn, row: Int, identity: ViewIdentity, in context: RenderContext
    ) -> Drawn {
        let drawn = draw(context)
        guard let restrictions = context.environment.listRowEditRestrictions,
            restrictions.rowsOfSeveralLinks.contains(row), !context.environment.listRowLinksDrawAsButtons
        else { return drawn }
        // What the first drawing kept below the row, its labels, is not what the
        // row draws: a memo below would serve it to the second, as it compares no
        // environment written here.
        context.renderCache?.clearAffected(by: identity, includingAncestors: false)
        var buttons = context
        buttons.environment.listRowLinksDrawAsButtons = true
        // And out of reach of what the first drawing measured: a row's stacks keep
        // the layout they made at a place for the pass, under any environment.
        let drawnAsButtons = draw(buttons.invalidatingMeasureMemo())
        // Nor is what the second kept what the next frame's first drawing, without
        // the value, should be served.
        context.renderCache?.clearAffected(by: identity, includingAncestors: false)
        return drawnAsButtons
    }
}

extension EnvironmentValues {
    private struct ListRowLinksDrawAsButtonsKey: EnvironmentKey {
        static let defaultValue = false
    }

    /// Whether the `NavigationLink`s of the list row drawing now are drawn as
    /// buttons: set for a row of two links or more
    /// (``RowEditRestrictions/drawingRowLinksAsButtons(_:row:identity:in:)``).
    package var listRowLinksDrawAsButtons: Bool {
        get { self[ListRowLinksDrawAsButtonsKey.self] }
        set { self[ListRowLinksDrawAsButtonsKey.self] = newValue }
    }
}
