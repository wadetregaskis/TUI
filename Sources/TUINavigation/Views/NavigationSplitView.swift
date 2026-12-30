//  🖥️ TUI — A Terminal UI framework for Swift
//  NavigationSplitView.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUICore
import TUIFoundation

// MARK: - NavigationSplitView

/// Two or three columns side by side, where what the reader picks in one
/// column decides what the next one shows.
///
/// It is usually the outermost view of a ``Scene``. The sidebar on the left
/// lists things to choose from; choosing one shows it, or what it holds, in
/// the column to its right.
///
/// ## Two-Column Layout
///
/// To create a two-column navigation split view, use the
/// ``init(sidebar:detail:)`` initialiser:
///
/// ```swift
/// @State private var selectedID: String?
///
/// var body: some View {
///     NavigationSplitView {
///         List("Items", selection: $selectedID) {
///             ForEach(items) { item in
///                 Text(item.name)
///             }
///         }
///     } detail: {
///         if let id = selectedID {
///             DetailView(itemID: id)
///         } else {
///             Text("Select an item")
///         }
///     }
/// }
/// ```
///
/// ## Three-Column Layout
///
/// To create a three-column view, use the ``init(sidebar:content:detail:)``
/// initialiser:
///
/// ```swift
/// @State private var categoryID: String?
/// @State private var itemID: String?
///
/// var body: some View {
///     NavigationSplitView {
///         List("Categories", selection: $categoryID) { ... }
///     } content: {
///         List("Items", selection: $itemID) { ... }
///     } detail: {
///         DetailView(itemID: itemID)
///     }
/// }
/// ```
///
/// ## Column Visibility
///
/// You can programmatically control column visibility using a
/// ``NavigationSplitViewVisibility`` binding:
///
/// ```swift
/// @State private var visibility = NavigationSplitViewVisibility.all
///
/// NavigationSplitView(columnVisibility: $visibility) {
///     SidebarView()
/// } detail: {
///     DetailView()
/// }
/// ```
///
/// The user can hide and show columns too, and the split view writes what they
/// chose through the binding (or keeps it itself when there is none). The
/// leftmost divider's middle grip dot is a ◀: a still click on it, or Return or
/// Space with the divider focused, hides the column to its left — `.all` to
/// `.detailOnly` with two columns, `.all` to `.doubleColumn` to `.detailOnly`
/// with three. While a leading column is hidden, a one-cell edge column at the
/// left shows ▶, which brings back the nearest hidden column the same way, one
/// step at a time. The edge column is first in the Tab order. After either, the
/// keyboard moves to the handle that undoes it, so Return, Return goes there
/// and back. A split that cannot resize (``View/navigationSplitViewResizable(_:)``)
/// keeps the ◀ alone on its leftmost divider. `.toolbar(removing: .sidebarToggle)`
/// (``View/toolbar(removing:)``) takes both handles away.
///
/// The window's first split view also gets a button for its sidebar at the
/// leading edge of the window's top bar, where the page has a top bar — ◀
/// while the sidebar shows, ▶ while it is hidden, toggling it as ⌃S does — as
/// SwiftUI's macOS toolbar does. A `DefaultToolbarItem(kind: .sidebarToggle)`
/// puts one in whichever bar it places it in: declared in one of the split's
/// columns it toggles this split, so each split view can have one; declared
/// round it, the window's first split view, and the top bar's own goes. While a
/// button is drawn the split leaves out its ▶ edge column, which the button
/// stands in for; the divider's ◀ stays.
///
/// SwiftUI's sidebar chords work too, through ``EnvironmentValues/commandKey``:
/// ⌃⌘S and ⌥⌘S, which are ⌃S and ⌥⌃S under the default `.control`. They toggle
/// the sidebar only, as macOS does — two columns `.all` ⇄ `.detailOnly`, three
/// `.all` ⇄ `.doubleColumn` — wherever the focus is. An app shortcut on the same
/// keys wins over them (an app's ⌘S is ⌃S too), as does an `onKeyEvent` handler
/// or a focused control that uses the key, such as a sortable ``Table``. With
/// several split views on screen, the one holding the focus toggles, else the
/// first. The chords stay when the handles are removed, and a `.disabled()` split
/// ignores them.
///
/// ## Focus Navigation
///
/// Each column registers as a separate focus section. Use Tab/Shift+Tab to
/// move between columns, and Up/Down arrows to navigate within each column.
/// Hiding the column that holds the keyboard, from code or from the handles,
/// moves the keyboard to the leftmost column still showing, rather than out of
/// the split.
///
/// ## Collapsed Split Views
///
/// In a horizontally compact size class the split view collapses into a stack,
/// as SwiftUI's does on iPhone: one column on top, full width, the columns
/// before it behind, and a navigation bar over any column but the sidebar —
/// the trail of the columns' ``View/navigationTitle(_:)-(LocalizedStringKey)``s,
/// or **‹ Back** — with Escape and `@Environment(\.dismiss)` going back a
/// column. Choosing a row in a `List` or `Table` with a selection, with Return,
/// Space or a click, selects it and shows the next column, as tapping one does
/// on iPhone.
/// A terminal's horizontal size class is `.compact` where it is narrower than
/// 80 columns, or where the app writes `.compact` into `\.horizontalSizeClass`.
/// The split view collapses there, and wherever
/// its width has no room for the columns it shows side by side, at 10 cells
/// each and a divider between: three columns under 32 cells, two under 21.
/// That is the stack SwiftUI's split view becomes on an iPad narrowed into a
/// compact width; it keeps every column reachable, where leaving the sidebar
/// out, as macOS does in a window too narrow for it, would leave a terminal no
/// way to it. It expands again when the room comes back, its column visibility
/// as it was, and a split showing its detail alone never collapses for room.
/// A divider that has the focus as the split collapses hands it to the column
/// on top, as any control that leaves the tree hands it on; where nothing
/// there can take it, the first control that can once there is one does, a
/// divider when the split widens again.
///
/// Which column is on top starts as the sidebar. To read it or set it, pass a
/// ``NavigationSplitViewColumn`` binding to an initialiser such as
/// ``init(preferredCompactColumn:sidebar:detail:)``: the split view writes it as
/// the person goes forward and back. Column visibility is ignored while the
/// split view is collapsed, as SwiftUI ignores it, and so are the handles and
/// the column widths. The columns behind the one on top keep their state; a
/// column ahead of it is not drawn until something brings it to the top.
///
/// ## TUI-Specific Behaviour
///
/// - Columns are separated by a vertical line character (`│`).
/// - The split view renders within the content area between AppHeader and StatusBar.
/// - Column widths are determined by the ``NavigationSplitViewStyle``.
///
/// Use `NavigationSplitView` for two- or three-column master–detail layouts
/// with collapsible sidebars and compact-width collapse. Use ``HSplitView`` or
/// ``VSplitView`` for general resizable panes without navigation semantics, or
/// ``NavigationStack`` for single-column drill-down. See <doc:Navigation>.
nonisolated public struct NavigationSplitView<Sidebar: View, Content: View, Detail: View>: View {
    /// The sidebar column content.
    let sidebar: Sidebar

    /// The content column (only used in three-column layouts).
    let content: Content

    /// The detail column content.
    let detail: Detail

    /// Whether this is a three-column layout.
    let isThreeColumn: Bool

    /// Binding to column visibility (optional).
    let columnVisibility: Binding<NavigationSplitViewVisibility>?

    /// Binding to the column on top when the split view collapses (optional).
    let preferredCompactColumn: Binding<NavigationSplitViewColumn>?

    @MainActor public var body: some View {
        // Through the style in the environment: a built-in style's body IS the
        // columns, and a custom one's `makeBody` draws around them.
        _NavigationSplitViewStyleHost(
            columns: _NavigationSplitViewCore(
                sidebar: sidebar,
                content: content,
                detail: detail,
                isThreeColumn: isThreeColumn,
                columnVisibility: columnVisibility,
                preferredCompactColumn: preferredCompactColumn
            ))
    }
}

// MARK: - Two-Column Initializers

extension NavigationSplitView where Content == EmptyView {
    /// Creates a two-column navigation split view.
    ///
    /// - Parameters:
    ///   - sidebar: The first column, usually a list to choose from.
    ///   - detail: The last column, showing what was chosen.
    public init(
        @ViewBuilder sidebar: () -> Sidebar,
        @ViewBuilder detail: () -> Detail
    ) {
        self.sidebar = sidebar()
        self.content = EmptyView()
        self.detail = detail()
        self.isThreeColumn = false
        self.columnVisibility = nil
        self.preferredCompactColumn = nil
    }

    /// Creates a two-column navigation split view with programmatic visibility control.
    ///
    /// - Parameters:
    ///   - columnVisibility: Whether the sidebar is showing; written back when the reader hides or shows it.
    ///   - sidebar: The first column, usually a list to choose from.
    ///   - detail: The last column, showing what was chosen.
    public init(
        columnVisibility: Binding<NavigationSplitViewVisibility>,
        @ViewBuilder sidebar: () -> Sidebar,
        @ViewBuilder detail: () -> Detail
    ) {
        self.sidebar = sidebar()
        self.content = EmptyView()
        self.detail = detail()
        self.isThreeColumn = false
        self.columnVisibility = columnVisibility
        self.preferredCompactColumn = nil
    }
}

// MARK: - Three-Column Initializers

extension NavigationSplitView {
    /// Creates a three-column navigation split view.
    ///
    /// - Parameters:
    ///   - sidebar: The first column, usually a list to choose from.
    ///   - content: The middle column, showing what the sidebar chose.
    ///   - detail: The last column, showing what was chosen.
    public init(
        @ViewBuilder sidebar: () -> Sidebar,
        @ViewBuilder content: () -> Content,
        @ViewBuilder detail: () -> Detail
    ) {
        self.sidebar = sidebar()
        self.content = content()
        self.detail = detail()
        self.isThreeColumn = true
        self.columnVisibility = nil
        self.preferredCompactColumn = nil
    }

    /// Creates a three-column navigation split view with programmatic visibility control.
    ///
    /// - Parameters:
    ///   - columnVisibility: Which leading columns are showing; written back when the reader changes them.
    ///   - sidebar: The first column, usually a list to choose from.
    ///   - content: The middle column, showing what the sidebar chose.
    ///   - detail: The last column, showing what was chosen.
    public init(
        columnVisibility: Binding<NavigationSplitViewVisibility>,
        @ViewBuilder sidebar: () -> Sidebar,
        @ViewBuilder content: () -> Content,
        @ViewBuilder detail: () -> Detail
    ) {
        self.sidebar = sidebar()
        self.content = content()
        self.detail = detail()
        self.isThreeColumn = true
        self.columnVisibility = columnVisibility
        self.preferredCompactColumn = nil
    }
}

// MARK: - Equatable Conformance

extension NavigationSplitView: Equatable where Sidebar: Equatable, Content: Equatable, Detail: Equatable {
    // Not `==`: an explicit `==` is one more overload in every `a == b` an importer type-checks (Q-API-1, 2026-12-13).
    @_implements(Equatable, ==(_:_:))
    public static func _isEqual(_ lhs: Self, _ rhs: Self) -> Bool {
        lhs.sidebar == rhs.sidebar && lhs.content == rhs.content && lhs.detail == rhs.detail && lhs.isThreeColumn == rhs.isThreeColumn
    }
}
