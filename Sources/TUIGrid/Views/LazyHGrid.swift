//  🖥️ TUI — A Terminal UI framework for Swift
//  LazyHGrid.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

// Probe: Tools/SwiftUIProbes/Covered navigation root (NAV-HIDDEN)/covered-lazy.out. Owner's ruling
// A-NAVHIDDEN-1 (b), 2026-11-30: a covered lazy grid draws none of its cells (deviation F5).
/// A grid that grows rightward, flowing its content down a fixed set of rows.
///
/// Mirrors SwiftUI's `LazyHGrid`, and the horizontal mirror of ``LazyVGrid`` in
/// every respect: the rows are the fixed tracks, and content wraps into a new
/// column each time it fills them.
///
/// ```swift
/// ScrollView(.horizontal) {
///     LazyHGrid(rows: [GridItem(.fixed(1)), GridItem(.fixed(1))]) {
///         ForEach(items) { Text($0.name) }
///     }
/// }
/// ```
///
/// Rows are measured in **lines**, so `.fixed(1)` is a single-line row — the
/// usual case in a terminal, and why an explicit `.fixed` is more useful here
/// than the `.adaptive` that suits columns.
///
/// # Sections
///
/// A `Section` among the grid's views starts a new column with its header,
/// which spans every row; its views flow down the rows from the column after
/// it, and its footer spans the rows after them — ``LazyVGrid``'s sections on
/// their side, as SwiftUI's are. With `pinnedViews:`, they pin to the enclosing
/// horizontal scroll view's leading and trailing edges exactly as a
/// ``LazyHStack``'s do.
///
/// ```swift
/// ScrollView(.horizontal) {
///     LazyHGrid(rows: [GridItem(.fixed(1)), GridItem(.fixed(1))], pinnedViews: .sectionHeaders) {
///         ForEach(albums) { album in
///             Section(album.title) {
///                 ForEach(album.photos) { Text($0.caption) }
///             }
///         }
///     }
/// }
/// ```
///
/// A sectioned grid fills the height it is offered, so a section's header
/// can sit down it.
///
/// - Note: Unlike a ``LazyVGrid``, this grid lays out every view, in a
///   horizontal ``ScrollView`` too, as a ``LazyHStack`` there builds every
///   column.
///
/// - Note: **Differs from SwiftUI** — under a screen pushed over a
///   ``NavigationStack``'s root, a grid in the root draws none of its cells and
///   keeps their state until the screen is popped (SwiftUI evaluates a covered
///   lazy grid's changed cells; see <doc:DifferencesFromSwiftUI>).
///
/// Use `LazyHGrid` for horizontally scrolling strips of tiles; use ``LazyVGrid``
/// for vertical reflowing grids or ``Grid`` for static two-dimensional layouts.
nonisolated public struct LazyHGrid<Content: View>: View {
    /// The row tracks.
    package let rows: [GridItem]

    /// Where content sits in a cell, unless its row says otherwise.
    package let alignment: VerticalAlignment

    /// Blank columns between the grid's columns.
    package let spacing: Int

    /// The views to flow.
    package let content: Content

    /// The kinds of child views pinned to the enclosing scroll view's edges.
    let pinnedViews: PinnedScrollableViews

    /// Creates a horizontally-growing grid.
    ///
    /// - Parameters:
    ///   - rows: The row tracks to flow content down.
    ///   - alignment: Vertical placement within a cell, and of a section's
    ///     header and footer down the grid (default: `.center`).
    ///   - spacing: Blank columns between columns, or `nil` (the default) for
    ///     one, the gap an `HStack` leaves, so the words of two columns do not
    ///     run together.
    ///   - pinnedViews: The kinds of child views that will be pinned to the
    ///     enclosing horizontal scroll view's leading and trailing edges: the
    ///     headers and footers of the grid's `Section`s (default: none). See
    ///     the discussion above.
    ///   - content: The views to flow.
    public init(
        rows: [GridItem],
        alignment: VerticalAlignment = .center,
        spacing: Int? = nil,
        pinnedViews: PinnedScrollableViews = .init(),
        @ViewBuilder content: () -> Content
    ) {
        self.rows = rows
        self.alignment = alignment
        self.spacing = spacing?.heldToStatedLength ?? 1
        self.content = content()
        self.pinnedViews = pinnedViews
    }

    @MainActor public var body: some View {
        _LazyGridSections(
            layout: _LazyGridLayout(
                axis: .horizontal, items: rows,
                alignment: Alignment(horizontal: .center, vertical: alignment),
                spacing: spacing),
            pinnedViews: pinnedViews,
            content: content)
    }
}
