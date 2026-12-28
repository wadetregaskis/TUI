//  🖥️ TUI — A Terminal UI framework for Swift
//  LazyVGrid.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

// Probe: Tools/SwiftUIProbes/Covered navigation root (NAV-HIDDEN)/covered-lazy.out. Owner's ruling
// A-NAVHIDDEN-1 (b), 2026-11-30: a covered lazy grid draws none of its cells (deviation F5).
/// A grid that grows downward, flowing its content across a fixed set of
/// columns.
///
/// Mirrors SwiftUI's `LazyVGrid`. Describe the columns with ``GridItem``; the
/// content wraps onto a new row each time it fills them.
///
/// ```swift
/// LazyVGrid(columns: [GridItem(.adaptive(minimum: 10))], spacing: 1) {
///     ForEach(swatches) { swatch in
///         Text(swatch.name).border(swatch.colour)
///     }
/// }
/// ```
///
/// `.adaptive` is the one to reach for in a terminal: the column count becomes
/// an output of the width rather than something to guess, so the grid reflows
/// when the window is resized.
///
/// # Sections
///
/// A `Section` among the grid's views starts a new row with its header, which
/// spans every column; its views flow across the columns from the start of the
/// row below, and its footer spans the columns after them. Views outside any
/// section flow as they do in a grid with none, between the sections. Header
/// and footer sit across the grid where `alignment` puts a view in a cell, as
/// SwiftUI's do, drawn as written: outside a `List` a section's header has no
/// styling of its own. With `pinnedViews:`, they pin to the enclosing scroll
/// view's edges exactly as a ``LazyVStack``'s do:
///
/// ```swift
/// ScrollView {
///     LazyVGrid(columns: [GridItem(.adaptive(minimum: 12))], pinnedViews: .sectionHeaders) {
///         ForEach(albums) { album in
///             Section(album.title) {
///                 ForEach(album.photos) { Text($0.caption) }
///             }
///         }
///     }
/// }
/// ```
///
/// One deviation: a sectioned grid fills the width it is offered, as a grid
/// of `.flexible` or `.adaptive` columns always does, so a section's header
/// can sit across it. Its `spacing` falls between every two rows — a header
/// and its section's first row too — as SwiftUI's does.
///
/// # Lazy rows
///
/// In a ``ScrollView``, a grid of more than 256 views builds only the rows on
/// screen, as a ``LazyVStack`` builds only its rows on screen, wherever it
/// stands in the scroll view's content: a frame costs the rows you can see,
/// however many there are. Tab, the arrow keys and
/// ``ScrollViewProxy/scrollTo(_:anchor:)`` reach the rows not yet built, and a
/// view keeps its `@State` while its row is scrolled away. A smaller grid, one
/// outside a scroll view, and one with sections, whose views are all made as
/// its sections are taken apart, build every view.
///
/// - Note: **Differs from SwiftUI** — under a screen pushed over a
///   ``NavigationStack``'s root, a grid in the root draws none of its cells and
///   keeps their state until the screen is popped (SwiftUI evaluates a covered
///   lazy grid's changed cells; see <doc:DifferencesFromSwiftUI>).
///
/// Use `LazyVGrid` for flowing collections of uniform or reflowing tiles; use
/// ``Grid`` for small, static two-dimensional layouts with column alignment or
/// cell spanning, and ``List`` or ``Table`` for selectable, keyboard-navigable
/// rows.
nonisolated public struct LazyVGrid<Content: View>: View {
    /// The column tracks.
    package let columns: [GridItem]

    /// Where content sits in a cell, unless its column says otherwise.
    package let alignment: HorizontalAlignment

    /// Blank rows between the grid's rows.
    package let spacing: Int

    /// The views to flow.
    package let content: Content

    /// The kinds of child views pinned to the enclosing scroll view's edges.
    let pinnedViews: PinnedScrollableViews

    /// Creates a grid that grows vertically.
    ///
    /// - Parameters:
    ///   - columns: The column tracks to flow content across.
    ///   - alignment: Horizontal placement within a cell, and of a section's
    ///     header and footer across the grid (default: `.center`).
    ///   - spacing: Blank rows between rows, or `nil` (the default) for none.
    ///   - pinnedViews: The kinds of child views that will be pinned to the
    ///     enclosing scroll view's edges: the headers and footers of the
    ///     grid's `Section`s (default: none). See the discussion above.
    ///   - content: The views to flow.
    public init(
        columns: [GridItem],
        alignment: HorizontalAlignment = .center,
        spacing: Int? = nil,
        pinnedViews: PinnedScrollableViews = .init(),
        @ViewBuilder content: () -> Content
    ) {
        self.columns = columns
        self.alignment = alignment
        self.spacing = spacing?.heldToStatedLength ?? 0
        self.content = content()
        self.pinnedViews = pinnedViews
    }

    @MainActor public var body: some View {
        _LazyGridSections(
            layout: _LazyGridLayout(
                axis: .vertical, items: columns,
                alignment: Alignment(horizontal: alignment, vertical: .center),
                spacing: spacing),
            pinnedViews: pinnedViews,
            content: content)
    }
}
