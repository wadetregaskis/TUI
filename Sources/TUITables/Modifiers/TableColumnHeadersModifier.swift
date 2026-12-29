//  🖥️ TUI — A Terminal UI framework for Swift
//  TableColumnHeadersModifier.swift
//
//  `tableColumnHeaders(_:)` — whether the tables in a subtree draw their
//  column headers.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

// MARK: - Environment

extension EnvironmentValues {
    /// EnvironmentKey for the column headers' visibility in force for a subtree.
    private struct TableColumnHeadersVisibilityKey: EnvironmentKey {
        static let defaultValue: Visibility = .automatic
    }

    /// Whether the tables in this subtree draw their column headers: only
    /// `.hidden` takes the header line away.
    var tableColumnHeadersVisibility: Visibility {
        get { self[TableColumnHeadersVisibilityKey.self] }
        set { self[TableColumnHeadersVisibilityKey.self] = newValue }
    }
}

// MARK: - Modifier

extension View {
    /// Shows or hides the line of column titles at the top of each ``Table``
    /// inside this view.
    ///
    /// A table draws its headers unless told not to; hiding them gives that
    /// line to the rows. With the headers hidden, a
    /// sortable table still sorts from the keyboard (Ctrl-S, Ctrl-D), and its
    /// columns are sized as before.
    ///
    /// ```swift
    /// Table(people) {
    ///     TableColumn("Name", value: \.name)
    /// }
    /// .tableColumnHeaders(.hidden)
    /// ```
    ///
    /// - Parameter visibility: `hidden` takes the headers away; `visible` and
    ///   `automatic` both keep them.
    /// - Returns: A view whose tables draw their headers as `visibility` says.
    nonisolated public func tableColumnHeaders(_ visibility: Visibility) -> some View {
        environment(\.tableColumnHeadersVisibility, visibility)
    }
}
