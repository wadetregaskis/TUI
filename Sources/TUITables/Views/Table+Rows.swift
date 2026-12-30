//  🖥️ TUI — A Terminal UI framework for Swift
//  Table+Rows.swift
//
//  The `Table` initializers that take their rows from a row builder rather
//  than a collection.
//
//  Created by Wade Tregaskis
//  License: MIT

// `SortComparator` is Foundation's.
import Foundation
import TUIFoundation

// MARK: - Initializers with rows

extension Table {
    /// Makes a table whose rows come from a row builder, each standing for a
    /// value of `valueType`.
    ///
    /// ```swift
    /// Table(of: Person.self) {
    ///     TableColumn("Name", value: \.name)
    /// } rows: {
    ///     TableRow(Person(name: "Juan"))
    ///     ForEach(people) { TableRow($0) }
    /// }
    /// ```
    ///
    /// The rows are flattened when the table is built, in the order the
    /// `rows` closure gives them.
    ///
    /// - Parameters:
    ///   - valueType: The type each row stands for, such as `Person.self`.
    ///   - columns: The columns, each with its header and cells.
    ///   - rows: The rows, top to bottom.
    public init<Columns: TableColumnContent, Rows: TableRowContent>(
        of valueType: Value.Type,
        @TableColumnBuilder<Value, Never> columns: () -> Columns,
        @TableRowBuilder<Value> rows: () -> Rows
    ) where Columns.TableRowValue == Value, Rows.TableRowValue == Value {
        self.init(
            rowList: _TableRowList(of: rows()), columns: _TableColumnList(of: columns()).specs,
            single: nil, multi: nil, sortModel: nil)
    }

    /// Makes a table from a row builder's rows, at most one of which can be
    /// selected.
    ///
    /// - Parameters:
    ///   - valueType: The type each row stands for, such as `Person.self`.
    ///   - selection: A binding to the selected row's ID (`nil`: none).
    ///   - columns: The columns, each with its header and cells.
    ///   - rows: The rows, top to bottom.
    public init<Columns: TableColumnContent, Rows: TableRowContent>(
        of valueType: Value.Type, selection: Binding<Value.ID?>,
        @TableColumnBuilder<Value, Never> columns: () -> Columns,
        @TableRowBuilder<Value> rows: () -> Rows
    ) where Columns.TableRowValue == Value, Rows.TableRowValue == Value {
        self.init(
            rowList: _TableRowList(of: rows()), columns: _TableColumnList(of: columns()).specs,
            single: selection, multi: nil, sortModel: nil)
    }

    /// Makes a table from a row builder's rows, any number of which can be
    /// selected.
    ///
    /// - Parameters:
    ///   - valueType: The type each row stands for, such as `Person.self`.
    ///   - selection: A binding to the set of selected row IDs.
    ///   - columns: The columns, each with its header and cells.
    ///   - rows: The rows, top to bottom.
    public init<Columns: TableColumnContent, Rows: TableRowContent>(
        of valueType: Value.Type, selection: Binding<Set<Value.ID>>,
        @TableColumnBuilder<Value, Never> columns: () -> Columns,
        @TableRowBuilder<Value> rows: () -> Rows
    ) where Columns.TableRowValue == Value, Rows.TableRowValue == Value {
        self.init(
            rowList: _TableRowList(of: rows()), columns: _TableColumnList(of: columns()).specs,
            single: nil, multi: selection, sortModel: nil)
    }

    /// Makes a sortable table from a row builder's rows.
    ///
    /// - Parameters:
    ///   - valueType: The type each row stands for, such as `Person.self`.
    ///   - sortOrder: The sort order, most significant comparator first. The table
    ///     rewrites it when the reader sorts by a column.
    ///   - columns: The columns, each with its header and cells.
    ///   - rows: The rows, top to bottom.
    public init<Sort: SortComparator, Columns: TableColumnContent, Rows: TableRowContent>(
        of valueType: Value.Type, sortOrder: Binding<[Sort]>,
        @TableColumnBuilder<Value, Sort> columns: () -> Columns,
        @TableRowBuilder<Value> rows: () -> Rows
    ) where Sort.Compared == Value, Columns.TableRowValue == Value, Rows.TableRowValue == Value {
        self.init(
            rowList: _TableRowList(of: rows()), columns: _TableColumnList(of: columns()).specs,
            single: nil, multi: nil, sortModel: _TableSortModel(sortOrder))
    }

    /// Makes a sortable table from a row builder's rows, at most one of which
    /// can be selected.
    ///
    /// - Parameters:
    ///   - valueType: The type each row stands for, such as `Person.self`.
    ///   - selection: A binding to the selected row's ID (`nil`: none).
    ///   - sortOrder: The sort order, most significant comparator first. The table
    ///     rewrites it when the reader sorts by a column.
    ///   - columns: The columns, each with its header and cells.
    ///   - rows: The rows, top to bottom.
    public init<Sort: SortComparator, Columns: TableColumnContent, Rows: TableRowContent>(
        of valueType: Value.Type, selection: Binding<Value.ID?>, sortOrder: Binding<[Sort]>,
        @TableColumnBuilder<Value, Sort> columns: () -> Columns,
        @TableRowBuilder<Value> rows: () -> Rows
    ) where Sort.Compared == Value, Columns.TableRowValue == Value, Rows.TableRowValue == Value {
        self.init(
            rowList: _TableRowList(of: rows()), columns: _TableColumnList(of: columns()).specs,
            single: selection, multi: nil, sortModel: _TableSortModel(sortOrder))
    }

    /// Makes a sortable table from a row builder's rows, any number of which
    /// can be selected.
    ///
    /// - Parameters:
    ///   - valueType: The type each row stands for, such as `Person.self`.
    ///   - selection: A binding to the set of selected row IDs.
    ///   - sortOrder: The sort order, most significant comparator first. The table
    ///     rewrites it when the reader sorts by a column.
    ///   - columns: The columns, each with its header and cells.
    ///   - rows: The rows, top to bottom.
    public init<Sort: SortComparator, Columns: TableColumnContent, Rows: TableRowContent>(
        of valueType: Value.Type, selection: Binding<Set<Value.ID>>, sortOrder: Binding<[Sort]>,
        @TableColumnBuilder<Value, Sort> columns: () -> Columns,
        @TableRowBuilder<Value> rows: () -> Rows
    ) where Sort.Compared == Value, Columns.TableRowValue == Value, Rows.TableRowValue == Value {
        self.init(
            rowList: _TableRowList(of: rows()), columns: _TableColumnList(of: columns()).specs,
            single: nil, multi: selection, sortModel: _TableSortModel(sortOrder))
    }

    /// Makes a sortable table from a row builder's rows, working out the
    /// rows' type from the columns and rows.
    ///
    /// - Parameters:
    ///   - sortOrder: The sort order, most significant comparator first. The table
    ///     rewrites it when the reader sorts by a column.
    ///   - columns: The columns, each with its header and cells.
    ///   - rows: The rows, top to bottom.
    public init<Sort: SortComparator, Columns: TableColumnContent, Rows: TableRowContent>(
        sortOrder: Binding<[Sort]>,
        @TableColumnBuilder<Value, Sort> columns: () -> Columns,
        @TableRowBuilder<Value> rows: () -> Rows
    ) where Sort.Compared == Value, Columns.TableRowValue == Value, Rows.TableRowValue == Value {
        self.init(of: Value.self, sortOrder: sortOrder, columns: columns, rows: rows)
    }

    /// Makes a sortable table from a row builder's rows, at most one of which
    /// can be selected, working out the rows' type from the columns and rows.
    ///
    /// - Parameters:
    ///   - selection: A binding to the selected row's ID (`nil`: none).
    ///   - sortOrder: The sort order, most significant comparator first. The table
    ///     rewrites it when the reader sorts by a column.
    ///   - columns: The columns, each with its header and cells.
    ///   - rows: The rows, top to bottom.
    public init<Sort: SortComparator, Columns: TableColumnContent, Rows: TableRowContent>(
        selection: Binding<Value.ID?>, sortOrder: Binding<[Sort]>,
        @TableColumnBuilder<Value, Sort> columns: () -> Columns,
        @TableRowBuilder<Value> rows: () -> Rows
    ) where Sort.Compared == Value, Columns.TableRowValue == Value, Rows.TableRowValue == Value {
        self.init(
            of: Value.self, selection: selection, sortOrder: sortOrder, columns: columns, rows: rows)
    }

    /// Makes a sortable table from a row builder's rows, any number of which
    /// can be selected, working out the rows' type from the columns and rows.
    ///
    /// - Parameters:
    ///   - selection: A binding to the set of selected row IDs.
    ///   - sortOrder: The sort order, most significant comparator first. The table
    ///     rewrites it when the reader sorts by a column.
    ///   - columns: The columns, each with its header and cells.
    ///   - rows: The rows, top to bottom.
    public init<Sort: SortComparator, Columns: TableColumnContent, Rows: TableRowContent>(
        selection: Binding<Set<Value.ID>>, sortOrder: Binding<[Sort]>,
        @TableColumnBuilder<Value, Sort> columns: () -> Columns,
        @TableRowBuilder<Value> rows: () -> Rows
    ) where Sort.Compared == Value, Columns.TableRowValue == Value, Rows.TableRowValue == Value {
        self.init(
            of: Value.self, selection: selection, sortOrder: sortOrder, columns: columns, rows: rows)
    }
}
