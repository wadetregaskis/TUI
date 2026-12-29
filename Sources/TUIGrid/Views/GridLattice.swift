//  🖥️ TUI — A Terminal UI framework for Swift
//  GridLattice.swift
//
//  The columns and rows a grid's cells decide, worked out once for the views
//  that lay cells out on a lattice.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

// MARK: - Grid Lattice

// Probe: Tools/SwiftUIProbes/Grid narrower than its columns/h45.out, case E. Owner, 2026-11-28, H45-SPAN (a):
// deviation L23 in Documentation/SwiftUI parity/Deliberate deviations from SwiftUI.md.
/// A grid's column widths, row heights and per-column alignments, decided by
/// its cells.
///
/// Column widths come from the single-column cells alone. A spanning cell that
/// needs more than the columns it covers grows them by what it needs past
/// them, in equal shares, as SwiftUI's grid does (measured: a 36-wide span
/// over two columns of 1 makes them 17½ and 17½). In whole cells
/// the cell a division leaves goes to the first of them, as a lazy grid's
/// track shares do (``GridItem``), so those are 18 and 17. A row that spans
/// the whole grid (a child that is not in any row, such as a `Divider` between
/// rows) belongs to no column; it grows every column the same way, only if the
/// grid would otherwise be narrower than it (12⅔, 10⅔ and 10⅔ for 36 over
/// columns of 3, 1 and 1; here 13, 11 and 10).
///
/// Those are the columns' own widths. Offered another width, the columns share
/// it as a row's children do (``fit(toWidth:grows:rows:minimum:measure:)``),
/// and a column a spanning cell or a full-width child widened is asked what
/// that cell needs as well as what its own cells do.
///
/// That is a deliberate deviation from SwiftUI, which deals a squeezed grid's
/// columns equal shares and gives a spanning cell only the sum of its columns'
/// shares, leaving unused what a narrow column does not need (23 wide at 30
/// where TUI is 28).
struct GridLattice {
    /// One cell, as the lattice needs it.
    struct Cell {
        /// How many columns the cell spans, at least 1.
        let span: Int
        /// The cell's size at an unspecified proposal.
        let size: ViewSize
        /// The column alignment the cell sets for its column, if any.
        let columnAlignment: HorizontalAlignment?
        /// The axes on which the cell does not size its column or row.
        let unsizedAxes: Axis.Set

        // Probe: Tools/SwiftUIProbes/Grid narrower than its columns/h76.out, case A. Owner's ruling
        // H76-UNSIZED (a), 2026-11-28: deviation L22 in Documentation/SwiftUI parity/Deliberate deviations
        // from SwiftUI.md.
        /// The width the cell asks its columns for: none, when it is unsized
        /// horizontally.
        ///
        /// - Note: Offered no width, too, where SwiftUI's grid lets such a
        ///   cell size its column after all (a grid 13 wide where TUI's is 4):
        ///   TUI's filling cells answer the whole width when offered none, so
        ///   matching would widen every grid in a stack holding a filling cell
        ///   to the screen. A deliberate deviation from SwiftUI.
        var sizingWidth: Int { unsizedAxes.contains(.horizontal) ? 0 : size.width }

        /// The height the cell asks its row for: none, when it is unsized
        /// vertically.
        var sizingHeight: Int { unsizedAxes.contains(.vertical) ? 0 : size.height }
    }

    /// One row of cells.
    struct Row {
        let cells: [Cell]
        /// Whether this row is one child spanning every column.
        let spansFullWidth: Bool
    }

    /// Each column's width.
    private(set) var columns: [Int] = []

    /// Each row's height.
    private(set) var heights: [Int] = []

    /// The alignment a cell set for each column, by column index — the first
    /// cell the walk meets wins.
    private(set) var columnAlignment: [Int: HorizontalAlignment] = [:]

    /// Whether each column holds a cell that fills it: one that sizes the
    /// column (a single-column cell in a row, not unsized horizontally) and is
    /// flexible in width, such as `.frame(maxWidth: .infinity)`.
    private(set) var fills: [Bool] = []

    // Probe: Tools/SwiftUIProbes/Grid narrower than its columns/h76.out, case B. Hunt 11-20, SCROLL-8.
    /// Whether a column fills, so the grid takes the width it is offered past
    /// its columns' own — the flexibility it reports to its container, as
    /// SwiftUI's does (measured: beside a 3-wide view in 40, such a grid is
    /// 37).
    var hasFillingColumn: Bool { fills.contains(true) }

    /// A cell that made the columns it covers wider than their single-column
    /// cells ask: a spanning cell (Pass B) or a child spanning the whole grid
    /// (Pass C).
    struct Widener {
        let cell: CellIndex
        /// The first column the cell covers.
        let first: Int
        /// The last column it covers: the one a squeezed grid deals its need
        /// to (``fit(toWidth:grows:rows:minimum:measure:)``).
        let last: Int
        /// What the cell added to its columns between them
        /// (``share(of:among:at:)`` each), or 0 for a full-width child no
        /// wider than another that did the widening.
        let extra: Int
    }

    /// The cells that widened a column, so a squeezed grid asks them what
    /// they need at the width their columns get
    /// (``fit(toWidth:grows:rows:minimum:measure:)``). Nearly always empty.
    private(set) var wideners: [Widener] = []

    /// Each column's width from its single-column cells alone, before a
    /// widener grew it: what a squeezed grid's column holds of its own once
    /// the span's share is taken out again. Kept only where there is a
    /// widener; empty otherwise.
    private var ownColumns: [Int] = []

    /// The columns between cells.
    let horizontalSpacing: Int

    /// A grid's columns between cells when it states none: one, because a
    /// column gap of zero runs adjacent text together.
    static let defaultHorizontalSpacing = 1

    /// A grid's blank lines between rows when it states none: none, because
    /// rows are already separated by being different lines.
    static let defaultVerticalSpacing = 0

    /// The lattice `rows` decide, with `horizontalSpacing` columns between
    /// neighbouring cells.
    ///
    /// A negative `horizontalSpacing` is held at zero: columns do not overlap.
    /// SwiftUI's would, a later column over an earlier one, as a negative row
    /// spacing overlaps here (``rowTops(spacing:)``); for columns that reaches
    /// the spanning cells' widths, the distribution and every column origin,
    /// and is not built. Unheld, the lattice reported a width short by the
    /// overlap and drew nothing at all once that went below zero.
    init(rows: [Row], horizontalSpacing: Int) {
        self.horizontalSpacing = max(0, horizontalSpacing)

        // The widest child that spans the whole grid, which belongs to no
        // column — see Pass C.
        var fullWidthNeed = 0
        var fullWidthCells: [(cell: CellIndex, width: Int)] = []

        // Pass A: single-column cells set their column's width.
        for (rowIndex, row) in rows.enumerated() {
            var height = 0
            var index = 0
            for (cellIndex, cell) in row.cells.enumerated() {
                height = max(height, cell.sizingHeight)
                widen(to: index + cell.span)
                // `span == 1` is not enough on its own. A child that is not in
                // a row arrives here as a one-cell row with span 1, and the
                // render draws it at `x: 0` across the FULL width — it is not
                // in column 0, so its width must not become column 0's. It
                // did, which pushed every other column right by the
                // difference: two short cells beside a sentence put the second
                // column a sentence-width away. Pass B already excludes these
                // rows; Pass A is where it was missed.
                if cell.span == 1 && !row.spansFullWidth {
                    columns[index] = max(columns[index], cell.sizingWidth)
                    if cell.size.isWidthFlexible && !cell.unsizedAxes.contains(.horizontal) { fills[index] = true }
                    if let guide = cell.columnAlignment, columnAlignment[index] == nil {
                        columnAlignment[index] = guide
                    }
                }
                if row.spansFullWidth {
                    fullWidthNeed = max(fullWidthNeed, cell.sizingWidth)
                    fullWidthCells.append((CellIndex(row: rowIndex, cell: cellIndex), cell.sizingWidth))
                }
                index += cell.span
            }
            heights.append(height)
        }

        // Pass B: spanning cells grow their columns if they still overflow.
        let ownColumns = columns
        for (rowIndex, row) in rows.enumerated() where !row.spansFullWidth {
            var index = 0
            // Every cell, not just the spanning ones: a `where` on the loop
            // skips the whole body, `index += span` included, so a spanning
            // cell preceded by any ordinary one measured its width against the
            // wrong columns and grew the wrong column. The render loop advances
            // for every cell; this has to agree with it.
            for (cellIndex, cell) in row.cells.enumerated() {
                defer { index += cell.span }
                guard cell.span > 1 else { continue }
                propagateFlexibleSpan(cell, from: index)
                let covered = Self.clampedAdd(
                    columns[index..<(index + cell.span)].reduce(0, Self.clampedAdd),
                    Self.clampedMultiply(cell.span - 1, horizontalSpacing))
                if cell.sizingWidth > covered {
                    let extra = cell.sizingWidth - covered
                    spread(extra, from: index, through: index + cell.span - 1)
                    wideners.append(
                        Widener(
                            cell: CellIndex(row: rowIndex, cell: cellIndex), first: index,
                            last: index + cell.span - 1, extra: extra))
                }
            }
        }

        // Pass C: a full-width child is a cell spanning every column, so it
        // grows them when it still does not fit — exactly what Pass B does for
        // an explicit `gridCellColumns` span. Excluding it from the
        // per-column vote must not shrink the grid: the render lays it out at
        // the grid's own width, and a grid narrower than its widest child would
        // clip the child instead of moving a column.
        if fullWidthNeed > 0 {
            widen(to: 1)
            let natural = totalWidth
            let shortfall = fullWidthNeed - natural
            if shortfall > 0 {
                spread(shortfall, from: 0, through: columns.count - 1)
                // The widest child did the widening, once; the others are
                // asked what they need all the same.
                var extra = shortfall
                for (cell, width) in fullWidthCells where width > natural {
                    wideners.append(Widener(cell: cell, first: 0, last: columns.count - 1, extra: extra))
                    extra = 0
                }
            }
        }
        // Padded with the column Pass C's `widen(to: 1)` gives a grid of
        // nothing but full-width children, which no single-column cell sized.
        if !wideners.isEmpty {
            self.ownColumns = ownColumns + [Int](repeating: 0, count: columns.count - ownColumns.count)
        }
    }

    /// Marks every column covered by a width-flexible multi-column `cell` as
    /// filling when none in its span already fills.
    private mutating func propagateFlexibleSpan(_ cell: Cell, from index: Int) {
        guard cell.size.isWidthFlexible, !cell.unsizedAxes.contains(.horizontal),
            !fills[index..<(index + cell.span)].contains(true)
        else { return }
        for column in index..<(index + cell.span) {
            fills[column] = true
        }
    }

    /// Grows the columns `first` through `last` by `extra` between them.
    private mutating func spread(_ extra: Int, from first: Int, through last: Int) {
        for column in first...last {
            columns[column] += Self.share(of: extra, among: last - first + 1, at: column - first)
        }
    }

    /// The share of `extra` the column `offset` places into a run of `count`
    /// takes: equal shares, the cells a division leaves going one each to the
    /// first columns, as a lazy grid's tracks take theirs (``GridItem``).
    static func share(of extra: Int, among count: Int, at offset: Int) -> Int {
        extra / count + (offset < extra % count ? 1 : 0)
    }

    private mutating func widen(to count: Int) {
        while columns.count < count {
            columns.append(0)
            fills.append(false)
        }
    }

    /// Saturating addition clamped to `±Int.cellReach` so wide spans or large
    /// spacings never overflow `Int` (including on 32-bit platforms).
    private static func clampedAdd(_ lhs: Int, _ rhs: Int) -> Int {
        let (sum, overflow) = lhs.addingReportingOverflow(rhs)
        if overflow { return rhs >= 0 ? Int.cellReach : -Int.cellReach }
        return min(Int.cellReach, max(-Int.cellReach, sum))
    }

    /// Saturating multiplication clamped to `±Int.cellReach`.
    private static func clampedMultiply(_ lhs: Int, _ rhs: Int) -> Int {
        let (product, overflow) = lhs.multipliedReportingOverflow(by: rhs)
        if overflow { return (lhs >= 0) == (rhs >= 0) ? Int.cellReach : -Int.cellReach }
        return min(Int.cellReach, max(-Int.cellReach, product))
    }

    /// The grid's total width.
    var totalWidth: Int {
        let total: Int = columns.reduce(0, Self.clampedAdd)
        return Self.clampedAdd(total, Self.clampedMultiply(max(0, columns.count - 1), horizontalSpacing))
    }

    /// Each column's x origin, accumulated rather than divided — the integer
    /// rule recorded on `Layout`.
    var columnOrigins: [Int] {
        var origins: [Int] = []
        origins.reserveCapacity(columns.count)
        var x = 0
        for column in columns {
            origins.append(x)
            x = Self.clampedAdd(x, Self.clampedAdd(column, horizontalSpacing))
        }
        return origins
    }

    /// The width of a box spanning `span` columns from `column`, gaps
    /// included.
    func boxWidth(fromColumn column: Int, span: Int) -> Int {
        Self.clampedAdd(
            columns[column..<min(columns.count, column + span)].reduce(0, Self.clampedAdd),
            Self.clampedMultiply(span - 1, horizontalSpacing))
    }

    /// The y each row starts at, in cells.
    ///
    /// Accumulated rather than multiplied, and clamped the same way the row
    /// canvases are — a zero-height row still occupies the one line a grid
    /// gives every row. A negative `spacing` pulls a row up over the rows
    /// before it, no further than the first, as the grid's
    /// `appendVertically` draws it (`FrameBuffer.appliedGap`), and the later
    /// row is drawn on top.
    func rowTops(spacing: Int) -> [Int] {
        var tops: [Int] = []
        tops.reserveCapacity(heights.count)
        var y = 0
        for height in heights {
            y += FrameBuffer.appliedGap(spacing, after: y, before: 1)
            tops.append(y)
            y += max(1, height)
        }
        return tops
    }

    /// The grid's total height: every row at least a line, and the gaps
    /// between them — a negative one held as ``rowTops(spacing:)`` holds it,
    /// so the height is the one the grid draws, never below its last row's.
    func totalHeight(spacing: Int) -> Int {
        guard spacing < 0 else {
            return Self.clampedAdd(
                heights.reduce(0) { Self.clampedAdd($0, max(1, $1)) },
                Self.clampedMultiply(max(0, heights.count - 1), spacing))
        }
        guard let last = heights.last else { return 0 }
        return (rowTops(spacing: spacing).last ?? 0) + max(1, last)
    }

    /// Where a cell of the given size sits inside its box.
    ///
    /// Precedence matches SwiftUI: the cell's own `gridCellAnchor` beats the
    /// column's `gridColumnAlignment`, which beats the row's alignment, which
    /// beats the grid's. Each axis floors exactly once — see ``AlignmentID``.
    /// Where a cell in its column (or row) sets an explicit value for the
    /// guide that aligns it, `guided` holds the cell's place in its box on
    /// that axis, which the run of its column's (or row's) cells decides
    /// (``guideSeats(spans:spansFullWidth:rowAlignments:gridAlignment:cell:horizontalGuide:verticalGuide:)``).
    /// Takes a size rather than a buffer, because a `.gradientExtent(.subtree)`
    /// ramp has to know where a cell will land BEFORE the cell renders — and
    /// the only size available then is the measured one.
    static func placement(
        width renderedWidth: Int,
        height renderedHeight: Int,
        in box: CellRect,
        anchor: UnitPoint?,
        rowAlignment: VerticalAlignment?,
        columnAlignment: HorizontalAlignment?,
        gridAlignment: Alignment,
        guided: (x: Int?, y: Int?) = (nil, nil)
    ) -> (x: Int, y: Int) {
        if let anchor {
            // `Int(cells:)` before the clamp below: a `gridCellAnchor` of NaN
            // or 1e19 trapped `Int(_:)`, which ran first (TABLES-4).
            let dx = Int(cells: (anchor.x * Double(box.width - renderedWidth)).rounded(.down))
            let dy = Int(cells: (anchor.y * Double(box.height - renderedHeight)).rounded(.down))
            return (
                x: box.x + min(max(0, dx), max(0, box.width - renderedWidth)),
                y: box.y + min(max(0, dy), max(0, box.height - renderedHeight))
            )
        }
        let horizontal = columnAlignment ?? gridAlignment.horizontal
        let vertical = rowAlignment ?? gridAlignment.vertical
        return (
            x: box.x + (guided.x ?? horizontal.childOffset(childWidth: renderedWidth, in: box.width)),
            y: box.y + (guided.y ?? vertical.childOffset(childHeight: renderedHeight, in: box.height))
        )
    }
}

// MARK: - Fitting a Width

extension GridLattice {
    /// Where a cell is in the rows the lattice was built from: its row, and
    /// its place among that row's cells.
    struct CellIndex {
        let row: Int
        let cell: Int
    }

    // Probe: Tools/SwiftUIProbes/Grid narrower than its columns/grid.out.
    /// Shares `width` among the columns, as an `HStack` shares a row among its
    /// children, and finds each row's height at the widths its cells get.
    ///
    /// Measured:
    /// SwiftUI's `Grid` asks each cell its width offered nothing and offered
    /// everything, and deals the columns the width left, the least flexible
    /// first, each offered an equal share of what is left; a column takes its
    /// widest cell's answer. So no column is dropped: a column of text wraps (or
    /// truncates, under `lineLimit(1)`) and the grid grows taller, a rigid
    /// column keeps its width, and a column that fills takes what the others
    /// leave. That is ``LinearSpace/distribute(naturalSizes:isFlexible:available:spacing:shares:isSpacer:priorities:minimumSize:statedMinimum:sizeAt:)``,
    /// a row's own deal, with the columns for its children.
    ///
    /// Where even the columns' minimums do not fit — a rigid column wider than
    /// the grid — SwiftUI's grid is wider than its offer; this one places the
    /// columns in order until the width runs out, as TUI's stacks do.
    ///
    /// Nothing is measured, and nothing changes, when every column fits whole,
    /// none fills and no cell is unsized horizontally alone: the case of
    /// nearly every grid. Such a cell can be wider than its box at any width,
    /// so its row's height is found at the box it gets.
    ///
    /// - Parameters:
    ///   - width: The width to fill.
    ///   - grows: Whether a filling column grows into a width wider than the
    ///     columns; not where the grid is asked its own width.
    ///   - rows: The rows the lattice was built from.
    ///   - minimum: A cell's width when offered none, a minimum it states
    ///     included.
    ///   - measure: A cell's size when offered a proposal.
    mutating func fit(
        toWidth width: Int, grows: Bool = true, rows: [Row], minimum: (CellIndex) -> Int,
        measure: (CellIndex, ProposedViewSize) -> ViewSize
    ) {
        // The cells that decide each column's width: the ones Pass A counts.
        var members = [[CellIndex]](repeating: [], count: columns.count)
        for (rowIndex, row) in rows.enumerated() where !row.spansFullWidth {
            var column = 0
            for (cellIndex, cell) in row.cells.enumerated() {
                defer { column += cell.span }
                guard cell.span == 1, !cell.unsizedAxes.contains(.horizontal), column < columns.count else { continue }
                members[column].append(CellIndex(row: rowIndex, cell: cellIndex))
            }
        }
        // A copy, not a second walk: the closures below read it while
        // `columns` is assigned, and reading `self` there overlaps that write.
        let fills = fills
        let total = totalWidth
        let shares = width < total || (grows && width > total && fills.contains(true))
        // A cell unsized horizontally sizes no column, so it can be wider than
        // its box in a grid that is not squeezed at all, and it wraps there to
        // more lines than it measured offered nothing. SwiftUI's row grows to
        // hold them (measured, `Tools/SwiftUIProbes/Grid narrower than its
        // columns/h76.out`, case A: an 11-wide cell in a column of 2 is drawn
        // 2 by 6, its row 6 tall); returning here kept the row one line and
        // drew the cell cut to it (hunt 11-20, SCROLL-6).
        guard shares || rows.contains(where: { $0.cells.contains { $0.unsizedAxes == .horizontal } }) else {
            return
        }

        func widest(_ column: Int, _ answer: (CellIndex) -> Int) -> Int? {
            members[column].map(answer).max()
        }
        // A column a span or a full-width child widened answers, besides its
        // own cells, what that cell needs past the other columns it covers, at
        // their own widths: offered `offer`, the cell is asked at `offer` and
        // theirs. Its own cells alone answered 1 for the hunt's description
        // column of 34, so the grid was 7 wide in 30 and the description
        // wrapped in a box of 3 (hunt 11-20, SCROLL-5). SwiftUI's grid offers
        // a span the sum of its columns' equal shares and does not hand on what
        // a narrower column leaves, so it is narrower than its offer (23 in 30;
        // `Tools/SwiftUIProbes/Grid narrower than its columns/h45.out`, case
        // E); this one deals it as the stacks deal, the span's column last as
        // the most flexible, so it takes what the others leave.
        //
        // So the deal starts from the columns with each span's growth back on
        // the last column it covers, and once the columns are dealt, what the
        // last holds past its own cells' width is spread over the span's
        // columns again, as SwiftUI spreads a squeezed span's answer
        // (`h45.out`, case E: 12 and 12 at 39).
        var naturals = columns
        var spans: [[(cell: CellIndex, others: Int)]] = []
        if !wideners.isEmpty {
            for widener in wideners where widener.extra > 0 {
                for column in widener.first..<widener.last {
                    let part = Self.share(
                        of: widener.extra, among: widener.last - widener.first + 1, at: column - widener.first)
                    naturals[column] -= part
                    naturals[widener.last] += part
                }
            }
            spans = [[(cell: CellIndex, others: Int)]](repeating: [], count: columns.count)
            for widener in wideners {
                let others =
                    naturals[widener.first..<widener.last].reduce(0, +)
                    + (widener.last - widener.first) * horizontalSpacing
                spans[widener.last].append((widener.cell, others))
            }
        }
        func spanNeed(_ column: Int, _ answer: (CellIndex, Int) -> Int) -> Int? {
            guard column < spans.count else { return nil }
            return spans[column].map { max(0, answer($0.cell, $0.others) - $0.others) }.max()
        }
        func larger(_ own: Int?, _ span: Int?) -> Int? {
            guard let own else { return span }
            return max(own, span ?? 0)
        }
        if shares {
            // Every gap is taken off the top, a column of no width or a phantom
            // one past the last cell included, as the lattice charges them
            // (``totalWidth``) and as SwiftUI's grid does (`h45.out`, case F;
            // `grid.out`). The deal's own spacing reserves a gap only beside a
            // child of some width, which a stack draws, so a grid with an
            // empty column took a cell per such column past its offer and cut
            // the last cell's text (hunt 11-20, SCROLL-15).
            let gaps = Self.clampedMultiply(max(0, columns.count - 1), horizontalSpacing)
            columns = LinearSpace.distribute(
                naturalSizes: naturals, isFlexible: fills, available: max(0, width - gaps), spacing: 0,
                minimumSize: { column in larger(widest(column, minimum), spanNeed(column) { cell, _ in minimum(cell) }) ?? 0 },
                statedMinimum: { column in widest(column) { fills[column] ? minimum($0) : 0 } ?? 0 },
                sizeAt: { column, offer in
                    larger(
                        widest(column) { measure($0, ProposedViewSize(width: offer, height: nil)).width },
                        spanNeed(column) { cell, others in
                            measure(cell, ProposedViewSize(width: offer + others, height: nil)).width
                        })
                })
            // A filling last column keeps what it was dealt: it takes the
            // width the others leave whatever the span needs.
            for widener in wideners where widener.extra > 0 && !fills[widener.last] {
                let own = min(columns[widener.last], ownColumns[widener.last])
                let extra = columns[widener.last] - own
                guard extra > 0 else { continue }
                columns[widener.last] = own
                spread(extra, from: widener.first, through: widener.last)
            }
        }

        // A cell given less than it asked for wraps into more lines; one given
        // as much keeps the height it had.
        for (rowIndex, row) in rows.enumerated() {
            var height = 0
            var column = 0
            for (cellIndex, cell) in row.cells.enumerated() {
                defer { column += cell.span }
                let box = row.spansFullWidth ? totalWidth : boxWidth(fromColumn: column, span: cell.span)
                guard !cell.unsizedAxes.contains(.vertical) else { continue }
                let size =
                    box < cell.size.width
                    ? measure(CellIndex(row: rowIndex, cell: cellIndex), ProposedViewSize(width: max(0, box), height: nil))
                    : cell.size
                height = max(height, size.height)
            }
            heights[rowIndex] = height
        }
    }
}
