//  🖥️ TUI — A Terminal UI framework for Swift
//  ListCopyCommandsModifier.swift
//
//  `listCopyCommands(_:)` — whether the lists in a subtree offer Copy.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

// MARK: - Environment

extension EnvironmentValues {
    /// EnvironmentKey for whether the lists in a subtree offer Copy.
    private struct ListCopyCommandsKey: EnvironmentKey {
        static let defaultValue: Visibility = .automatic
    }

    /// Whether the lists in this subtree offer Copy: only `.visible` turns it
    /// on.
    var listCopyCommands: Visibility {
        get { self[ListCopyCommandsKey.self] }
        set { self[ListCopyCommandsKey.self] = newValue }
    }
}

// MARK: - Modifier

// TUI's own (LIST-COPY, after TABLE-COPY's `tableCopyCommands(_:)`), 2026-12-09.
// Off by default, as a SwiftUI list copies nothing and adds no menu of its own.
// A modifier of its own rather than the table's: a list has no columns, so of
// the table's forms only plain text means anything, and one modifier for both
// would turn copying on in every table and list beneath it at once.
extension View {
    /// Sets whether the lists in this view let people copy their rows as text.
    ///
    /// With the command visible, a ``List`` offers **Copy**, which puts rows
    /// on the clipboard as the text they show, one after another. A row of
    /// several lines gives all of them.
    ///
    /// The Copy key (⌃C, or whatever ``EnvironmentValues/commandKey`` makes ⌘C)
    /// copies the selected rows while the list has the focus. Copy also ends
    /// the row's context menu, which a secondary click on a row opens, or ⇧F10
    /// on the cursor row. There it acts on the rows a selection menu would act
    /// on: the selection, when the row is in it, or else that row. On a row
    /// holding one picture, **Copy Image** follows it, for that picture. A
    /// row's own `contextMenu(menuItems:)` still opens in place of the list's.
    ///
    /// Section headers and footers are left out. An outline's row gives its
    /// label, without the triangle and indent before it.
    ///
    /// ```swift
    /// List(files, selection: $selection) { file in
    ///     Text(file.name)
    /// }
    /// .listCopyCommands(.visible)
    /// ```
    ///
    /// TUI-specific. SwiftUI's lists copy nothing unless an app adds
    /// ``View/copyable(_:)`` or `onCopyCommand(perform:)`, so a list offers
    /// this only when asked. A table has its own, `tableCopyCommands(_:)`,
    /// with a choice of forms.
    ///
    /// - Parameter visibility: A value of `visible` turns the command on, and
    ///   `hidden` or `automatic` leaves it off.
    /// - Returns: A view whose lists offer Copy as `visibility` says.
    nonisolated public func listCopyCommands(_ visibility: Visibility) -> some View {
        environment(\.listCopyCommands, visibility)
    }
}
