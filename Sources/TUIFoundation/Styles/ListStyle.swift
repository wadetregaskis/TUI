//  🖥️ TUI — A Terminal UI framework for Swift
//  ListStyle.swift
//
//  Created by LAYERED.work
//  License: MIT

/// A style that customises the appearance of lists.
///
/// List styles control how lists render: whether the list draws a border, the
/// padding around its rows, and how its section headers look. The styles:
/// - ``DefaultListStyle`` (`.automatic`): the default — a bordered box in
///   TUI, where SwiftUI's macOS default has no border.
/// - ``BorderedListStyle`` (`.bordered`): a box around full-width rows.
/// - ``InsetListStyle`` (`.inset`): no border, the rows inset a cell from the
///   edges.
/// - ``PlainListStyle`` (`.plain`): no border, full-width rows.
/// - ``SidebarListStyle`` (`.sidebar`): no border, and the rows' `Label` icons
///   in the list item tint.
/// - ``InsetGroupedListStyle`` (`.insetGrouped`): bordered, as `.bordered` is
///   (iOS's name; SwiftUI does not offer it on macOS).
/// - ``GroupedListStyle`` (`.grouped`): `.insetGrouped` without the inset,
///   no border and full-width rows (iOS's too).
/// - ``SurfaceListStyle`` (`.surface`): TUI's own, a prototype — `.inset`
///   on a surface of its own, the title and section headers a step stronger.
///
/// What each draws for two rows, without its colours (the cursor's row is
/// shown by its colour, not by a glyph):
///
/// ```text
/// .bordered / .automatic / .insetGrouped     .plain / .grouped / .sidebar
/// ╭──────────────────────╮                    Apples
/// │ Apples               │                    Bananas
/// │ Bananas              │                   .inset / .surface
/// ╰──────────────────────╯                     Apples
///                                              Bananas
/// ```
///
/// # Usage
///
/// ```swift
/// List {
///     ForEach(items) { item in
///         Text(item.name)
///     }
/// }
/// .listStyle(.plain)
///
/// List {
///     ForEach(items) { item in
///         Text(item.name)
///     }
/// }
/// .listStyle(.insetGrouped)
/// ```
///
/// ## Styling a list of your own
///
/// As in SwiftUI, choose among these styles rather than writing one. To change
/// how a list's rows look, use the modifiers for rows, such as
/// `listRowBackground(_:)`, `listRowInsets(_:)` and `listRowSeparator(_:edges:)`,
/// or `alternatingRowBackgrounds(_:)` for stripes.
public protocol ListStyle {
    // Underscored, as SwiftUI's own requirements are: an app chooses a style and does not write one.
    // Could become a public description of a look, in a compatible release, once an app needs one.
    // swiftlint:disable identifier_name
    /// How a list in this style looks: for TUI's own styles alone.
    var _look: _ListLook { get }
    // swiftlint:enable identifier_name
}

// Not a stored struct per style: each style answers with one of these, and `_ListCore` reads its parts through
// the extension below. Public only because `ListStyle`'s requirement names it; nothing outside TUI can make one.
/// What a ``ListStyle`` says of a list's look, for TUI's own styles alone.
public struct _ListLook: Sendable, Equatable {
    /// Whether the list draws a border around its rows.
    package let showsBorder: Bool

    /// The cells between the rows and the list's edges, or its border.
    package let rowPadding: EdgeInsets

    /// Whether rows alternate backgrounds.
    ///
    /// The style says *whether*, and the palette says *which*: when this is
    /// true, `_ListCore` tints every odd-indexed row within a section — the
    /// second, the fourth and so on, the phase a macOS list draws (measured;
    /// see `_ListCore.alternatingBackgroundIfAny`) — with the palette's accent
    /// at low opacity and leaves the even rows untinted, so an app's theme
    /// keeps control of the colour. The index belongs to
    /// the row, not to where it happens to be drawn: it counts from the
    /// section's first row however far the list has scrolled, so the stripes
    /// stay on their rows. A focused or selected row keeps its own highlight
    /// either way. None of the built-in styles turns it on; TUI's tests do.
    package let alternatingRowColors: Bool

    /// A list's look, by default with no border, no padding and no stripes.
    package init(
        showsBorder: Bool = false, rowPadding: EdgeInsets = EdgeInsets(all: 0), alternatingRowColors: Bool = false
    ) {
        self.showsBorder = showsBorder
        self.rowPadding = rowPadding
        self.alternatingRowColors = alternatingRowColors
    }
}

extension ListStyle {
    /// Whether the list draws a border around its rows.
    package var showsBorder: Bool { _look.showsBorder }

    /// The cells between the rows and the list's edges, or its border.
    package var rowPadding: EdgeInsets { _look.rowPadding }

    /// Whether rows alternate backgrounds: see ``_ListLook/alternatingRowColors``.
    package var alternatingRowColors: Bool { _look.alternatingRowColors }
}
