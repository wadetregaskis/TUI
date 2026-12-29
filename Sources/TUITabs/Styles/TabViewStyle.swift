//  🖥️ TUI — A Terminal UI framework for Swift
//  TabViewStyle.swift
//
//  The styles a TabView draws its tabs in: a protocol with a type per style,
//  as SwiftUI's is.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// MARK: - TabViewStyle

// Measured on macOS 15.8: `.automatic` and `.tabBarOnly` put a segmented tab bar
// in the window toolbar; `.grouped` is an `NSTabView` over a bordered box.
/// A specification for the appearance and interaction of a ``TabView``.
///
/// Set it with ``View/tabViewStyle(_:)``:
///
/// ```swift
/// TabView(selection: $tab) { … }
///     .tabViewStyle(.bordered)
/// ```
///
/// ## Built-in styles
///
/// | Style | Description |
/// |-------|-------------|
/// | ``automatic`` | The default: ``compact``. |
/// | ``tabBarOnly`` | A tab bar: ``compact``, as macOS draws it like the default. |
/// | ``grouped`` | A bar grouping the tabs over a box around the content: ``bordered``; in a compact size class, ``compact``'s strip. |
/// | ``sidebarAdaptable`` | A sidebar listing the tabs, its sections under their headers, beside the content; in a compact size class, ``compact``'s strip. |
/// | ``compact`` | **TUI-specific.** One border-free row of chips; the active one is filled. |
/// | ``bordered`` | **TUI-specific.** Box-drawn folder tabs joined to a box around the content; in a compact size class, ``compact``'s strip. |
/// | ``page`` | One page at a time, with a row of dots beneath that marks which; ← and → turn the page. See ``PageTabViewStyle``. |
///
/// What each draws for three tabs, the first selected, without its colours
/// (the selected chip of ``compact`` is the filled one):
///
/// ```text
/// .compact / .automatic   ▐ General ▌▐ Account ▌▐ Billing ▌
///                                      content
///
/// .bordered / .grouped     ╭─────────╮─────────┬─────────╮
///                          │ General │ Account │ Billing │
///                         ╭╯         ╰─────────┴─────────┴╮
///                         │            content            │
///                         ╰───────────────────────────────╯
///
/// .sidebarAdaptable       ●General │content
///                          Account │
///                          Billing │
///
/// .page                    content
///                           ● ○ ○
/// ```
///
/// The folder tabs of ``bordered`` and ``grouped`` minimise to the strip in a
/// horizontally compact size class under ``View/tabBarMinimizeBehavior(_:)``'s
/// `.automatic`, the default: in a terminal narrower than 80 columns, or
/// where the app writes `.compact` into `\.horizontalSizeClass`.
///
/// A terminal view has no window toolbar to host a segmented tab bar, so
/// `.automatic` and `.tabBarOnly` draw TUI's compact strip above the content,
/// and `.grouped` draws folder tabs over a bordered box.
///
/// Like TUI's other style protocols this one has no requirements, and the
/// framework reads a style off its type: a type of the app's own draws as
/// ``automatic``.
///
/// ## Performance
///
/// The built-in styles conform to `Equatable` so TUI can skip redundant redraws
/// beneath ``View/tabViewStyle(_:)``.
@preconcurrency @MainActor
public protocol TabViewStyle {}

/// The default tab view style: in TUI, ``CompactTabViewStyle``.
///
/// `Equatable` for the reason given under ``TabViewStyle``.
nonisolated public struct DefaultTabViewStyle: TabViewStyle, Equatable, Sendable {
    /// Creates the default tab view style.
    public init() {}
}

/// A single, border-free row of tabs: the active tab is marked by a filled
/// chip rather than box-drawing chrome. The most space-efficient style.
///
/// TUI-specific. `Equatable` for the reason given under ``TabViewStyle``.
nonisolated public struct CompactTabViewStyle: TabViewStyle, Equatable, Sendable {
    /// Creates a compact tab view style.
    public init() {}
}

/// A row of box-drawing-separated folder tabs joined to a box around the
/// content — more decorative, and two lines taller than ``CompactTabViewStyle``.
///
/// TUI-specific. `Equatable` for the reason given under ``TabViewStyle``.
nonisolated public struct BorderedTabViewStyle: TabViewStyle, Equatable, Sendable {
    /// Creates a bordered tab view style.
    public init() {}
}

/// A tab view style that shows only a bar of tabs: in TUI the compact
/// strip, since macOS draws this style just as it draws the default.
///
/// `Equatable` for the reason given under ``TabViewStyle``.
nonisolated public struct TabBarOnlyTabViewStyle: TabViewStyle, Equatable, Sendable {
    /// Creates a tab-bar-only tab view style.
    public init() {}
}

/// A tab view style that keeps the tabs and their content together: the
/// tabs sit on top of a box around the content, which in TUI is the bordered
/// folder strip (macOS draws an `NSTabView`).
///
/// `Equatable` for the reason given under ``TabViewStyle``.
nonisolated public struct GroupedTabViewStyle: TabViewStyle, Equatable, Sendable {
    /// Creates a grouped tab view style.
    public init() {}
}

// Measured on macOS 15.8: an `NSSplitView` whose leading pane is an outline list
// of the tabs, a `TabSection`'s header above its tabs, and a badge at a row's trailing edge.
/// A tab view style that adapts to each platform, and on macOS always shows a
/// sidebar: in TUI too, a sidebar listing the tabs — each section under its
/// header, each tab with its badge — beside the selected tab's content.
///
/// The sidebar is a `List`: the arrow keys and a click choose a tab, a disabled
/// tab is stepped over, and the keyboard reaches the content after it.
/// ``View/tabViewSidebarHeader(content:)``,
/// ``View/tabViewSidebarFooter(content:)`` and
/// ``View/tabViewSidebarBottomBar(content:)`` add views above and below it.
///
/// In a horizontally compact size class, as on iPhone, it draws the default
/// strip of its tabs over the content instead: no sidebar-only tabs, no
/// section headers. A terminal's size class is compact where it is narrower
/// than 80 columns, or where the app writes `.compact` into
/// `\.horizontalSizeClass`.
///
/// `Equatable` for the reason given under ``TabViewStyle``.
nonisolated public struct SidebarAdaptableTabViewStyle: TabViewStyle, Equatable, Sendable {
    /// Creates a sidebar-adaptable tab view style.
    public init() {}
}

extension TabViewStyle where Self == SidebarAdaptableTabViewStyle {
    /// A tab view style that displays a sidebar of the tabs beside the content.
    public static var sidebarAdaptable: SidebarAdaptableTabViewStyle { SidebarAdaptableTabViewStyle() }
}

extension TabViewStyle where Self == TabBarOnlyTabViewStyle {
    /// Shows only a bar of tabs: in TUI, the compact strip.
    public static var tabBarOnly: TabBarOnlyTabViewStyle { TabBarOnlyTabViewStyle() }
}

extension TabViewStyle where Self == GroupedTabViewStyle {
    /// Draws the tabs as folder tabs on top of a box that holds the content.
    public static var grouped: GroupedTabViewStyle { GroupedTabViewStyle() }
}

extension TabViewStyle where Self == DefaultTabViewStyle {
    /// The default tab view style: ``TabViewStyle/compact`` in TUI.
    public static var automatic: DefaultTabViewStyle { DefaultTabViewStyle() }
}

extension TabViewStyle where Self == CompactTabViewStyle {
    /// A single, border-free row of tabs. TUI-specific.
    public static var compact: CompactTabViewStyle { CompactTabViewStyle() }
}

extension TabViewStyle where Self == BorderedTabViewStyle {
    /// Folder tabs joined to a box around the content. TUI-specific.
    public static var bordered: BorderedTabViewStyle { BorderedTabViewStyle() }
}

// MARK: - How a style draws

/// How a tab view draws its strip — what the core reads off a style.
enum _TabStripLook: Equatable {
    /// One border-free row of chips.
    case compact
    /// Folder tabs over a box.
    case bordered
    /// No strip: a sidebar beside the content lists the tabs.
    case sidebar
    /// No strip: one page at a time, with a row of dots beneath
    /// (``PageTabViewStyle``).
    case page
}

extension TabViewStyle {
    /// How this style draws the strip. A style of the app's own draws as the
    /// default does.
    nonisolated var stripLook: _TabStripLook {
        switch self {
        case is BorderedTabViewStyle, is GroupedTabViewStyle: .bordered
        case is SidebarAdaptableTabViewStyle: .sidebar
        case is PageTabViewStyle: .page
        default: .compact
        }
    }
}

extension EnvironmentValues {
    // Decisions B3 (iPhone's tab bar), B96 (a minimizing bar).
    /// How the tab views here draw their strip: their style's look, but in a
    /// horizontally compact size class the default strip for a
    /// `.sidebarAdaptable` tab view, as it shows a tab bar on iPhone, and for
    /// a `.bordered` or `.grouped` one whose bar minimises, as under
    /// `.automatic` (``View/tabBarMinimizeBehavior(_:)``).
    var tabStripLook: _TabStripLook {
        let look = tabViewStyle.stripLook
        guard horizontalSizeClass == .compact else { return look }
        switch look {
        case .compact, .sidebar: return .compact
        // Pages are pages in every size class, as on iPhone.
        case .page: return .page
        case .bordered: return tabBarMinimizeBehavior.minimizesWhenCompact ? .compact : .bordered
        }
    }
}

// MARK: - Environment

extension EnvironmentValues {
    /// Environment key for the tab view style.
    private struct TabViewStyleKey: EnvironmentKey {
        static var defaultValue: any TabViewStyle { DefaultTabViewStyle() }
    }

    /// The style ``TabView``s in this environment draw in. Set with
    /// ``View/tabViewStyle(_:)``.
    public var tabViewStyle: any TabViewStyle {
        get { self[TabViewStyleKey.self] }
        set { self[TabViewStyleKey.self] = newValue }
    }
}

extension View {
    /// Sets the style for tab views within this view.
    ///
    /// - Parameter style: The style to apply.
    nonisolated public func tabViewStyle<S: TabViewStyle>(_ style: S) -> some View {
        environment(\.tabViewStyle, style)
    }
}
