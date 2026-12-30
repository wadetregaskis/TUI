//  🖥️ TUI — A Terminal UI framework for Swift
//  Table.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIFoundation
import TUILists

// MARK: - Table

/// A scrollable table with columns, keyboard navigation, and selection.
///
/// `Table` displays tabular data inside a bordered container with:
/// - Column headers in the container header section
/// - Optional footer section
/// - Keyboard navigation (Up/Down/Home/End/PageUp/PageDown)
/// - Single or multi-selection via bindings
/// - Configurable column widths (fixed, flexible, ratio, fit)
/// - Column alignment (leading, centre, trailing)
/// - Cells that are a property's string, a `Text`, or any view
/// - ANSI-aware column layout
/// - Scrolling with automatic viewport management
///
/// ## Usage
///
/// ```swift
/// struct FileInfo: Identifiable {
///     let id: String
///     let name: String
///     let size: String
///     let modified: String
/// }
///
/// @State var selectedID: String?
///
/// Table(files, selection: $selectedID) {
///     TableColumn("Name", value: \.name)
///     TableColumn("Size", value: \.size)
///         .width(10)
///         .alignment(.trailing)
///     TableColumn("Modified") { file in
///         Text(file.modified).foregroundStyle(.palette.foregroundSecondary)
///     }
///     .width(.ratio(0.3))
/// }
/// ```
///
/// The columns are SwiftUI's: ``TableColumn`` and the ``TableColumnContent``
/// they compose into, built by ``TableColumnBuilder`` — `if`/`else`, `Group`,
/// columns factored into a builder property, and ``TableColumnForEach`` for
/// columns computed from data. A cell is one line unless its column's
/// `lineLimit(_:)` allows more.
///
/// The rows are a collection's elements, or — with the `rows:` initialisers,
/// `Table(of:columns:rows:)` and its siblings — whatever a ``TableRowBuilder``
/// closure gives: ``TableRow``s, `ForEach` of rows, an `if`, a `Group`, and
/// ``Section``s, each drawn under a header row across the table that the
/// cursor steps over and nothing selects.
///
/// ## Sorting
///
/// Give the table a `sortOrder` binding and the sortable columns' headers
/// become clickable, exactly as in SwiftUI. A column is sortable when it was
/// built from a key path (`TableColumn(_:value:)`, `TableColumn(_:value:content:)`,
/// `TableColumn(_:value:comparator:content:)`) or given a comparator
/// (`TableColumn(_:sortUsing:content:)`); one built from a content closure
/// alone is not, because nothing there says how to order the rows. The
/// comparator type is the binding's: `KeyPathComparator`, `SortDescriptor`, or
/// any other `SortComparator` over the row.
///
/// ```swift
/// @State private var sortOrder = [KeyPathComparator(\FileInfo.name)]
///
/// Table(files, selection: $selectedID, sortOrder: $sortOrder) {
///     TableColumn("Name", value: \.name)
///     TableColumn("Size", value: \.byteCount) { Text("\($0.byteCount) B") }
/// }
/// .onChange(of: sortOrder) { files.sort(using: $0) }
/// ```
///
/// The table publishes the order and the app applies it — SwiftUI's division
/// of labour, and the reason for that `onChange`. Clicking the column already
/// sorted by reverses it; clicking another makes it the primary sort and keeps
/// the previous one behind it as the tie-break. The column being sorted by
/// carries a `▲` / `▼`, and every sortable column reserves that glyph's width
/// so the table does not change shape as you sort it.
///
/// From the keyboard, on the focused table: `Ctrl-S` sorts by the next sortable
/// column — the same gesture as clicking its header, wrapping round to the
/// first — `Ctrl-Shift-S` by the previous one, where the terminal tells it from
/// `Ctrl-S`, and `Ctrl-D` reverses the current direction. All are rebindable,
/// like every other row chord: see ``RowAction/sortNextColumn``,
/// ``RowAction/sortPreviousColumn``, ``RowAction/reverseSortOrder`` and
/// ``RowShortcuts``.
///
/// ### What `sort(using:)` costs
///
/// `sort(using:)` with `KeyPathComparator`s is **two to three orders of
/// magnitude** slower than sorting by the same property directly. Measured on
/// macOS 26, arm64, release, one sort of an array of structs:
///
/// | rows | key | `sort(using:)` | `sort { $0.k < $1.k }` |
/// |---|---|---|---|
/// | 1,000 | stored `String` | 18.6 ms | 0.037 ms |
/// | 5,000 | stored `String` | 78.5 ms | 0.185 ms |
/// | 5,000 | stored `Int` | 9.8 ms | 0.036 ms |
/// | 5,000 | computed `Int` | 45.2 ms | 0.145 ms |
///
/// Three separate costs stack up: a key-path read cannot inline the getter
/// (~130 ns against ~1 ns, so a *computed* property is the worst case), the
/// comparator is reached through a protocol, and `sort(using:)`'s own generic
/// wrapper adds more again. For a `String` key some of it is not waste —
/// Foundation compares those with localised standard ordering, so `"item2"`
/// sorts before `"item10"`, which `<` does not do.
///
/// None of this is the table's: it publishes an order and never sorts. But it
/// is paid on the frame the user clicks a header, and a table of a few thousand
/// rows spends longer there than on every frame it has ever drawn. When a sort
/// is slow enough to feel:
///
/// - sort by the property directly (`data.sort { $0.name < $1.name }`) where
///   plain ordering will do, reading the comparator only for which column and
///   which direction;
/// - or decorate, sort, undecorate — build `(key, row)` pairs once and sort
///   those — which reads each row's property once instead of O(n log n) times
///   and is the whole difference on a computed key;
/// - and sort on the frame the ORDER changes, not on every snapshot.
///
/// ## Column Spacing
///
/// Columns are separated by spaces (no vertical lines) for a clean look: two,
/// unless ``tableColumnSpacing(_:)`` says otherwise.
///
/// ## The cursor row where the terminal decides the colours
///
/// The cursor row marks itself with a fill of the palette's accent over its
/// page, breathing while the table has focus. Where the palette names colours
/// the terminal decides — its own foreground or background, or one of its
/// sixteen slots — and the terminal has not said what it paints for them, there
/// is no tint between them to draw, so the row draws **reverse video** instead,
/// over the palette's own ink and page. It is steady rather than breathing, and
/// it keeps its `●`. A selected row that is not the cursor draws its `●` and no
/// fill, which is what it has always done. A palette that states ordinary
/// colours is unaffected, on any terminal.
///
/// ## Choosing a Collection Container
///
/// Use `Table` for multi-column tabular data with headers, sorting, column
/// resizing, and column customisation. Use ``List`` for single-column rows,
/// swipe actions, and drag-to-reorder, or ``Grid`` for small static
/// two-dimensional layouts without selection or scrolling. See
/// <doc:TableGuide> and <doc:CollectionViews>.
public struct Table<Value: Identifiable>: View {
    /// The data items to display.
    let data: [Value]

    /// The column definitions, as the renderer draws them.
    let columns: [_TableColumnSpec<Value>]

    /// Binding for single selection (optional ID).
    let singleSelection: Binding<Value.ID?>?

    /// Binding for multi-selection (Set of IDs).
    let multiSelection: Binding<Set<Value.ID>>?

    /// The sort the table's headers drive, when it was given one.
    ///
    /// Its presence is what makes the headers clickable at all — exactly as in
    /// SwiftUI, where a `Table` without a `sortOrder` binding has inert
    /// headers. The table never sorts the data itself; it publishes the order
    /// the user asked for and the app applies it (`data.sort(using:)`), which
    /// is also SwiftUI's division of labour.
    let sortModel: _TableSortModel<Value>?

    /// The selection mode derived from which binding is set.
    var selectionMode: SelectionMode {
        multiSelection != nil ? .multi : .single
    }

    /// The unique focus identifier for this table, set by ``focusID(_:)``.
    var focusID: String?

    /// Whether the table is disabled.
    var isDisabled: Bool

    /// The text shown when the table is empty, set for a subtree by
    /// `View.tableEmptyPlaceholder(_:)`; `nil` is the localised "No items".
    @Environment(\.tableEmptyPlaceholder) private var emptyPlaceholder

    /// The cells between columns, set for a subtree by
    /// `View.tableColumnSpacing(_:)`.
    @Environment(\.tableColumnSpacing) private var columnSpacing

    /// The action that reorders the data, set via ``onMove(_:)``. Present means
    /// the rows can be dragged into a new order.
    var moveAction: ((IndexSet, Int) -> Void)?

    /// The `.dropDestination(for:action:)` insertion action, if attached:
    /// `(insertion index, payloads)`. Type-erased so `Table` need not carry the
    /// payload type; the erased pair is `(accepts, perform)`.
    var dropInsertion: _TableDropInsertion?

    /// Called when any branch in an outline table is expanded or collapsed.
    var onOutlineExpansionChange: ((Value.ID, Bool) -> Void)?

    /// The customisation the table's columns are shown by, when it was given
    /// one with a `columnCustomization:` initialiser.
    let columnCustomization: Binding<TableColumnCustomization<Value>>?

    /// The rows as a tree, when the table is hierarchical — `Table(_:children:)`,
    /// or rows with an `OutlineGroup` or a `DisclosureTableRow` among them.
    /// ``data`` is empty then: which rows show is the expansion's to say, and
    /// only the render knows where the expansion lives.
    var rowTree: _TableRowBranch<Value>?

    /// What the row modifiers said about each row, parallel to ``data``, or
    /// `nil` when none reached any row. A tree keeps its rows' traits in its
    /// nodes instead.
    var rowTraits: [_TableRowTraits]?

    /// Precomputed indices of rows with `.selectionDisabled()` among
    /// ``rowTraits``, computed once when the table is built rather than on
    /// every measure and render pass.
    var selectionDisabledRows: Set<Int> = []

    /// Precomputed flag indicating whether any row in ``rowTraits`` has a
    /// context menu.
    var hasRowMenus = false

    /// The section headers among the rows — a `Section` in a `rows:` closure —
    /// each at the row it is drawn above. Empty for a table of plain rows and
    /// for a tree, which draws its sections' rows without their headers.
    var sectionHeaders: [_TableSectionHeader] = []

    public var body: some View {
        _TableCore(
            data: data,
            // Read here, at the body, so a change to the customization shows
            // on the next frame. A compact table too narrow for them keeps
            // fewer when it is drawn (`compactlyFitted`).
            columns: shownColumns,
            singleSelection: singleSelection,
            multiSelection: multiSelection,
            sortModel: sortModel,
            selectionMode: selectionMode,
            focusID: focusID,
            isDisabled: isDisabled,
            emptyPlaceholder: emptyPlaceholder,
            columnSpacing: columnSpacing,
            moveAction: moveAction,
            dropInsertion: dropInsertion,
            rowTree: rowTree,
            rowTraits: rowTraits,
            sectionHeaders: sectionHeaders,
            declaredColumns: columns,
            columnCustomization: columnCustomization,
            onOutlineExpansionChange: onOutlineExpansionChange,
            selectionDisabledRows: selectionDisabledRows,
            hasRowMenus: hasRowMenus
        )
        // The same pairing as `ScrollView.body` and `List.body`. A table's rows
        // are its own focus stops, so its stored flag alone already suppressed
        // everything it draws today — but the flag and the subtree disable are
        // still two different statements, and the three containers agreeing is
        // what stops the next interactive cell from reintroducing the gap.
        .disabled(isDisabled)
        .paintingScrollContentBackground()
    }
}

extension Table {
    /// Lets the rows be dragged into a new order, calling `action` to perform the
    /// move — the same signature as SwiftUI's `DynamicViewContent.onMove(perform:)`
    /// and satisfied the same way, with `move(fromOffsets:toOffset:)`:
    ///
    /// ```swift
    /// Table(tasks, selection: $selected) {
    ///     TableColumn("Task", value: \.title)
    /// }
    /// .onMove { tasks.move(fromOffsets: $0, toOffset: $1) }
    /// ```
    ///
    /// The drag shows whatever ``View/rowReorderFeedback(_:)`` asks for, exactly as
    /// a `List`'s does: they share one state machine.
    ///
    /// This is a modifier on the `Table` rather than on its rows, because a
    /// `Table` built from a collection has no `ForEach` to attach SwiftUI's
    /// row-level `onMove` to. A **multi-line**
    /// table (any column with a `lineLimit` above 1) reorders too, but always
    /// with ``RowReorderFeedback/live`` feedback: a drop slot there would have to
    /// take part in the line-budget arithmetic that lets a tall row be partially
    /// clipped, and moving the rows themselves needs no slot.
    ///
    /// - Parameter action: Called with the offsets being moved and the
    ///   destination offset, measured against the collection before the move.
    public func onMove(_ action: @escaping (IndexSet, Int) -> Void) -> Table {
        var copy = self
        copy.moveAction = action
        return copy
    }

    /// Lets the rows be dragged or moved from the keyboard into a new order,
    /// mutating `data` directly and registering an undo step on the
    /// environment's `UndoManager` (with intermediate steps of a `.live` drag
    /// coalesced into one undo step).
    ///
    /// Use ``onMove(_:)-((IndexSet,Int)->Void)`` instead when your app needs custom
    /// reorder logic or manages its own undo registration.
    ///
    /// - Parameter data: A binding to the collection backing the table's rows.
    public func onMove<C>(_ data: Binding<C>) -> Table
    where C: MutableCollection, C: RangeReplaceableCollection, C.Index == Int, C.Element == Value {
        onMove { source, destination in
            RowEditUndo.move(data, fromOffsets: source, toOffset: destination)
        }
    }

    /// Makes the ROWS a drop destination that reports WHERE the drop landed —
    /// the `Table` counterpart of `ForEach.dropDestination(for:action:)`.
    ///
    /// A `Table` built from a collection has no `ForEach` to carry SwiftUI's
    /// row-level modifier; it lives on the table itself, exactly as
    /// ``onMove(_:)-((IndexSet,Int)->Void)`` does and for the same reason. (SwiftUI's own `Table` has
    /// neither.)
    ///
    /// While a compatible drag hovers, the table opens a gap at the prospective
    /// index — the same gap a ``RowReorderFeedback/cursor`` reorder shows,
    /// because it is the same machinery and means the same thing. On release the
    /// app is told the index it was pointing at; a drop past the last row
    /// reports one past the end, which is also how an EMPTY table is filled.
    ///
    /// - Parameters:
    ///   - payloadType: The payload type these rows accept.
    ///   - action: Inserts the payloads at the given index — the payloads
    ///     first, then the index, as `ForEach`'s.
    public func dropDestination<Payload>(
        for payloadType: Payload.Type = Payload.self,
        action: @escaping ([Payload], Int) -> Void
    ) -> Table {
        var copy = self
        copy.dropInsertion = _TableDropInsertion(
            accepts: { DragAndDropSession.items(of: $0).allSatisfy { $0 is Payload } }, takes: nil,
            perform: { index, values in action(values.compactMap { $0 as? Payload }, index) })
        return copy
    }
}

// MARK: - Initializers

extension Table {
    /// The one initialiser that stores anything; the public ones differ only in
    /// which selection binding and which sort order they hand it, and `nil`
    /// for both selections is the no-selection table.
    init(
        rows: [Value], columns: [_TableColumnSpec<Value>],
        single: Binding<Value.ID?>?, multi: Binding<Set<Value.ID>>?,
        sortModel: _TableSortModel<Value>?,
        customization: Binding<TableColumnCustomization<Value>>? = nil
    ) {
        self.data = rows
        self.columns = columns.enumerated().map { index, column in
            var column = column
            column.declarationIndex = index
            return column
        }
        self.columnCustomization = customization
        self.singleSelection = single
        self.multiSelection = multi
        self.sortModel = sortModel
        self.focusID = nil
        self.isDisabled = false
    }

    /// The same, for a tree whose roots are a collection: `Table(_:children:)`.
    init(
        outlineRoots: _TableOutlineRoots<Value>, columns: [_TableColumnSpec<Value>],
        single: Binding<Value.ID?>?, multi: Binding<Set<Value.ID>>?,
        sortModel: _TableSortModel<Value>?,
        customization: Binding<TableColumnCustomization<Value>>? = nil
    ) {
        self.init(
            rows: [], columns: columns, single: single, multi: multi, sortModel: sortModel,
            customization: customization)
        rowTree = _TableRowBranch(nodes: [], roots: outlineRoots)
    }

    /// The same, from a row builder's rows: flat ones become the table's data,
    /// a tree its ``rowTree``.
    init(
        rowList: _TableRowList<Value>, columns: [_TableColumnSpec<Value>],
        single: Binding<Value.ID?>?, multi: Binding<Set<Value.ID>>?,
        sortModel: _TableSortModel<Value>?,
        customization: Binding<TableColumnCustomization<Value>>? = nil
    ) {
        self.init(
            rows: rowList.isTree ? [] : rowList.values, columns: columns, single: single,
            multi: multi, sortModel: sortModel, customization: customization)
        if rowList.isTree {
            // With the roots' loops: a loop's insertions are placed among the
            // rows the outline shows, which only a render knows
            // (``_TableOutlineInsertions``).
            rowTree = rowList.branch
        } else {
            if let traits = rowList.traits {
                rowTraits = traits
                selectionDisabledRows = Set(
                    traits.indices.lazy.filter { traits[$0].selectionDisabled == true })
                hasRowMenus = traits.contains { $0.contextMenu != nil }
            }
            // A loop's `.dropDestination(for:action:)` or `.onInsert(of:perform:)`.
            dropInsertion = rowList.insertionAction
            sectionHeaders = rowList.sectionHeaders
        }
    }

    // Note: whether a disabled `NSTableView` greys its text is not measured.
    /// Makes a table with a row for each element of `data`.
    ///
    /// Nothing is selectable and there is no binding to write into. The rows
    /// still carry a keyboard CURSOR — it is what the arrow, Home/End and Page
    /// keys scroll with, it wears the focus background, and a click lands it
    /// on a row — only the selection gutter and the selection itself are
    /// absent.
    ///
    /// Worth reaching for whenever the rows are a display and nothing should
    /// be chosen from them. `.disabled(true)` is not the same thing: that also
    /// takes the table out of the focus ring and stops the pointer, so it can
    /// no longer be scrolled at all. It does not grey the rows: a disabled
    /// subtree's text draws as it does enabled.
    ///
    /// - Parameters:
    ///   - data: The rows' data; each element is one row.
    ///   - columns: The columns, each with its header and cells.
    public init<Data: RandomAccessCollection, Columns: TableColumnContent>(
        _ data: Data, @TableColumnBuilder<Value, Never> columns: () -> Columns
    ) where Data.Element == Value, Columns.TableRowValue == Value {
        // No binding at all, rather than a `.constant` one. A constant binding
        // reads as a single-selection table whose selection happens to be
        // empty — which is how the gutter for a mark that can never be drawn
        // survived, and what `isReserved(hasSelection:environment:)` asks
        // about.
        self.init(
            rows: Array(data), columns: _TableColumnList(of: columns()).specs, single: nil, multi: nil,
            sortModel: nil)
    }

    /// Makes a table with a row for each element of `data`, at most one of
    /// which can be selected.
    ///
    /// - Parameters:
    ///   - data: The rows' data; each element is one row.
    ///   - selection: A binding to the selected row's ID (`nil`: none).
    ///   - columns: The columns, each with its header and cells.
    public init<Data: RandomAccessCollection, Columns: TableColumnContent>(
        _ data: Data, selection: Binding<Value.ID?>,
        @TableColumnBuilder<Value, Never> columns: () -> Columns
    ) where Data.Element == Value, Columns.TableRowValue == Value {
        self.init(
            rows: Array(data), columns: _TableColumnList(of: columns()).specs, single: selection, multi: nil,
            sortModel: nil)
    }

    /// Makes a table with a row for each element of `data`, any number of
    /// which can be selected.
    ///
    /// - Parameters:
    ///   - data: The rows' data; each element is one row.
    ///   - selection: A binding to the set of selected row IDs.
    ///   - columns: The columns, each with its header and cells.
    public init<Data: RandomAccessCollection, Columns: TableColumnContent>(
        _ data: Data, selection: Binding<Set<Value.ID>>,
        @TableColumnBuilder<Value, Never> columns: () -> Columns
    ) where Data.Element == Value, Columns.TableRowValue == Value {
        self.init(
            rows: Array(data), columns: _TableColumnList(of: columns()).specs, single: nil, multi: selection,
            sortModel: nil)
    }

    /// Makes a sortable table with a row for each element of `data`.
    ///
    /// Supplying a sort order makes the sortable columns' headers clickable,
    /// and Ctrl-S / Ctrl-D sort from the keyboard; a table without one has
    /// inert headers, as a SwiftUI `Table` without one does.
    ///
    /// - Parameters:
    ///   - data: The rows' data; each element is one row.
    ///   - sortOrder: The sort order, most significant comparator first. The table
    ///     rewrites it when the reader sorts by a column.
    ///   - columns: The columns, each with its header and cells.
    public init<Data: RandomAccessCollection, Sort: SortComparator, Columns: TableColumnContent>(
        _ data: Data, sortOrder: Binding<[Sort]>,
        @TableColumnBuilder<Value, Sort> columns: () -> Columns
    ) where Data.Element == Value, Sort.Compared == Value, Columns.TableRowValue == Value {
        self.init(
            rows: Array(data), columns: _TableColumnList(of: columns()).specs, single: nil, multi: nil,
            sortModel: _TableSortModel(sortOrder))
    }

    /// Makes a sortable table with a row for each element of `data`, at most
    /// one of which can be selected.
    ///
    /// - Parameters:
    ///   - data: The rows' data; each element is one row.
    ///   - selection: A binding to the selected row's ID (`nil`: none).
    ///   - sortOrder: The sort order, most significant comparator first. The table
    ///     rewrites it when the reader sorts by a column.
    ///   - columns: The columns, each with its header and cells.
    public init<Data: RandomAccessCollection, Sort: SortComparator, Columns: TableColumnContent>(
        _ data: Data, selection: Binding<Value.ID?>, sortOrder: Binding<[Sort]>,
        @TableColumnBuilder<Value, Sort> columns: () -> Columns
    ) where Data.Element == Value, Sort.Compared == Value, Columns.TableRowValue == Value {
        self.init(
            rows: Array(data), columns: _TableColumnList(of: columns()).specs, single: selection, multi: nil,
            sortModel: _TableSortModel(sortOrder))
    }

    /// Makes a sortable table with a row for each element of `data`, any
    /// number of which can be selected.
    ///
    /// - Parameters:
    ///   - data: The rows' data; each element is one row.
    ///   - selection: A binding to the set of selected row IDs.
    ///   - sortOrder: The sort order, most significant comparator first. The table
    ///     rewrites it when the reader sorts by a column.
    ///   - columns: The columns, each with its header and cells.
    public init<Data: RandomAccessCollection, Sort: SortComparator, Columns: TableColumnContent>(
        _ data: Data, selection: Binding<Set<Value.ID>>, sortOrder: Binding<[Sort]>,
        @TableColumnBuilder<Value, Sort> columns: () -> Columns
    ) where Data.Element == Value, Sort.Compared == Value, Columns.TableRowValue == Value {
        self.init(
            rows: Array(data), columns: _TableColumnList(of: columns()).specs, single: nil, multi: selection,
            sortModel: _TableSortModel(sortOrder))
    }
}

// MARK: - Convenience Modifiers

extension Table {
    /// Sets an explicit focus identifier for this table.
    ///
    /// By default a table generates its focus identifier from its position in
    /// the view hierarchy. Use this modifier when you need a stable, explicit
    /// identifier for programmatic focus management.
    ///
    /// - Parameter id: The focus identifier.
    /// - Returns: A table with the specified focus identifier.
    public func focusID(_ id: String) -> Table {
        var copy = self
        copy.focusID = id
        return copy
    }

    /// Adds an action to be called when any branch in this outline table is expanded or collapsed.
    package func onTableOutlineExpansionChange(_ perform: @escaping (Value.ID, Bool) -> Void) -> Table {
        var copy = self
        copy.onOutlineExpansionChange = perform
        return copy
    }

    /// Creates a disabled version of this table.
    ///
    /// - Parameter disabled: Whether the table is disabled.
    /// - Returns: A new table with the disabled state.
    public func disabled(_ disabled: Bool = true) -> Table {
        var copy = self
        copy.isDisabled = isDisabled || disabled
        return copy
    }
}
