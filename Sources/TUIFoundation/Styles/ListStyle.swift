//  🖥️ TUI — A Terminal UI framework for Swift
//  ListStyle.swift
//
//  Created by LAYERED.work
//  License: MIT

/// A style that customises the appearance of lists.
///
/// List styles control how lists render: whether the list draws a border, the
/// padding around its rows, and whether rows alternate backgrounds. The
/// built-in styles:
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
/// ## Performance
///
/// Every built-in list style conforms to `Equatable` so TUI can skip redundant
/// redraws for subtrees under ``View/listStyle(_:)``. Custom styles are
/// encouraged to conform as well; see <doc:KeepingYourAppFast>.
public protocol ListStyle {
    /// Whether the list should display borders around the container.
    var showsBorder: Bool { get }

    /// The padding applied to list rows.
    var rowPadding: EdgeInsets { get }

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
    /// either way. Both built-in styles return
    /// false, so this is a hook for a conforming style rather than something
    /// TUI's own styles turn on.
    var alternatingRowColors: Bool { get }
}
