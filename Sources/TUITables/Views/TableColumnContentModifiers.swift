//  🖥️ TUI — A Terminal UI framework for Swift
//  TableColumnContentModifiers.swift
//
//  The modifiers every kind of column content takes — one column, a group, a
//  column loop — and the content they produce.
//
//  Created by Wade Tregaskis
//  License: MIT

// `SortComparator` is Foundation's.
import Foundation
import TUIFoundation

// MARK: - Modified columns

/// Column content whose every column has had something said about it.
///
/// A column modifier applies to all the columns of the content it modifies,
/// and the one nearest a column wins: `Group { a.alignment(.center); b }
/// .alignment(.trailing)` centres `a` and right-aligns `b`. So each modifier
/// states an attribute only where nothing inside has stated it already.
nonisolated struct _ModifiedTableColumnContent<Base: TableColumnContent>: TableColumnContent {
    typealias TableRowValue = Base.TableRowValue
    typealias TableColumnSortComparator = Base.TableColumnSortComparator
    typealias TableColumnBody = Never

    /// The content modified.
    let base: Base

    /// States the attribute on one of the content's columns.
    let modify: (inout _TableColumnSpec<Base.TableRowValue>) -> Void

    /// Never called: modified content hands its columns to the table directly.
    @MainActor var tableColumnBody: Never { fatalError("_ModifiedTableColumnContent renders its columns directly") }
}

@MainActor extension _ModifiedTableColumnContent {
    static func _appendColumns(_ content: Self, to columns: inout _TableColumnList<Base.TableRowValue>) {
        let start = columns.specs.endIndex
        appendTableColumns(content.base, to: &columns)
        for index in start..<columns.specs.endIndex {
            content.modify(&columns.specs[index])
        }
    }
}

// MARK: - Alignment

extension TableColumnContent {
    /// Sets where the column's header and its cells sit across its width.
    ///
    /// Applied to several columns — a `Group`, a ``TableColumnForEach`` — it
    /// aligns each of them that does not say otherwise itself.
    ///
    /// - Parameter alignment: Where the header and cells sit.
    public func alignment(
        _ alignment: TableColumnAlignment
    ) -> some TableColumnContent<TableRowValue, TableColumnSortComparator> {
        _ModifiedTableColumnContent(base: self) { column in
            guard !column.alignmentIsStated else { return }
            column.alignment = alignment.horizontal
            column.alignmentIsStated = true
        }
    }
}

// MARK: - Customization

extension TableColumnContent {
    /// Names the column, so that a ``TableColumnCustomization`` can record
    /// what the user does to it.
    ///
    /// The user can move or hide only a column that has one, and only in a
    /// table bound to a `TableColumnCustomization`. Saved customisations are
    /// keyed by it, so keep it the same from one version of your app to the
    /// next.
    ///
    /// - Parameter id: A name for the column that never changes.
    public func customizationID(
        _ id: String
    ) -> some TableColumnContent<TableRowValue, TableColumnSortComparator> {
        _ModifiedTableColumnContent(base: self) { column in
            if column.customizationID == nil { column.customizationID = id }
        }
    }

    /// Sets whether the column shows until the user says otherwise.
    ///
    /// A `.hidden` column is not shown unless the table is also bound to a
    /// ``TableColumnCustomization`` that makes it visible — measured in
    /// SwiftUI, it is hidden whether or not the table has such a binding.
    ///
    /// - Parameter visibility: Whether the columns show to begin with.
    public func defaultVisibility(
        _ visibility: Visibility
    ) -> some TableColumnContent<TableRowValue, TableColumnSortComparator> {
        _ModifiedTableColumnContent(base: self) { column in
            if column.defaultVisibility == nil { column.defaultVisibility = visibility }
        }
    }

    /// Stops the user customising the column in the ways given.
    ///
    /// A table lets the user resize its columns — dragging the gap after a
    /// header, Ctrl-K's `-` and `+` — bound to a ``TableColumnCustomization``
    /// or not, and a table bound to one lets them reorder and hide the columns
    /// with an identifier too — dragging a header, the header's menu, Ctrl-K's
    /// `<` and `>`. This takes away the behaviours given: `.reorder` stops the
    /// column moving and other columns moving past it by a drag over it,
    /// `.resize` leaves it no gap to drag and no `-`/`+`, bound or not, and
    /// `.visibility` disables its row in the column menu. It never stops the
    /// app changing a customisation itself, in SwiftUI or here.
    ///
    /// - Parameter behavior: What the user may no longer do to the column, or
    ///   `.all` for all of it.
    public func disabledCustomizationBehavior(
        _ behavior: TableColumnCustomizationBehavior
    ) -> some TableColumnContent<TableRowValue, TableColumnSortComparator> {
        _ModifiedTableColumnContent(base: self) { column in
            if column.disabledCustomizationBehavior == nil {
                column.disabledCustomizationBehavior = behavior
            }
        }
    }
}

// MARK: - Compact priority

extension TableColumnContent {
    // Owner ruling COMPACT-TABLE-1 (Q8 (b)), 2026-12-09: a compact table keeps
    // its header and as many columns as fit, the sort column first and then by
    // an app's priority. TUI's own: SwiftUI's compact table shows its first
    // column alone, so it has no priority to set. A distinct name, so it
    // shadows nothing: `View.layoutPriority(_:)` is a view's.
    /// Sets how readily a table keeps the column in a horizontally compact
    /// size class, where it has no room for all of its columns.
    ///
    /// A compact table always keeps its first column, and its header. Beside
    /// them it keeps as many columns as fit: first the column the rows are
    /// sorted by, then the columns of the highest priority, and among equal
    /// priorities the earlier ones. Every column's priority is 0 unless you
    /// set it, so a table that sets none keeps its columns from the left.
    ///
    /// ```swift
    /// Table(planets) {
    ///     TableColumn("Name", value: \.name)
    ///     TableColumn("Type", value: \.type)
    ///     TableColumn("Moons", value: \.moonCount)
    ///         .compactPriority(1)  // kept before Type
    /// }
    /// ```
    ///
    /// The kept columns stay in their order. In a regular size class, and in
    /// a compact one wide enough for every column, the priority does nothing.
    ///
    /// Applied to several columns — a `Group`, a ``TableColumnForEach`` — it
    /// sets the priority of each of them that does not set its own.
    ///
    /// - Parameter priority: How readily the column is kept: the higher, the
    ///   sooner.
    public func compactPriority(
        _ priority: Double
    ) -> some TableColumnContent<TableRowValue, TableColumnSortComparator> {
        _ModifiedTableColumnContent(base: self) { column in
            if column.compactPriority == nil { column.compactPriority = priority }
        }
    }
}

// MARK: - Help

extension TableColumnContent {
    // TUI's own (am 14): SwiftUI's column title is a `Text`, which can't take
    // a `help(_:)` there, and SwiftUI's column content has none. Named and
    // overloaded as `View.help(_:)`, on another protocol, so it shadows
    // nothing.
    /// Adds help text to the column's title, shown as a tooltip.
    ///
    /// The text appears when the pointer rests on the column's title in the
    /// header, or when the keyboard has picked the column (as the column
    /// keys do, to move or resize it) and the reader presses the help key
    /// (`?` by default), as for a view's `help(_:)`.
    ///
    /// ```swift
    /// Table(processes) {
    ///     TableColumn("CPU %", value: \.cpu)
    ///         .help("Its share of one core over the last sample")
    /// }
    /// ```
    ///
    /// Applied to several columns — a `Group`, a ``TableColumnForEach`` — it
    /// gives the help to each of them that has none of its own.
    ///
    /// - Parameter text: The help text.
    public func help(_ text: Text) -> some TableColumnContent<TableRowValue, TableColumnSortComparator> {
        withHelp(_LocalizedPlainText(text.content, source: text.localization))
    }

    /// Adds help text to the column's title, read from a localised string
    /// key, shown as a tooltip. See ``help(_:)-(Text)``.
    ///
    /// - Parameter textKey: The key of the help text.
    public func help(
        _ textKey: LocalizedStringKey
    ) -> some TableColumnContent<TableRowValue, TableColumnSortComparator> {
        withHelp(_LocalizedPlainText(textKey))
    }

    /// Adds help text to the column's title, as it is written, shown as a
    /// tooltip. See ``help(_:)-(Text)``.
    ///
    /// - Parameter text: The help text.
    @_disfavoredOverload
    public func help<S: StringProtocol>(
        _ text: S
    ) -> some TableColumnContent<TableRowValue, TableColumnSortComparator> {
        withHelp(_LocalizedPlainText(String(text)))
    }

    private func withHelp(
        _ help: _LocalizedPlainText
    ) -> some TableColumnContent<TableRowValue, TableColumnSortComparator> {
        _ModifiedTableColumnContent(base: self) { column in
            if column.help == nil { column.help = help }
        }
    }
}

// MARK: - Type select

extension TableColumnContent {
    // Owner ruling TABLE-ANYCOL (b), 2026-12-01: type select finds a row by
    // any of its cells, row by row.
    /// Takes the column's cells out of type select: a row is found by its
    /// other columns' cells alone, where otherwise any of its cells finds it,
    /// row by row. What a file panel's Size, Date Modified and Kind columns
    /// say, so that typing finds an item by its name alone, as a macOS
    /// panel's does.
    ///
    /// TUI's own, and not public: an app takes one cell out with
    /// `.typeSelectEquivalent("")` on its view, as in SwiftUI. Here because the
    /// panel's cells are `Text`s, which a column draws as strings and a
    /// modifier on the cell would make views.
    package func typeSelectSkipsCells() -> some TableColumnContent<TableRowValue, TableColumnSortComparator> {
        _ModifiedTableColumnContent(base: self) { column in column.answersTypeSelect = false }
    }
}
