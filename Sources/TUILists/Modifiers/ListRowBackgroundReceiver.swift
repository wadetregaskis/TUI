//  🖥️ TUI — A Terminal UI framework for Swift
//  ListRowBackgroundReceiver.swift
//
//  Where `.listRowBackground(_:)` reports its colour when the row it is in is
//  drawn by a container that paints its rows itself: a `Table`.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

// TABLE-ROW-BG (2026-12-13). Probe:
// `Tools/SwiftUIProbes/Table row backgrounds (TABLE-ROW-BG)/rowbg.swift`.
/// What a `.listRowBackground(_:)` colour does inside a table cell: it is the
/// ROW's, so the cell draws no fill of its own and hands the colour to the
/// table, which paints the whole row with it, its selection gutter and the gaps
/// between its columns included, under the selection and focus highlights.
///
/// A cell's fill could not do that: it stopped at the cell, and drawn inside
/// the row it beat the row's own paint, so a selected row showed the tint, not
/// the selection. SwiftUI's table on macOS ignores the modifier (measured on
/// macOS 15.8.3); honouring it only gives a row the tint its program asked for.
///
/// Installed by `Table` on every cell it draws, measured or not, so that a
/// cell under a table never paints the fill, whichever pass drew it: a buffer
/// a memo kept from a measure would otherwise come back painted. A `List`
/// clears it for its own rows (`_ListCore`), whose fill it draws as ever.
package enum ListRowBackgroundReceiver: Sendable {
    /// A cell drawn to be measured or probed: no fill, and the colour goes
    /// nowhere.
    case ignoring

    /// A cell of a row being drawn: no fill, and the colour goes to `report`.
    case collecting(ListRowBackgroundReport)

    /// Hands `color` to the row, if this receiver is collecting.
    @MainActor
    func receive(_ color: Color) {
        guard case .collecting(let report) = self else { return }
        report.receive(color)
    }
}

/// The colour a table row's cells asked for with `.listRowBackground(_:)`,
/// gathered while the row's cells draw (``ListRowBackgroundReceiver``).
@MainActor
package final class ListRowBackgroundReport {
    /// The colour the row is painted with, resolved against the palette of
    /// the cell that asked, or `nil` where no cell asked.
    ///
    /// The first one asked for: on one view, the innermost statement, which is
    /// the one a `List` row shows too (its fill is drawn over the outer one's);
    /// across the row, the first column's that asks.
    package private(set) var color: Color?

    /// No arguments, spelled out because the implicit initializer is internal
    /// and TUITables makes these, for its rows.
    package init() {}

    /// Takes `color` as the row's, unless a cell already named one.
    func receive(_ color: Color) {
        if self.color == nil { self.color = color }
    }
}

/// A row background's report, shared by the live render and by a memo
/// replaying it: a cell's view served from a memo reports its colour again,
/// into the row drawing now, as a list row's context menu does
/// (`RowMenuReporter`).
@MainActor
enum ListRowBackgroundReporter {
    /// The journal kind of the report.
    static let kind = EffectJournal.Kind("listRowBackground.tableRow")

    /// Reports `color` to the receiver `context` draws under, if it has one,
    /// and answers whether it did: then the caller draws no fill.
    ///
    /// - Parameters:
    ///   - color: The row's colour, already resolved, or `nil` for none: then
    ///     nothing is reported, and the answer still says a table draws the row.
    ///   - context: The context the modifier renders under.
    /// - Returns: Whether a table draws this row's background.
    static func reportsToTableRow(_ color: Color?, context: RenderContext) -> Bool {
        guard let receiver = context.environment.listRowBackgroundReceiver else { return false }
        guard let color, case .collecting = receiver else { return true }
        receiver.receive(color)
        context.environment.volatileReadTracker?.recordReplayableEffect()
        if let journal = context.recordingEffectJournal {
            journal.append(
                EffectJournal.Entry(kind: kind, channelToken: context.environment.keyChannelToken) { replay in
                    replay.environment.listRowBackgroundReceiver?.receive(color)
                })
        }
        return true
    }
}

extension EnvironmentValues {
    /// Where a `.listRowBackground(_:)` colour goes instead of being drawn:
    /// see ``ListRowBackgroundReceiver``. `nil` outside a table's cells, and in
    /// a `List`'s rows.
    package var listRowBackgroundReceiver: ListRowBackgroundReceiver? {
        get { self[ListRowBackgroundReceiverKey.self] }
        set { self[ListRowBackgroundReceiverKey.self] = newValue }
    }

    /// For a `List`'s rows, which draw their own `.listRowBackground(_:)`: a
    /// list in a table's cell takes its rows' colours back from the table.
    /// Writes nothing, and so copies nothing, where no table installed one.
    mutating func drawingItsOwnRowBackgrounds() {
        if listRowBackgroundReceiver != nil { listRowBackgroundReceiver = nil }
    }
}

/// Render-neutral, as ``RowEditRestrictions``' key is: a new report each row
/// is a mailbox the row posts into, not something it draws from. Whether a
/// receiver is there at all does change the drawing (no fill), but a table
/// installs one on every cell it draws and a `List` clears it on every row,
/// so no view is drawn under both.
private struct ListRowBackgroundReceiverKey: EnvironmentKey, _RenderNeutralEnvironmentKey {
    static let defaultValue: ListRowBackgroundReceiver? = nil
}
