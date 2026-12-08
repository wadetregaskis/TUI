//  🖥️ TUI — A Terminal UI framework for Swift
//  ListStyle+PlainAndInsetGrouped.swift
//
//  `.plain`, and iOS's two grouped styles, `.insetGrouped` and `.grouped`,
//  which look the same but for the inset grouped style's box.
//
//  Created by LAYERED.work
//  License: MIT

import TUIFoundation

extension ListStyle {
    /// The cells a list in this style spends across its width on chrome: the
    /// two border columns when it draws a border, and its row padding either
    /// side. Every width a list proposes its rows or reports for itself takes
    /// this off, or adds it on.
    var horizontalChrome: Int {
        (showsBorder ? 2 : 0) + rowPadding.leading + rowPadding.trailing
    }
}

// MARK: - Plain List Style

/// A list style that uses minimal visual styling with no borders or backgrounds.
///
/// PlainListStyle renders lists with no border, no padding insets,
/// and no row background colors. This matches SwiftUI's `.listStyle(.plain)`.
///
/// # Rendering
/// - Rows display full width without padding
/// - No border around the list
/// - No row separators or backgrounds
/// - Content takes full available space
///
/// `Equatable` for the reason given under ``ListStyle``: a memo below a value
/// the render cache cannot compare declines to cache. It holds nothing, and its
/// three answers are literal constants, so every instance styles a list
/// identically.
public struct PlainListStyle: ListStyle, Equatable, Sendable {
    /// Creates a plain list style.
    public init() {}

    public var showsBorder: Bool {
        false
    }

    public var rowPadding: EdgeInsets {
        EdgeInsets(all: 0)
    }

    public var alternatingRowColors: Bool {
        false
    }
}

// MARK: - The grouped styles

/// What iOS's two grouped styles share, `.insetGrouped` and `.grouped`: all of
/// their look but the inset, which is the inset grouped style's border. Each
/// style answers from one of these, so the two cannot drift apart.
private struct GroupedLook {
    /// Whether the rows are set in from the space around the list, in a box.
    let isInset: Bool

    var showsBorder: Bool { isInset }

    // No container padding: row backgrounds need to extend to the border, or
    // to the list's edges. The row gutters are `_ListCore`'s, as in every
    // other style.
    var rowPadding: EdgeInsets { EdgeInsets(all: 0) }

    var alternatingRowColors: Bool { false }
}

extension ListStyle {
    /// Whether this is one of iOS's grouped styles, `.insetGrouped` or
    /// `.grouped`, whose rows show no separator unless asked to.
    var isGrouped: Bool {
        self is InsetGroupedListStyle || self is GroupedListStyle
    }
}

// MARK: - Inset Grouped List Style

/// A list style that uses borders and inset padding.
///
/// InsetGroupedListStyle renders lists with a border and inset padding. This
/// matches SwiftUI's `.listStyle(.insetGrouped)`.
///
/// # Rendering
/// - Rows have inset padding (1 character on each side)
/// - Border surrounds the entire list
/// - No alternating row backgrounds: ``alternatingRowColors`` is false, so a
///   row's background comes from focus and selection alone
///
/// ``GroupedListStyle`` is the same style without the border.
///
/// `Equatable` on the same terms as ``PlainListStyle``, and a list spelling
/// `.listStyle(.insetGrouped)` explicitly needs it as much: the default value of
/// the environment key is an instance of this type, but a default is only read
/// out of the environment, never injected into it, so it is the explicit
/// modifier that the cache has to be able to compare.
public struct InsetGroupedListStyle: ListStyle, Equatable, Sendable {
    /// Creates an inset grouped list style.
    public init() {}

    private var look: GroupedLook { GroupedLook(isInset: true) }

    public var showsBorder: Bool { look.showsBorder }

    public var rowPadding: EdgeInsets { look.rowPadding }

    public var alternatingRowColors: Bool { look.alternatingRowColors }
}

// MARK: - Grouped List Style

/// The list style of a grouped list: ``InsetGroupedListStyle`` without the
/// inset.
///
/// An inset grouped list is a box, set in from the space around it. A grouped
/// list has no box, and its rows run to the list's edges, as a grouped list on
/// an iPhone runs to the edges of the screen. The rest is the inset grouped
/// style's: no separators between the rows unless you ask for them, no striped
/// rows, and the same section headers and footers.
///
/// ```swift
/// List {
///     Section("Fruit") {
///         Text("Apple")
///         Text("Pear")
///     }
/// }
/// .listStyle(.grouped)
/// ```
///
/// `Equatable` on the same terms as ``PlainListStyle``.
public struct GroupedListStyle: ListStyle, Equatable, Sendable {
    /// Creates a grouped list style.
    public init() {}

    private var look: GroupedLook { GroupedLook(isInset: false) }

    public var showsBorder: Bool { look.showsBorder }

    public var rowPadding: EdgeInsets { look.rowPadding }

    public var alternatingRowColors: Bool { look.alternatingRowColors }
}

// MARK: - List Style Convenience

extension ListStyle where Self == PlainListStyle {
    /// The plain list style with no borders or backgrounds.
    ///
    /// Usable with leading-dot syntax: `.listStyle(.plain)`.
    public static var plain: PlainListStyle {
        PlainListStyle()
    }
}

extension ListStyle where Self == GroupedListStyle {
    /// The grouped list style: the inset grouped style without its box, the
    /// rows running to the list's edges.
    ///
    /// Usable with leading-dot syntax: `.listStyle(.grouped)`.
    public static var grouped: GroupedListStyle {
        GroupedListStyle()
    }
}

extension ListStyle where Self == InsetGroupedListStyle {
    /// The inset grouped list style: a bordered, inset container.
    ///
    /// Usable with leading-dot syntax: `.listStyle(.insetGrouped)`.
    public static var insetGrouped: InsetGroupedListStyle {
        InsetGroupedListStyle()
    }
}
