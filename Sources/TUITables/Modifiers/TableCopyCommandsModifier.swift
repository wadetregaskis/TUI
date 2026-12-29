//  🖥️ TUI — A Terminal UI framework for Swift
//  TableCopyCommandsModifier.swift
//
//  `tableCopyCommands(_:)` — whether the tables in a subtree offer Copy and
//  Copy As.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

// MARK: - Environment

extension EnvironmentValues {
    /// EnvironmentKey for whether the tables in a subtree offer Copy and Copy As.
    private struct TableCopyCommandsKey: EnvironmentKey {
        static let defaultValue: Visibility = .automatic
    }

    /// Whether the tables in this subtree offer Copy and Copy As: only
    /// `.visible` turns them on.
    var tableCopyCommands: Visibility {
        get { self[TableCopyCommandsKey.self] }
        set { self[TableCopyCommandsKey.self] = newValue }
    }
}

// MARK: - Modifier

// TUI's own (TABLE-COPY: items B5 and C4 of the owner's batch for am, née
// tuitop). Off by default, as a SwiftUI table copies nothing and adds no menu
// of its own.
extension View {
    /// Sets whether the tables in this view let people copy their rows as text.
    ///
    /// With the commands visible, a ``Table`` offers two commands:
    ///
    /// - **Copy** puts the selected rows on the clipboard as tab-separated
    ///   text, which a spreadsheet pastes into cells. The Copy key (⌃C, or
    ///   whatever ``EnvironmentValues/commandKey`` makes ⌘C) does the same
    ///   while the table has the focus.
    /// - **Copy As** puts the rows on the clipboard as plain text with the
    ///   columns lined up, as tab-separated text, as CSV, or as a Markdown
    ///   table.
    ///
    /// Both appear at the end of the row's context menu, which a secondary
    /// click on a row opens, or ⇧F10 on the cursor row. They act on the rows a
    /// selection menu would act on: the selection, when the row is in it, or
    /// else that row. They also appear in the column header's menu, opened by
    /// a secondary click on the header or by Return on a column picked with
    /// ⌃K, where they act on the selection. Copy As with no rows to act on
    /// copies them all.
    ///
    /// The text holds the columns the table shows, in the order it shows them,
    /// and starts with a line of their titles. That includes any a compact
    /// table leaves out to fit a narrow terminal. Each cell is the text it
    /// shows, in full rather than cut to fit its column: a key path's value,
    /// or a `Text`'s words. A cell that is some other view gives the text it
    /// draws.
    ///
    /// ```swift
    /// Table(processes, selection: $selection) {
    ///     TableColumn("Name", value: \.name)
    ///     TableColumn("CPU", value: \.cpu)
    /// }
    /// .tableCopyCommands(.visible)
    /// ```
    ///
    /// TUI-specific. SwiftUI's tables copy nothing unless an app adds
    /// ``View/copyable(_:)`` or `onCopyCommand(perform:)`, so a table offers
    /// these only when asked.
    ///
    /// - Parameter visibility: A value of `visible` turns the commands on, and
    ///   `hidden` or `automatic` leaves them off.
    /// - Returns: A view whose tables offer Copy and Copy As as `visibility`
    ///   says.
    nonisolated public func tableCopyCommands(_ visibility: Visibility) -> some View {
        environment(\.tableCopyCommands, visibility)
    }
}
