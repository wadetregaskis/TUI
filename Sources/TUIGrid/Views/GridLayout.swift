//  🖥️ TUI — A Terminal UI framework for Swift
//  GridLayout.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

// MARK: - Grid Layout

/// The layout a ``Grid`` uses, as a value you can swap for another layout.
///
/// Lays its subviews out exactly as a ``Grid`` does — the same columns, the
/// same rows, the same placement within each cell — but conforms to ``Layout``,
/// so it can be erased into an ``AnyLayout`` and switched with another layout
/// while the cells keep their identity and their `@State`:
///
/// ```swift
/// let layout = isWide ? AnyLayout(GridLayout()) : AnyLayout(VStackLayout())
/// layout {
///     GridRow { Text("Name"); Text("Size") }
///     GridRow { Text("README"); Text("2 KB") }
/// }
/// ```
///
/// Under the grid the rows line their cells up in columns; under the stack
/// layout the same cells stack, because a ``GridRow`` hands its cells to
/// whatever lays them out. If you don't need to switch, use ``Grid``.
///
/// Spacings are whole cells. `nil`, the default, is the grid's: one column
/// between cells, no row between rows.
nonisolated public struct GridLayout: Layout, Sendable, Equatable {
    /// How cells sit inside the boxes the grid gives them.
    public var alignment: Alignment

    /// Columns between cells, or `nil` for the default of one.
    public var horizontalSpacing: Int? {
        didSet { horizontalSpacing = horizontalSpacing?.heldToStatedLength }
    }

    /// Blank lines between rows, or `nil` for the default of none.
    public var verticalSpacing: Int? {
        didSet { verticalSpacing = verticalSpacing?.heldToStatedLength }
    }

    /// Creates a grid layout.
    ///
    /// - Parameters:
    ///   - alignment: How each cell sits in its box (default `.center`).
    ///   - horizontalSpacing: Columns between cells, or `nil` (the default)
    ///     for one.
    ///   - verticalSpacing: Blank lines between rows, or `nil` (the default)
    ///     for none.
    public init(
        alignment: Alignment = .center, horizontalSpacing: Int? = nil, verticalSpacing: Int? = nil
    ) {
        self.alignment = alignment
        self.horizontalSpacing = horizontalSpacing?.heldToStatedLength
        self.verticalSpacing = verticalSpacing?.heldToStatedLength
    }

    /// A stateful grid layout algorithm: the subviews grouped into rows, and
    /// the lattice the size question found, for the placement that follows.
    ///
    /// Like every layout's here, it lives for one pass (see ``Layout``).
    public struct Cache: Sendable {
        fileprivate var rows: [GridRowGroup<Int>]
        /// The lattice at the columns' own widths, and the cells it was built
        /// from, for fitting to each width asked about.
        fileprivate var lattice: (lattice: GridLattice, cells: [GridLattice.Row])?
    }

    /// The column gap in force.
    @MainActor private var columnGap: Int {
        (horizontalSpacing ?? GridLattice.defaultHorizontalSpacing).heldToStatedLength
    }

    /// The row gap in force.
    @MainActor private var rowGap: Int {
        (verticalSpacing ?? GridLattice.defaultVerticalSpacing).heldToStatedLength
    }

    /// Groups the subviews into rows, by the marks a `GridRow` gives its
    /// cells: a subview in no row spans every column.
    public func makeCache(subviews: Subviews) -> Cache {
        MainActor.assumeIsolated { makeCacheOnMain(subviews: subviews) }
    }

    @MainActor private func makeCacheOnMain(subviews: Subviews) -> Cache {
        Cache(
            rows: GridRowGroup.grouping(
                Array(subviews.indices), mark: { subviews[$0].child.gridRowMark },
                wholeRow: { _ in nil }),
            lattice: nil)
    }

    /// Groups the subviews afresh.
    public func updateCache(_ cache: inout Cache, subviews: Subviews) {
        MainActor.assumeIsolated { updateCacheOnMain(&cache, subviews: subviews) }
    }

    @MainActor private func updateCacheOnMain(_ cache: inout Cache, subviews: Subviews) {
        cache = makeCache(subviews: subviews)
    }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> ViewSize {
        MainActor.assumeIsolated { sizeThatFitsOnMain(proposal: proposal, subviews: subviews, cache: &cache) }
    }

    @MainActor private func sizeThatFitsOnMain(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> ViewSize {
        let lattice = fitted(cache: &cache, subviews: subviews, width: proposal.width)
        return ViewSize(
            width: min(lattice.totalWidth, max(0, proposal.width ?? lattice.totalWidth)),
            height: min(
                lattice.totalHeight(spacing: rowGap),
                max(0, proposal.height ?? lattice.totalHeight(spacing: rowGap))),
            isWidthFlexible: lattice.hasFillingColumn)
    }

    public func placeSubviews(
        in bounds: CellRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache
    ) {
        MainActor.assumeIsolated {
            placeSubviewsOnMain(in: bounds, proposal: proposal, subviews: subviews, cache: &cache)
        }
    }

    @MainActor private func placeSubviewsOnMain(
        in bounds: CellRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache
    ) {
        let lattice = fitted(cache: &cache, subviews: subviews, width: bounds.width)
        let origins = lattice.columnOrigins
        let rowTops = lattice.rowTops(spacing: rowGap)
        let seats = guideSeats(lattice, rows: cache.rows, subviews: subviews)
        for (rowIndex, row) in cache.rows.enumerated() {
            let rowHeight = max(1, lattice.heights[rowIndex])
            var column = 0
            for (cellIndex, index) in row.cells.enumerated() {
                let subview = subviews[index]
                let span = row.spansFullWidth ? 1 : subview.child.gridSpan
                let boxWidth =
                    row.spansFullWidth
                    ? lattice.totalWidth : lattice.boxWidth(fromColumn: column, span: span)
                let box = CellRect(
                    x: bounds.x + (row.spansFullWidth ? 0 : origins[column]),
                    y: bounds.y + rowTops[rowIndex],
                    width: max(0, boxWidth), height: rowHeight)
                let cellProposal = ProposedViewSize(width: max(0, boxWidth), height: rowHeight)
                let size = subview.sizeThatFits(cellProposal)
                let seat = GridLattice.placement(
                    width: min(size.width, box.width), height: min(size.height, box.height),
                    in: box, anchor: subview.child.gridCellAnchor, rowAlignment: row.alignment,
                    columnAlignment: row.spansFullWidth ? nil : lattice.columnAlignment[column],
                    gridAlignment: alignment,
                    guided: (x: seats?.x[rowIndex][cellIndex], y: seats?.y[rowIndex][cellIndex]))
                subview.place(at: CellPoint(x: seat.x, y: seat.y), proposal: cellProposal)
                column += span
            }
        }
    }

    /// Every subview's preference, merged on every edge — the default.
    public func spacing(subviews: Subviews, cache: inout Cache) -> ViewSpacing {
        MainActor.assumeIsolated { spacingOnMain(subviews: subviews, cache: &cache) }
    }

    @MainActor private func spacingOnMain(subviews: Subviews, cache: inout Cache) -> ViewSpacing {
        subviews.mergedSpacing
    }

    /// The subviews' explicit values for a custom guide or a text baseline,
    /// merged — the default; none for an edge or the centre.
    public func explicitAlignment(
        of guide: HorizontalAlignment, in bounds: CellRect, proposal: ProposedViewSize,
        subviews: Subviews, cache: inout Cache
    ) -> Double? {
        MainActor.assumeIsolated {
            explicitAlignmentOnMain(of: guide, in: bounds, proposal: proposal, subviews: subviews, cache: &cache)
        }
    }

    @MainActor private func explicitAlignmentOnMain(
        of guide: HorizontalAlignment, in bounds: CellRect, proposal: ProposedViewSize,
        subviews: Subviews, cache: inout Cache
    ) -> Double? {
        guard !guide.isEdgeOrCentre else { return nil }
        return subviews.mergedExplicitGuide(.horizontal(guide))
    }

    /// The subviews' explicit values for a custom guide or a text baseline,
    /// merged — the default; none for an edge or the centre.
    public func explicitAlignment(
        of guide: VerticalAlignment, in bounds: CellRect, proposal: ProposedViewSize,
        subviews: Subviews, cache: inout Cache
    ) -> Double? {
        MainActor.assumeIsolated {
            explicitAlignmentOnMain(of: guide, in: bounds, proposal: proposal, subviews: subviews, cache: &cache)
        }
    }

    @MainActor private func explicitAlignmentOnMain(
        of guide: VerticalAlignment, in bounds: CellRect, proposal: ProposedViewSize,
        subviews: Subviews, cache: inout Cache
    ) -> Double? {
        guard !guide.isEdgeOrCentre else { return nil }
        return subviews.mergedExplicitGuide(.vertical(guide))
    }

    /// The grid's lattice, its columns sharing `width` as ``Grid``'s do
    /// (``GridLattice/fit(toWidth:grows:rows:minimum:measure:)``), or at their
    /// own widths for none.
    @MainActor private func fitted(cache: inout Cache, subviews: Subviews, width: Int?) -> GridLattice {
        let base = cache.lattice ?? lattice(cache.rows, subviews: subviews)
        cache.lattice = base
        guard let width else { return base.lattice }
        let rows = cache.rows
        var lattice = base.lattice
        lattice.fit(
            toWidth: width, rows: base.cells,
            minimum: { index in
                let subview = subviews[rows[index.row].cells[index.cell]]
                return max(
                    subview.sizeThatFits(ProposedViewSize(width: 0, height: nil)).width,
                    subview.child.statedMinimumLength(horizontally: true))
            },
            measure: { subviews[rows[$0.row].cells[$0.cell]].sizeThatFits($1) })
        return lattice
    }

    /// Where the guides some subviews set place the cells of their columns
    /// and rows, as in a ``Grid``
    /// (``GridLattice/guideSeats(spans:spansFullWidth:rowAlignments:gridAlignment:cell:horizontalGuide:verticalGuide:)``);
    /// `nil` when no subview can hold one.
    @MainActor private func guideSeats(
        _ lattice: GridLattice, rows: [GridRowGroup<Int>], subviews: Subviews
    ) -> GridGuideSeats? {
        guard rows.contains(where: { $0.cells.contains { subviews[$0].child.providesAlignmentGuide } }) else {
            return nil
        }
        let spans = rows.map { row in row.cells.map { row.spansFullWidth ? 1 : subviews[$0].child.gridSpan } }
        let sizes: [[ViewSize]] = rows.enumerated().map { rowIndex, row in
            var column = 0
            return zip(row.cells, spans[rowIndex]).map { index, span in
                defer { column += span }
                let boxWidth =
                    row.spansFullWidth ? lattice.totalWidth : lattice.boxWidth(fromColumn: column, span: span)
                return subviews[index].sizeThatFits(
                    ProposedViewSize(width: max(0, boxWidth), height: max(1, lattice.heights[rowIndex])))
            }
        }
        func subview(_ index: GridLattice.CellIndex) -> LayoutSubview { subviews[rows[index.row].cells[index.cell]] }
        return lattice.guideSeats(
            spans: spans, spansFullWidth: rows.map(\.spansFullWidth), rowAlignments: rows.map(\.alignment),
            gridAlignment: alignment,
            cell: { index in
                GridLattice.GuideCell(
                    providesGuide: subview(index).child.providesAlignmentGuide,
                    isAnchored: subview(index).child.gridCellAnchor != nil, size: sizes[index.row][index.cell])
            },
            horizontalGuide: { index, guide, size in subview(index).guide(guide, width: size.width, height: size.height) },
            verticalGuide: { index, guide, size in subview(index).guide(guide, width: size.width, height: size.height) })
    }

    /// The grid's lattice over `rows`, from each cell's size at an
    /// unspecified proposal — what ``Grid`` builds from its children — and
    /// the cells it was built from.
    @MainActor private func lattice(
        _ rows: [GridRowGroup<Int>], subviews: Subviews
    ) -> (lattice: GridLattice, cells: [GridLattice.Row]) {
        let cells = rows.map { row in
            GridLattice.Row(
                cells: row.cells.map { index in
                    let subview = subviews[index]
                    return GridLattice.Cell(
                        span: row.spansFullWidth ? 1 : subview.child.gridSpan,
                        size: subview.sizeThatFits(.unspecified),
                        columnAlignment: subview.child.gridColumnAlignment,
                        unsizedAxes: subview.child.gridUnsizedAxes)
                },
                spansFullWidth: row.spansFullWidth)
        }
        return (GridLattice(rows: cells, horizontalSpacing: columnGap), cells)
    }
}

extension GridLayout {
    /// A grid stacks its rows into a column, so a subview in no row — the
    /// `Divider` between two rows — draws as the horizontal rule it is in a
    /// ``Grid``.
    public static var layoutProperties: LayoutProperties {
        var properties = LayoutProperties()
        properties.stackOrientation = .vertical
        return properties
    }

    /// A grid keeps the default guide merge.
    public static var _definesExplicitAlignment: Bool { false }
}

extension GridLayout: Animatable {
    /// A grid layout animates nothing of its own.
    public typealias AnimatableData = EmptyAnimatableData
}

/// A `ForEach` of rows is cells, as in a ``Grid``.
@MainActor extension GridLayout: WholeGridRowExpanding {
    package var expandsWholeGridRows: Bool { true }
}

@MainActor extension GridLayout: ContentOrderedLayout {
    package var visitsInContentOrder: Bool { true }
}
