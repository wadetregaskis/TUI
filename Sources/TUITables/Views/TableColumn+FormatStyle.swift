//  🖥️ TUI — A Terminal UI framework for Swift
//  TableColumn+FormatStyle.swift
//
//  Columns that format a key-path property with a `FormatStyle` without a
//  content closure, keeping the row-level memo sound because both the key path
//  and the `FormatStyle` value are pure inputs compared in `TableRowFrameKey`.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFoundation

// Decision TABLE-CLOSURE-COLUMN (b): key path + FormatStyle TableColumn initialisers.

// MARK: - Unsortable formatted key-path columns

extension TableColumn where Sort == Never, Label == Text {
    /// Creates an unsortable column that formats a property with `format`.
    ///
    /// Because the column is specified by a key path and an equatable
    /// `FormatStyle` rather than an arbitrary closure, unchanged rows remain
    /// eligible for row-level memoisation across frames.
    ///
    /// - Parameters:
    ///   - titleKey: The column's localized title key.
    ///   - value: The key path to the property each cell formats and shows.
    ///   - format: A format style that converts the property into a `String`.
    public init<F: FormatStyle>(
        _ titleKey: LocalizedStringKey,
        value: KeyPath<RowValue, F.FormatInput>,
        format: F
    ) where Content == Text, F.FormatOutput == String {
        let resolved = titleKey.resolvedLocalizedTitle
        self.init(resolved.plain, value: value, format: format)
        liveTitle = titleKey.liveWords
        styledTitle = resolved.styled
        titleSource = resolved.source
    }

    /// Creates an unsortable column that formats a property with `format`,
    /// with a title displayed as written.
    ///
    /// - Parameters:
    ///   - title: The column's title.
    ///   - value: The key path to the property each cell formats and shows.
    ///   - format: A format style that converts the property into a `String`.
    @_disfavoredOverload
    public init<S: StringProtocol, F: FormatStyle>(
        _ title: S,
        value: KeyPath<RowValue, F.FormatInput>,
        format: F
    ) where Content == Text, F.FormatOutput == String {
        self.init(
            title: String(title),
            cell: .string { format.format($0[keyPath: value]) },
            namesAProperty: true,
            valueKeyPath: value,
            cellFormat: AnyHashable(format),
            sortComparator: nil)
    }

    /// Creates an unsortable column that formats a property with `format`,
    /// with a text label.
    ///
    /// - Parameters:
    ///   - text: The column's label.
    ///   - value: The key path to the property each cell formats and shows.
    ///   - format: A format style that converts the property into a `String`.
    public init<F: FormatStyle>(
        _ text: Text,
        value: KeyPath<RowValue, F.FormatInput>,
        format: F
    ) where Content == Text, F.FormatOutput == String {
        self.init(text.content, value: value, format: format)
        liveTitle = text.liveWords
        titleSource = text.localization
    }
}

// MARK: - Sortable formatted key-path columns

extension TableColumn where Sort == KeyPathComparator<RowValue>, Label == Text {
    /// Creates a sortable column that sorts by a `Comparable` property and
    /// formats each value with `format`.
    ///
    /// ```swift
    /// Table(files, selection: $selected, sortOrder: $sortOrder) {
    ///     TableColumn("Name", value: \.name)
    ///     TableColumn("Size", value: \.byteCount, format: .byteCount(style: .file))
    ///         .alignment(.numeric)
    /// }
    /// ```
    ///
    /// - Parameters:
    ///   - titleKey: The column's localized title key.
    ///   - value: The path to the property the column displays and sorts by.
    ///   - format: A format style that converts the property into a `String`.
    public init<F: FormatStyle>(
        _ titleKey: LocalizedStringKey,
        value: KeyPath<RowValue, F.FormatInput>,
        format: F
    ) where Content == Text, F.FormatInput: Comparable, F.FormatOutput == String {
        let resolved = titleKey.resolvedLocalizedTitle
        self.init(resolved.plain, value: value, format: format)
        liveTitle = titleKey.liveWords
        styledTitle = resolved.styled
        titleSource = resolved.source
    }

    /// Creates a sortable column that sorts by a `Comparable` property and
    /// formats each value with `format`, with a title displayed as written.
    ///
    /// - Parameters:
    ///   - title: The column's title.
    ///   - value: The path to the property the column displays and sorts by.
    ///   - format: A format style that converts the property into a `String`.
    @_disfavoredOverload
    public init<S: StringProtocol, F: FormatStyle>(
        _ title: S,
        value: KeyPath<RowValue, F.FormatInput>,
        format: F
    ) where Content == Text, F.FormatInput: Comparable, F.FormatOutput == String {
        self.init(
            title: String(title),
            cell: .string { format.format($0[keyPath: value]) },
            namesAProperty: true,
            valueKeyPath: value,
            cellFormat: AnyHashable(format),
            sortComparator: Self.standardOrder(value))
    }

    /// Creates a sortable column that sorts by a `Comparable` property and
    /// formats each value with `format`, with a text label.
    ///
    /// - Parameters:
    ///   - text: The column's label.
    ///   - value: The path to the property the column displays and sorts by.
    ///   - format: A format style that converts the property into a `String`.
    public init<F: FormatStyle>(
        _ text: Text,
        value: KeyPath<RowValue, F.FormatInput>,
        format: F
    ) where Content == Text, F.FormatInput: Comparable, F.FormatOutput == String {
        self.init(text.content, value: value, format: format)
        liveTitle = text.liveWords
        titleSource = text.localization
    }

    /// Creates a sortable column that sorts by a property using `comparator`
    /// and formats each value with `format`.
    ///
    /// - Parameters:
    ///   - titleKey: The column's localized title key.
    ///   - value: The path to the property the column displays and sorts by.
    ///   - format: A format style that converts the property into a `String`.
    ///   - comparator: The comparator the property's values are ordered by.
    public init<F: FormatStyle, C: SortComparator>(
        _ titleKey: LocalizedStringKey,
        value: KeyPath<RowValue, F.FormatInput>,
        format: F,
        comparator: C
    ) where Content == Text, F.FormatInput == C.Compared, F.FormatOutput == String {
        let resolved = titleKey.resolvedLocalizedTitle
        self.init(resolved.plain, value: value, format: format, comparator: comparator)
        liveTitle = titleKey.liveWords
        styledTitle = resolved.styled
        titleSource = resolved.source
    }

    /// Creates a sortable column that sorts by a property using `comparator`
    /// and formats each value with `format`, with a title displayed as written.
    ///
    /// - Parameters:
    ///   - title: The column's title.
    ///   - value: The path to the property the column displays and sorts by.
    ///   - format: A format style that converts the property into a `String`.
    ///   - comparator: The comparator the property's values are ordered by.
    @_disfavoredOverload
    public init<S: StringProtocol, F: FormatStyle, C: SortComparator>(
        _ title: S,
        value: KeyPath<RowValue, F.FormatInput>,
        format: F,
        comparator: C
    ) where Content == Text, F.FormatInput == C.Compared, F.FormatOutput == String {
        self.init(
            title: String(title),
            cell: .string { format.format($0[keyPath: value]) },
            namesAProperty: true,
            valueKeyPath: value,
            cellFormat: AnyHashable(format),
            sortComparator: KeyPathComparator(Self.sendable(value), comparator: comparator))
    }

    /// Creates a sortable column that sorts by a property using `comparator`
    /// and formats each value with `format`, with a text label.
    ///
    /// - Parameters:
    ///   - text: The column's label.
    ///   - value: The path to the property the column displays and sorts by.
    ///   - format: A format style that converts the property into a `String`.
    ///   - comparator: The comparator the property's values are ordered by.
    public init<F: FormatStyle, C: SortComparator>(
        _ text: Text,
        value: KeyPath<RowValue, F.FormatInput>,
        format: F,
        comparator: C
    ) where Content == Text, F.FormatInput == C.Compared, F.FormatOutput == String {
        self.init(text.content, value: value, format: format, comparator: comparator)
        liveTitle = text.liveWords
        titleSource = text.localization
    }
}
