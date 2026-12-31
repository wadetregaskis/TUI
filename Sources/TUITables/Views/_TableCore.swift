//  🖥️ TUI — A Terminal UI framework for Swift
//  _TableCore.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIFoundation
import TUILists

// MARK: - Table Core (Internal Rendering)

/// `_TableCore`'s `StateStorage` slots, by name.
///
/// Required of every `_*Core` — the project rule is "never use bare integer
/// literals for `propertyIndex`" — and this was one of the last two views still
/// writing `propertyIndex: 1  // focusID`, at seven call sites, where a comment
/// is the only thing saying which slot that is and nothing checks it.
///
/// `0...`, not the negative reserved range: a table renders no caller-supplied
/// content at its OWN identity, so these can never alias a composite content
/// view's first `@State`. At file scope rather than nested, because
/// `_TableCore` is generic and a nested type inherits that generic context,
/// where a `static let` is not allowed (`_ImageCore` and `_UserResizableCore`
/// do the same).
enum StateIndex {
    /// The persisted ``ItemListHandler`` — selection, cursor, scroll offset.
    static let handler = 0
    /// The focus id, persisted so it survives a frame where the declaration is
    /// momentarily absent (see `FocusRegistration.persistFocusID`).
    static let focusID = 1
    /// A hierarchical table's open branches — those no `DisclosureTableRow`
    /// binding owns — by row id.
    static let outlineExpansion = 2
    /// The row menu — a selection menu's or a row's own — and what it was
    /// opened on (``RowMenuState``).
    static let rowMenu = 3
    /// The column menu, opened from the header or Return on a picked column,
    /// and the column it was opened on.
    static let columnMenu = 4
    /// A `Table(_:children:)`'s outline, kept while its roots and open
    /// branches are the same (``_TableOutlineCache``).
    static let outlineCache = 5
    // SCROLL-FIT design P4.
    /// What a pulled table of multi-line rows keeps between frames: the
    /// anchor its rows are walked from (``PulledRows``).
    static let pulledRows = 6
    /// The `.fit` columns' kept walks (``_TableFitRecords``), which outlive
    /// the render cache's entry: a write sweeps that, and a hidden tab's pass
    /// prunes it.
    static let fitRecords = 7
}

/// What the plain layout's width pass throws when the columns' minimum widths
/// do not fit beside one another, so the table scrolls sideways instead
/// (``_TableCore/plainColumnWidths(availableWidth:spacing:gutter:context:)``).
struct TableColumnsOverflow: Error {}

/// Internal core view that handles table rendering inside a ContainerView.
struct _TableCore<Value: Identifiable>: View, Renderable, Layoutable {
    /// The inset between the table's border and its row lines.
    ///
    /// One constant because two things must agree about it: the layout that
    /// draws the rows there, and the mouse maths that works out which cell of a
    /// row a press landed on. They drifted apart once already — see
    /// `rowContentLeft` in `attachMouseHandlers`.
    static var containerPadding: EdgeInsets { EdgeInsets(horizontal: 1, vertical: 0) }

    /// The padding the container is DRAWN with: ``containerPadding`` less the
    /// leading cell, which the header and the rows draw themselves so a row's
    /// fill reaches the table's edge (``TableRowInset``). The geometry is
    /// ``containerPadding``'s either way.
    static var drawnContainerPadding: EdgeInsets {
        EdgeInsets(top: containerPadding.top, leading: 0, bottom: containerPadding.bottom, trailing: containerPadding.trailing)
    }

    /// The gap between columns in a row that is riding the pointer.
    static var previewColumnSpacing: Int { 2 }

    /// The cells a row spends on its selection mark when it has one: the glyph
    /// and the gap to the first column.
    ///
    /// Everything that places anything on a row line goes through
    /// ``selectionGutter(_:)`` rather than this — the header indent, the column
    /// widths, the row content, the ramp's column walk, the header's click
    /// ranges and the row-in-hand preview — because a table with nothing to
    /// mark reserves none of it and they would otherwise disagree by two cells.
    static var selectionGutterWidth: Int { 2 }

    var data: [Value]
    var columns: [_TableColumnSpec<Value>]
    let singleSelection: Binding<Value.ID?>?
    let multiSelection: Binding<Set<Value.ID>>?
    let sortModel: _TableSortModel<Value>?
    let selectionMode: SelectionMode
    let focusID: String?
    let isDisabled: Bool
    let emptyPlaceholder: _LocalizedPlainText?
    let columnSpacing: Int
    var moveAction: ((IndexSet, Int) -> Void)?
    var dropInsertion: _TableDropInsertion?

    /// The table's rows as a tree, when it is hierarchical; ``data`` is empty
    /// until ``resolveRows(outline:)`` flattens it.
    let rowTree: _TableRowBranch<Value>?

    /// This frame's flattening of ``rowTree``: the rows that show and where
    /// each sits. Set only on the copy ``prepared(_:)`` makes (``resolveRows(outline:)``).
    var outline: _TableOutline<Value>?

    /// What the row modifiers said about each row, parallel to ``data``, or
    /// `nil` when none reached any row.
    var rowTraits: [_TableRowTraits]?

    /// The section headers among the rows (``Table/sectionHeaders``).
    var sectionHeaders: [_TableSectionHeader] = []

    /// Every column the table declares, shown or not, in declaration order —
    /// what the column menu lists and an order is laid over.
    var declaredColumns: [_TableColumnSpec<Value>] = []

    /// The customisation the user's column gestures write to, when the table
    /// was bound to one. A table without one takes no column gesture: its
    /// columns are the app's alone, as SwiftUI's are to reorder.
    var columnCustomization: Binding<TableColumnCustomization<Value>>?

    /// Called when any branch in an outline table is expanded or collapsed.
    var onOutlineExpansionChange: ((Value.ID, Bool) -> Void)?

    /// Where those headers fall among this frame's rows, when there are any.
    /// Filled in by ``resolveRows(outline:)``.
    var sections: _TableSectionLayout?

    /// The rows a `.selectionDisabled()` reached, by their index in ``data``.
    /// Precomputed when `Table` is built, or filled from `outline` in
    /// ``resolveRows(outline:)``.
    var selectionDisabledRows: Set<Int> = []

    /// Whether any row has a menu of its own (`TableRow.contextMenu`).
    /// Precomputed when `Table` is built, or filled from `outline` in
    /// ``resolveRows(outline:)``.
    var hasRowMenus = false

    /// Whether this copy is the one a pass laid out (``prepared(_:)``): its
    /// rows sized and resolved, the widths the table keeps applied, and
    /// ``cascadesCellText`` answered.
    var isPrepared = false

    /// Whether the style cascade says something to a `String` or plain `Text`
    /// cell's text this pass — ``cellTextAttributes(_:)`` is not empty — on
    /// the copy ``prepared(_:)`` made; `nil` on any other. Asked once for the
    /// table rather than by every cell: the question builds a set of scopes
    /// and walks the cascade, and every reader of every cell asks it, the fit
    /// scan over every row among them.
    var cascadesCellText: Bool?

    /// The columns drawn and their widths, on the copy ``horizontallyWindowed(_:)``
    /// makes of a table whose columns do not fit and so scrolls sideways;
    /// `nil` on any other. Where it is set, ``columns`` holds the window's
    /// columns alone and ``unwindowedColumns`` all of them.
    var horizontalWindow: TableHorizontalWindow?

    /// Every column the table shows, on a copy ``horizontalWindow`` narrowed
    /// to the ones on screen; `nil` on any other.
    var unwindowedColumns: [_TableColumnSpec<Value>]?

    /// Set on the copy ``overflowingLayout(_:)`` makes of a table whose
    /// columns overflow but that found no window to scroll them in: it draws
    /// them squeezed, and does not ask again.
    var squeezesColumns = false

    /// Set on the copy ``compactlyFitted(_:)`` makes of a compact table whose
    /// columns overflow: it holds the columns kept, and does not fit them
    /// again.
    var fitsCompactly = false

    /// Every column the table shows, on the copy ``compactlyFitted(_:)``
    /// makes, where ``columns`` holds the ones kept; `nil` on any other. What
    /// Copy and Copy As copy: a narrow terminal keeps fewer columns on screen,
    /// not on the clipboard.
    var uncompactedColumns: [_TableColumnSpec<Value>]?

    /// The first column before ``_TableOutline/disclosing(_:)`` wrapped it,
    /// allowing ordinal prefix rendering and prefix-free copy/type-select.
    var undisclosedFirstColumn: _TableColumnSpec<Value>?

    /// Set on the copy a pulled table draws its band with
    /// (``renderPulled(context:)``): the first row the band holds, which the
    /// table draws from, with no indicators of its own, whatever it last
    /// scrolled itself to.
    var pulledOffset: Int?
    /// The lines of ``pulledOffset``'s row above the band, for a pulled table
    /// of multi-line rows (`renderPulledVariable(lines:context:)`).
    var pulledClip = 0

    /// Every column the table shows, whichever are on screen: what the keys
    /// that reach beyond the window — the sort chords, type select, the column
    /// keys — choose among.
    var allColumns: [_TableColumnSpec<Value>] { unwindowedColumns ?? columns }

    var body: Never {
        fatalError("_TableCore renders via Renderable")
    }

    /// Whether this table's rows need resolving before it draws — a tree to
    /// flatten, or section headers to lay out. Asked by ``prepared(_:)`` alone,
    /// before it resolves them.
    private var needsResolution: Bool {
        rowTree != nil || !sectionHeaders.isEmpty
    }

    /// Resolves this table's rows as this frame draws them: a tree flattened
    /// into the rows that show, its first column drawing each row's place in
    /// the tree, and what the row modifiers said gathered by row.
    ///
    /// Done at the entry points rather than when the table is built, because
    /// a tree's open branches are state, kept at this table's identity, which
    /// only a pass's context can reach: the caller's, which hands the outline
    /// it found there in. Everything past the entry points then reads an
    /// ordinary table of rows.
    private mutating func resolveRows(outline: _TableOutline<Value>?) {
        if let outline {
            outline.onExpansionChange = onOutlineExpansionChange
            data = outline.values
            rowTraits = outline.traits
            selectionDisabledRows = outline.selectionDisabledRows
            hasRowMenus = outline.hasRowMenus
            self.outline = outline
            // The loops' insertions among the rows shown, unless the table
            // takes drops between its rows itself (`Table.dropDestination`).
            if dropInsertion == nil { dropInsertion = outline.insertionAction }
            if let first = columns.first {
                undisclosedFirstColumn = first
                columns[0] = outline.disclosing(first)
            }
        }
        if !sectionHeaders.isEmpty {
            sections = _TableSectionLayout(sectionHeaders, rowCount: data.count)
        }
    }

    /// This table's tree flattened into the rows that show this pass, or `nil`
    /// for a table that is not a tree. Asked by ``prepared(_:measuring:)`` of
    /// the copy a pass laid out, before it prepares one.
    func flattenedOutline(_ context: RenderContext) -> _TableOutline<Value>? {
        guard let rowTree else { return nil }
        // The app's, when it handed `Table(_:children:expansion:)` one; else
        // the table's own, at its place.
        let expansion: OutlineExpansion<Value.ID> =
            if let binding = rowTree.roots?.expansion {
                OutlineExpansion(binding)
            } else {
                OutlineExpansion(
                    context.stateStorage?.storage(
                        for: StateStorage.StateKey(
                            identity: context.identity, propertyIndex: StateIndex.outlineExpansion),
                        default: []) ?? StateBox([]))
            }
        if var roots = rowTree.roots {
            roots.dataVersion = context.environment.outlineDataVersion
            // Kept from pass to pass: a pass that opens nothing and is handed
            // the same roots makes no outline (decisions B-FP2-5). The rows
            // it lists when it makes one are counted as a list's row boxes
            // are (see `RowWork.listed`).
            let cache =
                context.stateStorage?.storage(
                    for: StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.outlineCache),
                    default: _TableOutlineCache<Value>()
                ).value ?? _TableOutlineCache()
            let listedBefore = cache.listed
            let outline: _TableOutline<Value>
            if cache.keeps(roots) {
                outline = cache.outline(of: roots, expansion: expansion)
            } else {
                // Roots the cache cannot keep from pass to pass (a class's
                // rows, computed children, or roots in a new array, as a body
                // that sorts them or a collection that is not an array gives
                // each time it is evaluated) are kept for the pass at this
                // place, as row content's outline is below: each measure and
                // the draw prepares the table, and each flattened every open
                // row again (finding TABLES-5). Under the roots' first level,
                // on the premise row content's is (`_TableOutlineSource`).
                let make = { cache.outline(of: roots, expansion: expansion) }
                outline =
                    context.renderCache?.composedOncePerPass(
                        for: _TableOutlineSource(roots: roots), context: context, readsLayout: false, make)
                    ?? make()
            }
            context.renderCache?.rowWork.listed &+= cache.listed &- listedBefore
            return outline
        }
        // A tree written as row content is flattened again every pass, every
        // open row's content built by the app's row builders (G1-rows), and
        // counted as a list's row boxes are (see `RowWork.listed`). Once a
        // pass at this place: each measure and the draw prepares the table, and
        // a table in a stack is measured before it is drawn, which listed every
        // open row two or three times a frame. The flattening reads the tree
        // and the expansion at this place, never the environment or the width.
        // It is kept under the tree's first level (`_TableOutlineSource`), not
        // this value: the draw's table is usually another value, made by its
        // parent's body evaluated again for the draw, its row builders new
        // closures over the same rows.
        let flatten = {
            let outline = _TableOutline(tree: rowTree, expansion: expansion)
            context.renderCache?.rowWork.listed &+= outline.values.count
            return outline
        }
        return context.renderCache?.composedOncePerPass(
            for: _TableOutlineSource(rowTree), context: context, readsLayout: false, flatten)
            ?? flatten()
    }

    /// This table as a pass lays it out, when that is not this copy: its row
    /// heights sized (``sizeRows(_:)``), the widths it keeps for its columns
    /// applied (``applyKeptWidths(_:)``), its rows resolved
    /// (``resolveRows(outline:)``) and ``cascadesCellText`` answered — `nil` for the
    /// copy that already is. `context` is the one the entry points prepare,
    /// its text claimed for `.control(.table)` (``claimCellText(in:)``).
    ///
    /// All of it on one copy, which each entry point makes once. Prepared a
    /// step at a time, a copy a step, each copy went round the entry point
    /// again and asked every question again: the kept widths' state lookup
    /// twice a pass, and the table copied twice where its rows were sized.
    func prepared(_ context: RenderContext, measuring: Bool = false) -> Self? {
        guard !isPrepared else { return nil }
        let outline = flattenedOutline(context)
        var table = self
        table.isPrepared = true
        table.readLiveHeaders(context, measuring: measuring)
        table.sizeRows(context.environment)
        table.applyKeptWidths(context)
        if table.needsResolution { table.resolveRows(outline: outline) }
        table.cascadesCellText = Self.cellTextAttributes(context.environment) != StyleAttributes()
        // Headers spelled in ASCII once here, where `TUI_PLAIN_TEXT=transliterate`
        // asks, so the width they're measured at is the width they're drawn at;
        // and their escape sequences removed, as a `Text`'s are.
        if context.textSpelling.isASCII || table.columns.contains(where: { $0.title.mayHoldTerminalControls }) {
            for index in table.columns.indices {
                table.columns[index].title = context.spelled(table.columns[index].title)
            }
        }
        return table
    }

    /// Reads each live header (``_TableColumnSpec/liveTitle``) at the frame's
    /// date into its title, and declares its next change under a token of its
    /// own, so two headers that tick at different instants each get their
    /// wake. A table with no live header pays one look at each column's
    /// optional.
    private mutating func readLiveHeaders(_ context: RenderContext, measuring: Bool) {
        for index in columns.indices {
            let words = Self.titleRead(
                of: columns[index], in: context, token: "table-header-\(context.identity.path)-\(index)",
                measuring: measuring)
            if let words { columns[index].title = words }
        }
    }

    /// `column`'s title as `context` reads it, where that is not the title it
    /// was made with: a live one (``_TableColumnSpec/liveTitle``) at the
    /// frame's date, its next change declared under `token`, and a keyed one
    /// in the language the subtree's locale names. `nil` for any other.
    ///
    /// One reading for the header and for the column menu, which lists the
    /// columns that are hidden too: built from the titles as declared, the
    /// menu named its columns in the app's language under a header in the
    /// subtree's, and a live title as it was when the column was made.
    static func titleRead(
        of column: _TableColumnSpec<Value>, in context: RenderContext, token: @autoclosure () -> String,
        measuring: Bool
    ) -> String? {
        guard let live = column.liveTitle else { return column.titleSource?.relocalizedWords(in: context) }
        var effectiveLive = live
        if let source = column.titleSource, context.environment.stringLanguage != nil {
            var stub = Text(verbatim: column.title)
            stub.localization = source
            if let relocalized = stub.reading(in: context).liveWords {
                effectiveLive = relocalized
            }
        }
        return effectiveLive.read(declaringIn: context, token: token(), measuring: measuring)
    }

    // Decisions B-D4T-7.
    /// Gives the columns the widths a user gave them where no customisation
    /// records them (``ItemListHandler/transientColumnWidths``): a table with
    /// no customisation binding, or a column with no identifier. Read off the
    /// table's handler without making one: a table nobody has resized pays a
    /// state lookup and nothing else.
    private mutating func applyKeptWidths(_ context: RenderContext) {
        guard let handler = existingHandler(context) else { return }
        let widths = handler.transientColumnWidths
        guard !widths.isEmpty else { return }
        for index in columns.indices where columns[index].resizedWidth == nil {
            if let width = widths[columns[index].columnKey] {
                columns[index].resize(to: width)
            }
        }
    }

    /// This table's handler, when a frame has made one, read without making
    /// one: a table nobody has drawn yet has nothing kept.
    func existingHandler(_ context: RenderContext) -> ItemListHandler<Value.ID>? {
        guard let storage = context.stateStorage else { return nil }
        let key = StateStorage.StateKey(identity: context.identity, propertyIndex: StateIndex.handler)
        let box: StateBox<ItemListHandler<Value.ID>>? = storage.existingStorage(for: key)
        return box?.value
    }

    /// Gives the columns the line limits ``EnvironmentValues/tableRowHeights``
    /// says — nothing to do where it says what they already are, which is the
    /// default.
    ///
    /// A column that grows to its content is given ``_TableCellSizing/naturalLines``
    /// as its limit, which puts the table on the multi-line layout and tells
    /// its view cells to be measured before they are drawn.
    private mutating func sizeRows(_ environment: EnvironmentValues) {
        let heights = environment.tableRowHeights
        guard heights != .lineLimited else { return }
        for index in columns.indices where !columns[index].lineLimitIsStated {
            switch columns[index].cell {
            case .view: break
            case .text where heights == .automatic: break
            case .text, .string: continue
            }
            columns[index].lineLimit = _TableCellSizing.naturalLines
        }
    }

    /// Whether this table lays its rows out as rows of their own heights —
    /// any column of more than one line, or section headers among the rows,
    /// which are lines a row carries above itself.
    var usesMultiLineLayout: Bool {
        sections != nil || columns.contains { $0.lineLimit > 1 }
    }

    // Owner ruling COMPACT-TABLE-1 (Q8 (b)), 2026-12-09: a compact table keeps
    // its header, where SwiftUI's on iPhone hides it (decisions B3).
    /// The lines the column header takes: one, or none under
    /// `.tableColumnHeaders(.hidden)`. A horizontally compact table keeps it,
    /// where SwiftUI's on iPhone hides it: its headers say which columns it
    /// kept (``compactlyFitted(_:)``), and are how the order is chosen.
    func headerLines(_ environment: EnvironmentValues) -> Int {
        environment.tableColumnHeadersVisibility == .hidden ? 0 : 1
    }

    /// The cells the table's border takes on each side: one under a bordered
    /// style, none under `.inset` or `.surface`.
    func borderWidth(_ environment: EnvironmentValues) -> Int {
        switch environment.tableStyle.builtInChrome {
        case .inset, .surface: 0
        case .bordered, nil: 1
        }
    }

    /// The table's container drawn — and under `.tableStyle(.surface)` painted
    /// with its tones, where there is no border, so the header (when there is
    /// one) is line 0.
    ///
    /// In the height the horizontal scrollbar's line came out of, where there
    /// is one: offered the rows' alone, the container squeezed the header out.
    func render(_ container: some View, on surface: CollectionSurface?, context: RenderContext) -> FrameBuffer {
        var context = context
        context.availableHeight += horizontalWindow?.barLines ?? 0
        let buffer = TUIView.renderToBuffer(container, context: context)
        return surface?.painted(buffer, headerLines: 0..<headerLines(context.environment), context: context) ?? buffer
    }

    /// The lines of chrome around the rows: the border's two rules, when it
    /// has them, and the column header. Every height the rows are budgeted is
    /// the space on offer less these.
    func chromeLines(_ environment: EnvironmentValues) -> Int {
        2 * borderWidth(environment) + headerLines(environment)
    }

    /// The width inside the border and its padding, out of `width` — what
    /// the header and the rows lay out in.
    func innerWidth(_ width: Int, _ environment: EnvironmentValues) -> Int {
        max(
            0,
            width - 2 * borderWidth(environment) - Self.containerPadding.leading
                - Self.containerPadding.trailing)
    }

    /// The width inside, for a table that shows its vertical scrollbar or
    /// does not: ``innerWidth(_:_:)`` and the cell ``trailingPadding(_:showsBar:)``
    /// gives back.
    func innerWidth(_ width: Int, _ environment: EnvironmentValues, showsBar: Bool) -> Int {
        innerWidth(width, environment) + Self.containerPadding.trailing
            - trailingPadding(environment, showsBar: showsBar)
    }

    // Owner's ruling (2026-10-16): no blank cell after a surface table's
    // vertical scrollbar.
    /// The cells between the rows' last column and the table's edge: one,
    /// as before them — except beside a `.surface` table's vertical scrollbar,
    /// none. A bordered table's blank cell after the bar mirrors the one before
    /// the rows, inside a frame; a surface table has no frame, and the
    /// column of surface past the bar read as the table running on past its
    /// own edge.
    func trailingPadding(_ environment: EnvironmentValues, showsBar: Bool) -> Int {
        showsBar && environment.tableStyle.builtInChrome == .surface ? 0 : Self.containerPadding.trailing
    }

    /// The padding the container is drawn with: none either side, the header and
    /// the rows drawing the cells there themselves (`TableRowInset`,
    /// `TableTrailingInset`) — ``trailingPadding(_:showsBar:)`` of them after
    /// each line.
    var drawnPadding: EdgeInsets {
        var padding = Self.drawnContainerPadding
        padding.trailing = 0
        return padding
    }

    /// The container the header and rows are drawn in: bordered, or not, as
    /// the table style says.
    func containerStyle(_ environment: EnvironmentValues) -> ContainerStyle {
        ContainerStyle(
            showHeaderSeparator: true, showFooterSeparator: false,
            hasBorder: borderWidth(environment) > 0,
            // The rows keep a selection to themselves; the box is the table's.
            keepsSelectionInside: false)
    }

    /// The style's own body, when the table style in force is not one of the
    /// built-in ones: a custom style draws the table — or not — through
    /// ``TableStyle/makeBody(configuration:)``, as in SwiftUI.
    func customStyle(_ environment: EnvironmentValues) -> (any TableStyle)? {
        let style = environment.tableStyle
        return style.builtInChrome == nil ? style : nil
    }

    /// Whether this table has a selection binding — the only thing that can
    /// ever put a mark in the gutter.
    private var hasSelection: Bool { singleSelection != nil || multiSelection != nil }

    /// The cells this table's rows open with, before the first column:
    /// ``selectionGutterWidth`` when a mark could appear there, none when it
    /// could not. See ``RowSelectionIndicator/isReserved(hasSelection:environment:)``.
    func selectionGutter(_ environment: EnvironmentValues) -> Int {
        RowSelectionIndicator.isReserved(hasSelection: hasSelection, environment: environment)
            ? Self.selectionGutterWidth : 0
    }

    /// Populated-state snapshot the mouse handler needs.
    struct PopulatedRenderState {
        let handler: ItemListHandler<Value.ID>
        let focusID: String
        let visibleRange: Range<Int>
        /// One when this frame drew an "N more above" line, zero otherwise —
        /// each path answering with the condition it actually drew by.
        ///
        /// Only the scrollbar's region needs it (see `attachMouseHandlers`);
        /// the bands carry the same offset for everything else.
        let scrollOffsetAbove: Int
        /// Where every drawn entry landed, in ``ItemListHandler/DrawnBand``'s
        /// space — lines from the interior's first CONTENT line, indicator and
        /// overscroll slide already in.
        ///
        /// The frame's ONE answer to "what is on this line": the hit-test
        /// closure maps a click through it, the keyboard cursor's marker takes
        /// its rectangle from it, and the handler is handed the same array for
        /// the drag to resolve against. `_ListCore` has always worked this way
        /// (`visibleRowYRanges`); `Table` re-derived it from `visibleRange`,
        /// per-row heights and a live "is an indicator drawn?" predicate, and
        /// the predicate did not match the one the rows were drawn by.
        var drawnBands: [ItemListHandler<Value.ID>.DrawnBand]
        /// Whether a scrollbar column was drawn — by either layout path. Drives
        /// the bar's mouse handler in `attachMouseHandlers`.
        var hasScrollbar = false
        /// The column of the rows' lines a bar drawn OVER them starts at
        /// (`.scrollIndicatorPlacement(.overContent)`, for the pointer, the
        /// table not holding the focus), where
        /// its mouse handler goes; `nil` for a bar beside them, or none.
        var overlaidScrollbarColumn: Int?
        /// The column of the rows' lines a bar drawn BESIDE them starts at,
        /// where its mouse handler goes; `nil` for a bar drawn over them, or none.
        var besideScrollbarColumn: Int?

        /// This frame's column widths and row width — enough to re-render any
        /// row on demand, which is how a ``RowReorderFeedback/cursor`` drag gets
        /// its floating preview.
        ///
        /// Deliberately NOT the row line as drawn: that line is styled for the
        /// grid it sits in (selection background, padding out to the interior
        /// width, the scrollbar's column beside it), and floating it painted
        /// over the scrollbar and the right border. What rides the pointer is
        /// the row as its own object — the contract `_ListCore` already keeps by
        /// floating the row's own content buffer.
        var columnWidths: [Int] = []
        var rowContentWidth = 0

        /// The visible width of every line the rows were drawn in, where they
        /// are known to be one: so the content need not measure each line again
        /// (``filled(_:toRows:knownWidth:)``). `nil` where it is not known.
        var uniformLineWidth: Int?

        /// The header's gesture for the frame (``attachHeaderHandlers(to:context:state:mouseDispatcher:focusManager:)``),
        /// with which the table's own handler takes the gaps between the
        /// titles — `nil` for a table with no header, and until the header's
        /// handlers are attached.
        var headerGesture: _TableHeaderGesture?

        /// The lines, in ``drawnBands``' space, on which a row's cells start:
        /// where a tree's disclosure triangle is drawn, in a table of rows of
        /// several lines (``firstCellLines(_:layout:handler:lineCount:context:)``).
        /// `nil` where every row is one line, or the table is no tree.
        var firstCellLines: Set<Int>?
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        // In a navigation stack's covered root, no rows, their state, the
        // scroll position and the selection kept for the pop (A-NAVHIDDEN-1 (b)).
        if context.drawsNoLazyRows() { return FrameBuffer() }
        // Compact, the columns it keeps at this width, once prepared: pulled
        // or drawn whole, it draws those.
        if isPrepared, let fitted = compactlyFittedToDraw(context) { return fitted.renderToBuffer(context: context) }
        // Pulled, a band of its lines (`renderPulled(context:)`), once prepared.
        if isPrepared {
            return (renderPulled(context: context) ?? drawn(context: context)).drawnDisabled(if: isDisabled(in: context))
        }
        // The table as the app wrote it, unprepared, marks what it hands back,
        // however a prepared copy of it drew it.
        var buffer = RenderObservation.observingBodyClosure(of: Self.self, context: context) { drawn(context: context) }
        buffer.markDividerEdge(ofTableIn: context)
        return buffer.drawnDisabled(if: isDisabled(in: context))
    }

    func drawn(context: RenderContext) -> FrameBuffer {
        var context = RowSelectionIndicator.resolvingForTable(context)
        Self.claimCellText(in: &context)
        if let style = customStyle(context.environment) {
            return style.makeBuffer(configuration: TableStyleConfiguration(table: AnyView(self)), context: context)
        }
        if let prepared = prepared(context) { return prepared.renderToBuffer(context: context) }
        context = Self.placingScrollIndicators(context, focusID: focusID)
        // Where the columns do not fit, the window of them is drawn in this.
        let unsurfacedContext = context
        // `.tableStyle(.surface)`: everything below is drawn on the table's own
        // surface — a field in a cell steps off it, a stripe tints over it — and
        // the finished buffer is painted with it at the end. Taken AFTER the
        // prepared table hands over, which renders in this same context and
        // would otherwise lift its surface off this one's.
        let surface: CollectionSurface?
        (context, surface) = CollectionSurface.drawing(context, when: context.environment.tableStyle.builtInChrome == .surface)
        let palette = context.environment.palette
        let stateStorage = context.requiredStateStorage
        // The enabled selection scopes filed before the cells are drawn: any
        // filed after are the cells' own (see `fileSelectableRows`).
        let scopesBefore = context.environment.mouseEventDispatcher?.enabledSelectionScopeCount ?? 0

        // Rows beyond the viewport are skipped, not gone: retain their state
        // (see StateStorage.retainSubtree). Render path only, per the
        // measure-side-effect rule.
        if !context.isMeasuring { stateStorage.retainSubtree(context.identity) }

        // Calculate available width inside container (subtract border + padding).
        let gutter = selectionGutter(context.environment)

        let rowArea = max(1, context.availableHeight - chromeLines(context.environment))
        let isMultiLine = usesMultiLineLayout
        let wantsScrollbar = drawsVerticalScrollbar(rowArea: rowArea, gutter: gutter, context: context)
        let innerWidth = innerWidth(context.availableWidth, context.environment, showsBar: wantsScrollbar)
        let contentInnerWidth = max(1, innerWidth - (wantsScrollbar ? context.environment.scrollbarWidth : 0))
        // The columns stop short of the bar by the spacing; the rows' fills do
        // not (`View.scrollbarSpacing(_:)`).
        let columnsWidth = max(1, contentInnerWidth - context.environment.rowScrollbarSpacing(showsBar: wantsScrollbar))

        // Columns that do not fit: the window of them on screen, drawn over
        // the line the horizontal scrollbar takes.
        guard let columnWidths = try? plainColumnWidths(
            availableWidth: columnsWidth, spacing: columnSpacing, gutter: gutter, context: context)
        else {
            let laidOut = overflowingLayout(unsurfacedContext)
            return laidOut.table.drawn(context: laidOut.context)
        }

        var contentLines: [String]
        var contentRuns: [AnimatedCellRun] = []
        var contentClaims: [OpacityRegion] = []
        /// What the drawn rows' view cells registered, in the content lines'
        /// coordinates — see ``_TableRowPayload``.
        var contentPayload = _TableRowPayload()
        var renderState: PopulatedRenderState?
        if data.isEmpty {
            (contentLines, contentPayload, contentClaims) = emptyContent(
                columnWidths: columnWidths, rowArea: rowArea, innerWidth: innerWidth, context: context)
            // Empty is a state, not an absence: the table still occupies its
            // frame, so it is still the thing under the pointer, still
            // clickable, still focusable, and still somewhere a drag can be
            // dropped. All of that hangs off this state — without it the table
            // contributed no hit region at all and a drag over it resolved
            // nothing. Same fix as `_ListCore`'s.
            renderState = emptyRenderState(
                context: context, stateStorage: stateStorage, contentHeight: rowArea)
        } else {
            let result =
                wantsScrollbar && !isMultiLine
                ? buildScrollbarContent(
                    context: context, stateStorage: stateStorage, palette: palette,
                    columnWidths: columnWidths, contentInnerWidth: contentInnerWidth)
                : buildPopulatedContent(
                    context: context, stateStorage: stateStorage, palette: palette,
                    columnWidths: columnWidths, showsScrollbar: wantsScrollbar, innerWidth: innerWidth)
            contentLines = result.lines
            contentRuns = result.runs
            contentClaims = result.claims
            contentPayload = result.payload
            renderState = result.state
        }

        if let drawn = renderState?.visibleRange { noteDrawnRows(drawn, stateStorage: stateStorage, context: context) }
        fadeAndGlideRows(
            &renderState, lines: &contentLines, runs: &contentRuns, claims: &contentClaims, payload: &contentPayload,
            widths: (innerWidth, contentInnerWidth, besideBar: wantsScrollbar), context: context)

        // The header, once the rows have said which column the keyboard has
        // picked (``ItemListHandler/columnFocus``), which it draws picked out.
        let header = renderHeader(
            columnWidths: columnWidths, gutter: gutter, palette: palette, context: context, picking: renderState?.handler,
            emphasised: surface != nil)
        var headerLine = header.text
        if wantsScrollbar {
            // Pad the header to the full inner width so it aligns with the rows
            // (whose last column is the scrollbar); the cell above the bar is blank.
            headerLine += String.spaces(max(0, innerWidth - headerLine.strippedLength))
        }

        // A table that was GIVEN a height fills it. `hasExplicitHeight` is
        // documented on ``RenderContext/withAvailableHeight(_:)`` as the flag by
        // which "child views (like List) know to expand to fill the available
        // height", and `Table` was the one row view that did not keep it:
        // `Table(threeRows).frame(height: 12)` drew a six-line bordered box with
        // six blank lines beneath it. On the Example's Emoji page, where a filter
        // narrows 1,212 rows to one, the box collapsed from twenty lines to three
        // on a keystroke and jumped the page under the cursor.
        //
        // Padded to the width the rows already have, so the box's width cannot
        // move either — a wider blank line would widen the container, a narrower
        // one is fine but says nothing.
        //
        // An unframed table in a `VStack` reaches none of this and still hugs,
        // which is what it wants.
        let (filledLines, filledWidths) = Self.filled(
            contentLines, toRows: context.hasExplicitHeight ? rowArea : nil,
            knownWidth: renderState?.uniformLineWidth)
        var rows = _TableDrawnRows(lines: filledLines, runs: contentRuns, claims: contentClaims, payload: contentPayload)
        var rowWidths = filledWidths
        let horizontalBarLength = drawHorizontalScrollbar(
            on: &rows, widths: &rowWidths, gutter: gutter, besideBarAt: wantsScrollbar ? contentInnerWidth : nil,
            state: renderState, context: context)

        let container = ContainerView(
            title: nil,
            style: containerStyle(context.environment),
            padding: drawnPadding
        ) {
            // `.leading`: the header sits left, over its columns. A focused/selected
            // row or a scroll indicator must never be wider than the other lines, or
            // this VStack would centre the narrower header over them — so those are
            // padded to the same content width (see `contentWidth` below), not to the
            // full interior, keeping every line the same width.
            VStack(alignment: .leading, spacing: 0) {
                _TableHeaderView(
                    line: headerLines(context.environment) > 0 ? headerLine : nil,
                    claims: header.claims,
                    trailingCells: trailingPadding(context.environment, showsBar: wantsScrollbar))
                _TableContentView(
                    lines: rows.lines, lineWidths: rowWidths, runs: rows.runs, claims: rows.claims,
                    payload: rows.payload, trailingCells: trailingPadding(context.environment, showsBar: wantsScrollbar))
            }
        }
        var buffer = render(container, on: surface, context: context)

        if let state = renderState {
            // The cells' regions are the only ones the container carries up, and
            // they go back on LAST: above the table's own catch-all, its cursor
            // marker and a draggable row's handle, so a control in a cell takes
            // the press before anything the row registered — and a region that
            // declines it (a context-menu trigger declines a left click) passes
            // it on down to the row.
            let cellRegions = buffer.hitTestRegions
            buffer.hitTestRegions.removeAll()
            attachMouseHandlers(to: &buffer, context: context, state: state, scopesBefore: scopesBefore)
            buffer.hitTestRegions += cellRegions
            attachHorizontalScrollbarHandler(
                to: &buffer, length: horizontalBarLength, gutter: gutter, state: state, context: context)
            // The pointer's coming and going, for indicators drawn over the
            // rows — in front of every region the table and its cells filed,
            // the horizontal scrollbar's too, or the first of them under the
            // pointer would hide it, and the bar with it.
            if !isDisabled(in: context) { buffer.observePointerForOverlaidIndicators(of: state.handler, context: context) }
            presentRowMenu(over: &buffer, state: state, context: context)
            presentColumnMenu(over: &buffer, state: state, context: context)
        }
        return buffer
    }
}

// MARK: - Disabled state

extension _TableCore {
    /// Whether this table is disabled, counting an ancestor's
    /// `.disabled(true)`.
    ///
    /// The same hole `_ListCore` had, for the same reason: `Table`'s concrete
    /// `disabled(_:) -> Self` overload wins overload resolution, so
    /// `Table(…).disabled(true)` sets ``isDisabled`` directly — but
    /// `VStack { Table(…) }.disabled(true)` publishes `\.isEnabled` and
    /// nothing here read it, so the table stayed focusable, selectable and
    /// sortable inside a disabled subtree. See ``_ListCore/isDisabled(in:)``.
    func isDisabled(in context: RenderContext) -> Bool {
        isDisabled || !context.environment.isEnabled
    }
}
