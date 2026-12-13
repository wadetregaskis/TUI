//  🖥️ TUI — A Terminal UI framework for Swift
//  TableColumnForEach.swift
//
//  Created by Wade Tregaskis
//  License: MIT

// `SortComparator` is Foundation's.
import Foundation
import TUIFoundation

// MARK: - TableColumnForEach

/// Columns built from a collection, with one or more for each element.
///
/// Use it when the columns themselves depend on your data, such as a column
/// for each channel of a recording. The elements must be `Identifiable`, or
/// you name the property that identifies them with `id:`.
///
/// ```swift
/// Table(track.samples) {
///     TableColumn("Timestamp") { sample in
///         Text(sample.timestamp, format: .number)
///     }
///     TableColumnForEach(track.channels) { channel in
///         TableColumn(channel.name) { sample in
///             Text(sample.level(channel: channel.id), format: .number)
///         }
///     }
/// }
/// ```
///
/// This is how a column list is computed from data: a column builder has no
/// `for` loop, in SwiftUI or here.
public struct TableColumnForEach<
    Data: RandomAccessCollection, ID: Hashable, RowValue: Identifiable, Sort: SortComparator,
    Content: TableColumnContent
>: TableColumnContent
where RowValue == Content.TableRowValue, Sort == Content.TableColumnSortComparator {
    public typealias TableRowValue = RowValue
    public typealias TableColumnSortComparator = Sort
    public typealias TableColumnBody = Never

    /// The elements the columns are built from.
    public var data: Data

    /// Builds an element's columns.
    public var content: (Data.Element) -> Content

    /// The identity of each element: the columns an element builds are that
    /// element's for as long as its identity is.
    let elementID: (Data.Element) -> ID

    /// Builds columns for each element of `data`, keeping each element's
    /// columns tied to its `id`.
    ///
    /// - Parameters:
    ///   - data: The elements to build columns for.
    ///   - content: Builds an element's columns.
    public init(
        _ data: Data,
        @TableColumnBuilder<RowValue, Sort> content: @escaping (Data.Element) -> Content
    ) where ID == Data.Element.ID, Data.Element: Identifiable {
        self.data = data
        self.content = content
        self.elementID = { $0.id }
    }

    /// Builds columns for each element of `data`, keeping each element's
    /// columns tied to the property `id` names.
    ///
    /// - Parameters:
    ///   - data: The elements to build columns for.
    ///   - id: The key path to the property that identifies each element.
    ///   - content: Builds an element's columns.
    public init(
        _ data: Data, id: KeyPath<Data.Element, ID>,
        @TableColumnBuilder<RowValue, Sort> content: @escaping (Data.Element) -> Content
    ) {
        self.data = data
        self.content = content
        self.elementID = { $0[keyPath: id] }
    }

    /// Builds columns for each integer in a range, each integer identifying
    /// its own columns.
    ///
    /// - Parameters:
    ///   - data: The integers to build columns for.
    ///   - content: Builds an integer's columns.
    public init(
        _ data: Range<Int>,
        @TableColumnBuilder<RowValue, Sort> content: @escaping (Int) -> Content
    ) where Data == Range<Int>, ID == Int {
        self.data = data
        self.content = content
        self.elementID = { $0 }
    }

    /// Never called: a column loop hands its columns to the table directly.
    public var tableColumnBody: Never { fatalError("TableColumnForEach renders its columns directly") }
}

extension TableColumnForEach {
    /// Appends the columns built for each element, in order.
    public static func _appendColumns(_ content: Self, to columns: inout _TableColumnList<RowValue>) {
        for element in content.data {
            appendTableColumns(content.content(element), to: &columns, at: "/\(content.elementID(element))")
        }
    }
}
