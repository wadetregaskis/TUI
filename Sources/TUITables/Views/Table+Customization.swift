//  🖥️ TUI — A Terminal UI framework for Swift
//  Table+Customization.swift
//
//  The `Table` initializers that bind the columns to a
//  `TableColumnCustomization`.
//
//  Created by Wade Tregaskis
//  License: MIT

// `SortComparator` is Foundation's.
import Foundation
import TUIFoundation

// MARK: - From a collection

extension Table {

    /// Makes a table with a row for each element of `data`.
    ///
    /// Its columns are shown as `columnCustomization` says.
    ///
    /// - Parameters:
    ///   - data: The rows' data; each element is one row.
    ///   - columnCustomization: Which columns show, how wide, and in what order.
    ///   - columns: The columns, each with its header and cells.
    public init<Data: RandomAccessCollection, Columns: TableColumnContent>(
        _ data: Data,
        columnCustomization: Binding<TableColumnCustomization<Value>>,
        @TableColumnBuilder<Value, Never> columns: () -> Columns
    ) where Data.Element == Value, Columns.TableRowValue == Value {
        self.init(
            rows: Array(data), columns: _TableColumnList(of: columns()).specs, single: nil,
            multi: nil, sortModel: nil, customization: columnCustomization)
    }

    /// Makes a table with a row for each element of `data`, at most one of
    /// which can be selected.
    ///
    /// Its columns are shown as `columnCustomization` says.
    ///
    /// - Parameters:
    ///   - data: The rows' data; each element is one row.
    ///   - selection: A binding to the selected row's ID (`nil`: none).
    ///   - columnCustomization: Which columns show, how wide, and in what order.
    ///   - columns: The columns, each with its header and cells.
    public init<Data: RandomAccessCollection, Columns: TableColumnContent>(
        _ data: Data, selection: Binding<Value.ID?>,
        columnCustomization: Binding<TableColumnCustomization<Value>>,
        @TableColumnBuilder<Value, Never> columns: () -> Columns
    ) where Data.Element == Value, Columns.TableRowValue == Value {
        self.init(
            rows: Array(data), columns: _TableColumnList(of: columns()).specs, single: selection,
            multi: nil, sortModel: nil, customization: columnCustomization)
    }

    /// Makes a table with a row for each element of `data`, any number of
    /// which can be selected.
    ///
    /// Its columns are shown as `columnCustomization` says.
    ///
    /// - Parameters:
    ///   - data: The rows' data; each element is one row.
    ///   - selection: A binding to the set of selected row IDs.
    ///   - columnCustomization: Which columns show, how wide, and in what order.
    ///   - columns: The columns, each with its header and cells.
    public init<Data: RandomAccessCollection, Columns: TableColumnContent>(
        _ data: Data, selection: Binding<Set<Value.ID>>,
        columnCustomization: Binding<TableColumnCustomization<Value>>,
        @TableColumnBuilder<Value, Never> columns: () -> Columns
    ) where Data.Element == Value, Columns.TableRowValue == Value {
        self.init(
            rows: Array(data), columns: _TableColumnList(of: columns()).specs, single: nil,
            multi: selection, sortModel: nil, customization: columnCustomization)
    }

    /// Makes a sortable table with a row for each element of `data`.
    ///
    /// Its columns are shown as `columnCustomization` says.
    ///
    /// - Parameters:
    ///   - data: The rows' data; each element is one row.
    ///   - sortOrder: The sort order, most significant comparator first. The table
    ///     rewrites it when the reader sorts by a column.
    ///   - columnCustomization: Which columns show, how wide, and in what order.
    ///   - columns: The columns, each with its header and cells.
    public init<Data: RandomAccessCollection, Sort: SortComparator, Columns: TableColumnContent>(
        _ data: Data, sortOrder: Binding<[Sort]>,
        columnCustomization: Binding<TableColumnCustomization<Value>>,
        @TableColumnBuilder<Value, Sort> columns: () -> Columns
    ) where Data.Element == Value, Sort.Compared == Value, Columns.TableRowValue == Value {
        self.init(
            rows: Array(data), columns: _TableColumnList(of: columns()).specs, single: nil,
            multi: nil, sortModel: _TableSortModel(sortOrder), customization: columnCustomization)
    }

    /// Makes a sortable table with a row for each element of `data`, at most
    /// one of which can be selected.
    ///
    /// Its columns are shown as `columnCustomization` says.
    ///
    /// - Parameters:
    ///   - data: The rows' data; each element is one row.
    ///   - selection: A binding to the selected row's ID (`nil`: none).
    ///   - sortOrder: The sort order, most significant comparator first. The table
    ///     rewrites it when the reader sorts by a column.
    ///   - columnCustomization: Which columns show, how wide, and in what order.
    ///   - columns: The columns, each with its header and cells.
    public init<Data: RandomAccessCollection, Sort: SortComparator, Columns: TableColumnContent>(
        _ data: Data, selection: Binding<Value.ID?>, sortOrder: Binding<[Sort]>,
        columnCustomization: Binding<TableColumnCustomization<Value>>,
        @TableColumnBuilder<Value, Sort> columns: () -> Columns
    ) where Data.Element == Value, Sort.Compared == Value, Columns.TableRowValue == Value {
        self.init(
            rows: Array(data), columns: _TableColumnList(of: columns()).specs, single: selection,
            multi: nil, sortModel: _TableSortModel(sortOrder), customization: columnCustomization)
    }

    /// Makes a sortable table with a row for each element of `data`, any
    /// number of which can be selected.
    ///
    /// Its columns are shown as `columnCustomization` says.
    ///
    /// - Parameters:
    ///   - data: The rows' data; each element is one row.
    ///   - selection: A binding to the set of selected row IDs.
    ///   - sortOrder: The sort order, most significant comparator first. The table
    ///     rewrites it when the reader sorts by a column.
    ///   - columnCustomization: Which columns show, how wide, and in what order.
    ///   - columns: The columns, each with its header and cells.
    public init<Data: RandomAccessCollection, Sort: SortComparator, Columns: TableColumnContent>(
        _ data: Data, selection: Binding<Set<Value.ID>>, sortOrder: Binding<[Sort]>,
        columnCustomization: Binding<TableColumnCustomization<Value>>,
        @TableColumnBuilder<Value, Sort> columns: () -> Columns
    ) where Data.Element == Value, Sort.Compared == Value, Columns.TableRowValue == Value {
        self.init(
            rows: Array(data), columns: _TableColumnList(of: columns()).specs, single: nil,
            multi: selection, sortModel: _TableSortModel(sortOrder), customization: columnCustomization)
    }
}

// MARK: - From a row builder

extension Table {

    /// Makes a table from a row builder's rows.
    ///
    /// Its columns are shown as `columnCustomization` says.
    ///
    /// - Parameters:
    ///   - valueType: The type each row stands for, such as `Person.self`.
    ///   - columnCustomization: Which columns show, how wide, and in what order.
    ///   - columns: The columns, each with its header and cells.
    ///   - rows: The rows, top to bottom.
    public init<Columns: TableColumnContent, Rows: TableRowContent>(
        of valueType: Value.Type,
        columnCustomization: Binding<TableColumnCustomization<Value>>,
        @TableColumnBuilder<Value, Never> columns: () -> Columns,
        @TableRowBuilder<Value> rows: () -> Rows
    ) where Columns.TableRowValue == Value, Rows.TableRowValue == Value {
        self.init(
            rowList: _TableRowList(of: rows()), columns: _TableColumnList(of: columns()).specs,
            single: nil, multi: nil, sortModel: nil,
            customization: columnCustomization)
    }

    /// Makes a table from a row builder's rows, at most one of which can be
    /// selected.
    ///
    /// Its columns are shown as `columnCustomization` says.
    ///
    /// - Parameters:
    ///   - valueType: The type each row stands for, such as `Person.self`.
    ///   - selection: A binding to the selected row's ID (`nil`: none).
    ///   - columnCustomization: Which columns show, how wide, and in what order.
    ///   - columns: The columns, each with its header and cells.
    ///   - rows: The rows, top to bottom.
    public init<Columns: TableColumnContent, Rows: TableRowContent>(
        of valueType: Value.Type, selection: Binding<Value.ID?>,
        columnCustomization: Binding<TableColumnCustomization<Value>>,
        @TableColumnBuilder<Value, Never> columns: () -> Columns,
        @TableRowBuilder<Value> rows: () -> Rows
    ) where Columns.TableRowValue == Value, Rows.TableRowValue == Value {
        self.init(
            rowList: _TableRowList(of: rows()), columns: _TableColumnList(of: columns()).specs,
            single: selection, multi: nil, sortModel: nil,
            customization: columnCustomization)
    }

    /// Makes a table from a row builder's rows, any number of which can be
    /// selected.
    ///
    /// Its columns are shown as `columnCustomization` says.
    ///
    /// - Parameters:
    ///   - valueType: The type each row stands for, such as `Person.self`.
    ///   - selection: A binding to the set of selected row IDs.
    ///   - columnCustomization: Which columns show, how wide, and in what order.
    ///   - columns: The columns, each with its header and cells.
    ///   - rows: The rows, top to bottom.
    public init<Columns: TableColumnContent, Rows: TableRowContent>(
        of valueType: Value.Type, selection: Binding<Set<Value.ID>>,
        columnCustomization: Binding<TableColumnCustomization<Value>>,
        @TableColumnBuilder<Value, Never> columns: () -> Columns,
        @TableRowBuilder<Value> rows: () -> Rows
    ) where Columns.TableRowValue == Value, Rows.TableRowValue == Value {
        self.init(
            rowList: _TableRowList(of: rows()), columns: _TableColumnList(of: columns()).specs,
            single: nil, multi: selection, sortModel: nil,
            customization: columnCustomization)
    }

    /// Makes a sortable table from a row builder's rows.
    ///
    /// Its columns are shown as `columnCustomization` says.
    ///
    /// - Parameters:
    ///   - valueType: The type each row stands for, such as `Person.self`.
    ///   - sortOrder: The sort order, most significant comparator first. The table
    ///     rewrites it when the reader sorts by a column.
    ///   - columnCustomization: Which columns show, how wide, and in what order.
    ///   - columns: The columns, each with its header and cells.
    ///   - rows: The rows, top to bottom.
    public init<Sort: SortComparator, Columns: TableColumnContent, Rows: TableRowContent>(
        of valueType: Value.Type = Value.self, sortOrder: Binding<[Sort]>,
        columnCustomization: Binding<TableColumnCustomization<Value>>,
        @TableColumnBuilder<Value, Sort> columns: () -> Columns,
        @TableRowBuilder<Value> rows: () -> Rows
    ) where Sort.Compared == Value, Columns.TableRowValue == Value, Rows.TableRowValue == Value {
        self.init(
            rowList: _TableRowList(of: rows()), columns: _TableColumnList(of: columns()).specs,
            single: nil, multi: nil, sortModel: _TableSortModel(sortOrder),
            customization: columnCustomization)
    }

    /// Makes a sortable table from a row builder's rows, at most one of which
    /// can be selected.
    ///
    /// Its columns are shown as `columnCustomization` says.
    ///
    /// - Parameters:
    ///   - valueType: The type each row stands for, such as `Person.self`.
    ///   - selection: A binding to the selected row's ID (`nil`: none).
    ///   - sortOrder: The sort order, most significant comparator first. The table
    ///     rewrites it when the reader sorts by a column.
    ///   - columnCustomization: Which columns show, how wide, and in what order.
    ///   - columns: The columns, each with its header and cells.
    ///   - rows: The rows, top to bottom.
    public init<Sort: SortComparator, Columns: TableColumnContent, Rows: TableRowContent>(
        of valueType: Value.Type = Value.self, selection: Binding<Value.ID?>, sortOrder: Binding<[Sort]>,
        columnCustomization: Binding<TableColumnCustomization<Value>>,
        @TableColumnBuilder<Value, Sort> columns: () -> Columns,
        @TableRowBuilder<Value> rows: () -> Rows
    ) where Sort.Compared == Value, Columns.TableRowValue == Value, Rows.TableRowValue == Value {
        self.init(
            rowList: _TableRowList(of: rows()), columns: _TableColumnList(of: columns()).specs,
            single: selection, multi: nil, sortModel: _TableSortModel(sortOrder),
            customization: columnCustomization)
    }

    /// Makes a sortable table from a row builder's rows, any number of which
    /// can be selected.
    ///
    /// Its columns are shown as `columnCustomization` says.
    ///
    /// - Parameters:
    ///   - valueType: The type each row stands for, such as `Person.self`.
    ///   - selection: A binding to the set of selected row IDs.
    ///   - sortOrder: The sort order, most significant comparator first. The table
    ///     rewrites it when the reader sorts by a column.
    ///   - columnCustomization: Which columns show, how wide, and in what order.
    ///   - columns: The columns, each with its header and cells.
    ///   - rows: The rows, top to bottom.
    public init<Sort: SortComparator, Columns: TableColumnContent, Rows: TableRowContent>(
        of valueType: Value.Type = Value.self, selection: Binding<Set<Value.ID>>, sortOrder: Binding<[Sort]>,
        columnCustomization: Binding<TableColumnCustomization<Value>>,
        @TableColumnBuilder<Value, Sort> columns: () -> Columns,
        @TableRowBuilder<Value> rows: () -> Rows
    ) where Sort.Compared == Value, Columns.TableRowValue == Value, Rows.TableRowValue == Value {
        self.init(
            rowList: _TableRowList(of: rows()), columns: _TableColumnList(of: columns()).specs,
            single: nil, multi: selection, sortModel: _TableSortModel(sortOrder),
            customization: columnCustomization)
    }
}
