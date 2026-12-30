//  🖥️ TUI — A Terminal UI framework for Swift
//  _TableCore+Header.swift
//
//  Created by LAYERED.work
//  License: MIT

import Foundation
import TUIFoundation
import TUILists

extension _TableCore {
    // MARK: - Header Rendering

    // Probe: `Tools/SwiftUIProbes/Foreground style on controls (FGSWEEP)/fgsweep.out`.
    /// The titles are drawn in the ``View/foregroundStyle(_:)-(S)`` in force,
    /// as the cells are and as SwiftUI's header is (measured on macOS 15.8):
    /// one colour, a ramp's representative. Without one, the palette's tier.
    /// Only a style the app stated (``EnvironmentValues/statedForegroundStyle``),
    /// as every control's own drawing reads it: a container's default for the
    /// text it holds, such as a grouped form value's secondary tier, greys the
    /// cells' text and leaves the titles their own colour.
    ///
    /// - Parameter emphasised: Whether the titles take the primary ink rather
    ///   than the secondary — under `.tableStyle(.surface)`, whose header is a
    ///   step stronger.
    func renderHeader(
        columnWidths: [Int], gutter: Int, palette: any Palette, context: RenderContext,
        picking handler: ItemListHandler<Value.ID>? = nil, emphasised: Bool = false
    ) -> ClaimingRow {
        let ink =
            context.environment.statedForegroundStyle?.representative.resolve(with: palette)
            ?? (emphasised ? palette.foreground : palette.foregroundSecondary)
        let pickedColumn = handler.flatMap(pickedColumn)
        // Through `ClaimingRow` so the header's own colour states its opaque spelling
        // and sends its alpha up as a region. `foregroundSecondary` is a re-spelling of
        // the palette's foreground and carries its alpha, so a faded theme reaches here
        // — and the row is what knows which columns each cell occupies, gutter and
        // spacing included. Adjacent cells owe one alpha, so it coalesces to a single
        // rectangle across the titles.
        var row = ClaimingRow()
        row.skip(cells: gutter)
        for (offset, index) in columns.indices.enumerated() where offset < columnWidths.count {
            if offset > 0 { row.skip(cells: columnSpacing) }
            let column = columns[index]
            let width = columnWidths[offset]
            if offset != pickedColumn, let styled = styledHeaderCell(column, width: width, ink: ink, context: context) {
                row.append(contentsOf: styled)
                continue
            }
            let aligned = alignText(
                headerTitle(for: column, fittingWidth: width),
                width: width,
                alignment: column.alignment,
                truncationMode: column.truncationMode
            )
            guard offset == pickedColumn else {
                row.append(aligned, cells: width, ink: ink, bold: true)
                continue
            }
            // The picked column: the still fill a selected row wears, in the
            // palette's own colours — or the pair reversed where the fill
            // cannot be measured — so it reads as chosen, as a row in hand
            // does, rather than as a header that is merely focused.
            switch palette.selectedRowFill().stillFill {
            case .fill(let field):
                row.append(aligned, cells: width, ink: palette.foreground, field: field, bold: true)
            case .reversed(let ink, let field), .reversingPulse(_, _, let ink, let field):
                row.append(aligned, cells: width, ink: ink, field: field, bold: true, inverted: true)
            case .pulse(_, let bright):
                row.append(aligned, cells: width, ink: palette.foreground, field: bright, bold: true)
            }
        }
        return row
    }

    /// The header cell of a column whose title key's Markdown styles some of
    /// it (``_TableColumnSpec/styledTitle``): the key drawn as a `Text` of it
    /// draws, in the header's `ink` and bold as every title is, with the sort
    /// indicator after it and placed by the column's alignment in `width`
    /// cells — or `nil` where it has no styles, where it does not fit whole,
    /// which the words then draw cut, and where words are spelled in ASCII,
    /// which the words already are.
    private func styledHeaderCell(
        _ column: _TableColumnSpec<Value>, width: Int, ink: Color, context: RenderContext
    ) -> ClaimingRow? {
        guard let styled = column.styledTitle, !context.textSpelling.isASCII else { return nil }
        let drawn = TUIView.renderToBuffer(styled.bold().foregroundStyle(ink), context: context)
        let suffix = sortModel != nil && column.sortComparator != nil ? " " + sortIndicator(for: column) : ""
        let used = drawn.width + suffix.strippedLength
        guard drawn.height == 1, let line = drawn.lines.first, used <= width else { return nil }
        let lead = column.alignment.childOffset(childWidth: used, in: width)
        var cell = ClaimingRow()
        cell.skip(cells: lead)
        cell.appendFinished(line, cells: drawn.width)
        cell.claims += drawn.opacityRegions.map {
            var region = $0
            region.offsetX += lead
            return region
        }
        if !suffix.isEmpty { cell.append(suffix, cells: suffix.strippedLength, ink: ink, bold: true) }
        cell.skip(cells: width - used - lead)
        return cell
    }

    /// A column's header text, with the sort indicator when the table sorts.
    ///
    /// Every SORTABLE column reserves the indicator's width, not just the one
    /// being sorted by: a slot that appeared and disappeared would re-measure
    /// `.fit` columns on every click, so the table would change width as you
    /// sorted it. Columns that cannot sort — and every column of a table with
    /// no `sortOrder` binding — reserve nothing, so an existing table renders
    /// exactly as it did.
    ///
    /// - Parameter width: The cells the header cell will actually get, when the
    ///   caller is about to draw it. Omit it (the measuring path) for the
    ///   natural width, which ALWAYS reserves the slot — that reservation is
    ///   what keeps a column from resizing when you sort it.
    ///
    /// Passing the width changes two things, both about what is DRAWN rather
    /// than how wide the column is:
    ///
    /// - An unsorted column draws its bare title, with no trailing blank. The
    ///   slot is still reserved in the width, but padding the text into it
    ///   pushed a `.trailing` header two cells off its column's right edge —
    ///   misaligning the common case (no sort on this column) to reserve room
    ///   for the rare one. The text shifts left when an arrow actually appears.
    /// - When there is an arrow and the column is too narrow for both, the TITLE
    ///   gives way first: `Tra… ▼`, not `Track…`. The arrow is the part you
    ///   cannot reconstruct by guessing, and one that vanishes exactly when the
    ///   table is cramped hides which column you just sorted by.
    func headerTitle(for column: _TableColumnSpec<Value>, fittingWidth width: Int? = nil)
        -> String
    {
        guard sortModel != nil, column.sortComparator != nil else { return column.title }
        let indicator = sortIndicator(for: column)
        let suffix = " " + indicator
        guard let width else { return column.title + suffix }
        guard indicator != Self.noSortIndicator else {
            return column.title.truncatedToWidth(width, mode: column.truncationMode)
        }
        let room = width - suffix.strippedLength
        // Narrower than the indicator's own slot: drop the separating space and
        // the title, and keep the arrow alone. Truncating `suffix` here would
        // keep the SPACE and lose the arrow, which is the wrong end.
        guard room > 0 else { return indicator.truncatedToWidth(width, mode: .tail) }
        return column.title.truncatedToWidth(room, mode: column.truncationMode) + suffix
    }

    /// What ``sortIndicator(for:)`` returns for a sortable column that is not
    /// the one being sorted by — a blank the width calculation still reserves.
    private static var noSortIndicator: String { " " }

    /// `▲` / `▼` for the column the rows are currently ordered by, a space for
    /// any other sortable column.
    ///
    /// Only the PRIMARY comparator is marked. Later ones in the sort order are
    /// real — they break the primary's ties — but marking them would say the
    /// rows are ordered by them, which they are not, and macOS marks one too.
    private func sortIndicator(for column: _TableColumnSpec<Value>) -> String {
        guard let comparator = column.sortComparator,
            let order = sortModel?.primaryOrder(comparator)
        else { return Self.noSortIndicator }
        return order == .forward ? "▲" : "▼"
    }

    /// The x range each column's header occupies within the table's buffer,
    /// paired with the column's index.
    ///
    /// Derived from the same widths and spacing `renderHeader` lays the titles
    /// out with, so a click lands on the title it is under. `originX` is where
    /// the header line starts inside the buffer: past the border and the
    /// container's padding, then past the indicator indent.
    func headerColumnRanges(
        columnWidths: [Int], originX: Int, gutter: Int
    ) -> [(Int, Range<Int>)] {
        var ranges: [(Int, Range<Int>)] = []
        ranges.reserveCapacity(columnWidths.count)
        var x = originX + gutter
        for (index, width) in zip(columnWidths.indices, columnWidths) {
            ranges.append((index, x..<(x + width)))
            x += width + columnSpacing
        }
        return ranges
    }

    /// Which column the rows are currently ordered by, or `nil` when the sort
    /// order is empty or names a key path no column carries.
    ///
    /// The same predicate `sortIndicator(for:)` draws the arrow from, so the
    /// arrow and the chords cannot disagree about which column is primary.
    var primarySortColumnIndex: Int? {
        guard let sortModel else { return nil }
        return allColumns.firstIndex { column in
            column.sortComparator.flatMap(sortModel.primaryOrder) != nil
        }
    }

    /// The keyboard half of the header click, handed to the handler each frame
    /// (see `ItemListHandler.onSort`).
    ///
    /// `.sortNextColumn` runs `toggleSort(column:)` on the next sortable column,
    /// and `.sortPreviousColumn` on the one before, wrapping — with exactly ONE sortable column that is the primary itself,
    /// so the chord flips its direction, precisely as clicking the one clickable
    /// header twice does. `.reverseSortOrder` runs it on the primary, which
    /// reverses it, and does nothing while the sort order is empty: there is no
    /// direction to reverse yet, and Ctrl-S establishes one.
    ///
    /// `nil` — leaving both chords to the app — for a table with no `sortOrder`
    /// binding or no sortable column, which is exactly when no header takes a
    /// click either.
    ///
    /// Among every column the table shows, on screen or scrolled out of it
    /// (``allColumns``), and the column it sorts by is scrolled into sight
    /// (``TableHorizontalScroll/pendingReveal``).
    func sortKeyAction(revealingIn handler: ItemListHandler<Value.ID>) -> ((RowAction) -> Void)? {
        // NOT a convenience ordering: the binding is tested first, and with
        // `contains(where:)` rather than a `filter`, because this property runs
        // on every pass of every table — measure passes included, which is why
        // `viewportHeight` above is gated on `isMeasuring`. Building the index
        // list here charged an array allocation per pass to tables that have no
        // `sortOrder` binding at all, which is most of them.
        let columns = allColumns
        guard sortModel != nil, columns.contains(where: { $0.sortComparator != nil })
        else { return nil }
        return { [weak handler] action in
            // Walked when a key actually arrives rather than once per pass: a
            // keystroke is rare and this allocates. Non-empty, per the guard.
            let sortable = columns.indices.filter { columns[$0].sortComparator != nil }
            let index: Int?
            switch action {
            case .sortNextColumn:
                let current = primarySortColumnIndex
                index = current.flatMap { c in sortable.first { $0 > c } } ?? sortable.first
            case .sortPreviousColumn:
                let current = primarySortColumnIndex
                index = current.flatMap { c in sortable.last { $0 < c } } ?? sortable.last
            case .reverseSortOrder:
                index = primarySortColumnIndex
            // The handler passes only the two sort actions; every other row verb
            // is the handler's own business. Written out rather than defaulted so
            // the next `RowAction` has to be answered here too.
            case .selectAll, .deselectAll, .extendSelection, .pickUpRow, .placeRow, .cancelMove,
                .customizeColumns,
                .moveRowUp, .moveRowDown, .moveRowToTop, .moveRowToBottom,
                .moveRowPageUp, .moveRowPageDown, .revealLeadingSwipeActions, .revealTrailingSwipeActions:
                index = nil
            }
            guard let index else { return }
            toggleSort(column: columns[index])
            handler?.horizontalScroll?.pendingReveal = columns[index].columnKey
        }
    }

    /// Applies a click on `column`'s header to the bound sort order.
    ///
    /// Clicking the column already sorted by flips its direction; clicking any
    /// other sortable column makes it the primary sort, ascending, and pushes
    /// what was there down behind it — so the previous sort survives as the
    /// tie-break, which is what a macOS table does and what makes a two-key
    /// sort reachable by clicking two headers in turn.
    func toggleSort(column: _TableColumnSpec<Value>) {
        guard let sortModel, let comparator = column.sortComparator else { return }
        sortModel.toggle(comparator)
    }
}

// MARK: - Column customization gestures

/// One header gesture in flight: what a drag over the header needs to keep
/// between its reports, and where the frame drew the header. Made each frame
/// and captured by that frame's header handlers — the titles' and the
/// table's own, which takes the gaps — so the press's handler, which the
/// dispatcher keeps for the rest of its gesture, keeps the press's.
@MainActor
final class _TableHeaderGesture {
    /// What gives the table the focus, as a click anywhere on it does, and
    /// the table's focus identifier: stored, where a closure doing the same
    /// was an allocation of its own on every frame of every table.
    let focusManager: FocusManager?
    let focusID: String

    /// The header's line in the table's cells.
    let line: Int

    /// Where the first title starts on ``line``, past the border, the
    /// container's padding and the selection gutter.
    let titlesX: Int

    /// The frame's column widths, and the widest a column may be made — its
    /// row content's width: where the gaps between the titles are, and how
    /// far a drag on one may take its column.
    let columnWidths: [Int]
    let widest: Int

    /// Opens the column menu at a press, on a column (by identifier) or none,
    /// at a cell; `nil` for a table with no customisation binding.
    let openMenu: ((String?, Int, Int) -> Void)?

    /// Where a resize drag was pressed, in the table's columns.
    var pressX = 0

    /// The column's width when the resize drag was pressed.
    var startWidth = 0

    /// Where the column a resize drag was pressed on takes its width, `nil`
    /// but between a press on a gap and its release.
    var resizing: _TableColumnResizer?

    /// Whether the drag has moved a column — then its release sorts nothing.
    var moved = false

    /// The cells the titles span on ``line``, from the first title's first
    /// to the last title's last, `spacing` apart: what a table that scrolls
    /// sideways shows of its columns.
    func titlesBand(spacing: Int) -> Range<Int> {
        let width: Int = columnWidths.reduce(0, +) + spacing * max(0, columnWidths.count - 1)
        return titlesX..<(titlesX + max(1, width))
    }

    init(
        focusManager: FocusManager?, focusID: String, line: Int, titlesX: Int, columnWidths: [Int], widest: Int,
        openMenu: ((String?, Int, Int) -> Void)?
    ) {
        self.focusManager = focusManager
        self.focusID = focusID
        self.line = line
        self.titlesX = titlesX
        self.columnWidths = columnWidths
        self.widest = widest
        self.openMenu = openMenu
    }

    /// Gives the table the focus, as a click anywhere on it does.
    func focus() {
        focusManager?.focus(id: focusID)
    }
}

/// Where a column a user resizes takes its width, and the widths it may
/// take: `width` reads the one set, `nil` while none is, and `set` sets one.
struct _TableColumnResizer {
    let bounds: ClosedRange<Int>
    let width: () -> Int?
    let set: (Int) -> Void
}

extension _TableCore {
    /// `lines`, padded with blank lines as wide as the widest to `rows` where
    /// that is more, and each line's visible width — measured once, here: the
    /// content view sizes itself and builds its buffer from these rather than
    /// measuring every line again for each. `knownWidth` is every line's width,
    /// where the rows' drawing already knows it is one, and saves measuring.
    static func filled(_ lines: [String], toRows rows: Int?, knownWidth: Int? = nil) -> (lines: [String], widths: [Int]) {
        let widths = knownWidth.map { Array(repeating: $0, count: lines.count) } ?? lines.map(\.strippedLength)
        // Debug builds (every test) check the shortcut against the measure it
        // saves; a release build trusts it.
        assert(
            knownWidth == nil || lines.allSatisfy { $0.strippedLength == knownWidth },
            "a table's lines are not all \(knownWidth ?? 0) wide: \(lines.map(\.strippedLength))")
        guard let rows, lines.count < rows else { return (lines, widths) }
        let padWidth = widths.max() ?? 0
        let blanks = rows - lines.count
        return (
            lines + Array(repeating: String.spaces(padWidth), count: blanks),
            widths + Array(repeating: padWidth, count: blanks)
        )
    }
}

// MARK: - Table Header View

/// Simple view that renders the header line.
struct _TableHeaderView: View, Renderable {
    /// The header line, or `nil` when the headers are hidden — which draws no
    /// line at all, so the rows begin under the top border.
    let line: String?

    // Opacity as composition §33: `Table` and `List`, three paints per row.
    /// What the header's own colours owe, in the line's columns.
    ///
    /// The header is painted in `foregroundSecondary`, which is a re-SPELLING of the
    /// palette's foreground and carries its alpha — so a theme that fades its text
    /// fades the header, and the claim has to travel with the line rather than being
    /// derived from it later. `_TableContentView`'s twin, added for the same
    /// reason.
    let claims: [OpacityRegion]

    /// The cells after the line, as the rows draw them (`TableTrailingInset`).
    var trailingCells = 0

    var body: Never {
        fatalError("_TableHeaderView renders via Renderable")
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        guard let line else { return FrameBuffer(lines: []) }
        // The leading inset cell and the trailing ones, as the rows draw them
        // (`TableRowInset`, `TableTrailingInset`).
        let inset = TableRowInset.inset(line)
        let width = line.strippedLength + 1
        var buffer = FrameBuffer(lines: [TableTrailingInset.inset(inset, cells: trailingCells)])
        buffer.opacityRegions += claims.map {
            TableTrailingInset.inset(TableRowInset.inset($0), cells: trailingCells, lineWidth: width)
        }
        return buffer
    }
}

/// A fixed-size stand-in for the table's content lines, used only by the
/// analytic measure path: it reports the size the real lines would occupy
/// without building them, so measuring the table's ``ContainerView`` chrome
/// is O(chrome) instead of O(rows × cells).
struct _TableSizeStub: View, Renderable, Layoutable {
    let width: Int
    let height: Int

    var body: Never {
        fatalError("_TableSizeStub renders via Renderable")
    }

    func sizeThatFits(proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
        ViewSize.fixed(width, height)
    }

    func renderToBuffer(context: RenderContext) -> FrameBuffer {
        // Only reached if a parent measures by rendering; blank lines of the
        // reported size keep that path dimension-accurate too.
        FrameBuffer(
            lines: Array(
                repeating: String.spaces(width), count: height))
    }
}
