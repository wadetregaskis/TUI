//  🖥️ TUI — A Terminal UI framework for Swift
//  TabViewSidebar.swift
//
//  The sidebar a `.sidebarAdaptable` tab view lists its tabs in, and the
//  environment values that say where a tab view's tabs are. The views it takes
//  above and below them are in TabViewSidebarAccessories.swift.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUILists
import TUIView

// MARK: - The sidebar layout

// Decisions B3: a tab bar in a compact size class, as on iPhone.
/// A `.sidebarAdaptable` tab view: a sidebar listing the tabs beside the
/// selected tab's content, with a rule between them.
///
/// Composed rather than drawn: the sidebar is a `List` — its sections under
/// their headers, a tab's badge at its row's trailing edge, a disabled tab
/// stepped over — and the content is the tab view's own core, told by the
/// style to draw no strip. The sidebar hugs its widest row.
///
/// In a horizontally compact size class there is no sidebar: the core draws
/// the strip's tabs as a strip over the content, as a sidebar-adaptable tab
/// view shows a tab bar on iPhone. The core keeps its place in
/// either, so the selected tab's content keeps its state when the class
/// changes.
struct _TabSidebarLayout: View {
    /// The tabs the sidebar lists, in order.
    let tabs: [_RawTab]

    /// The tabs a strip shows, in a compact size class: every tab not placed
    /// only in a sidebar.
    let stripTabs: [_RawTab]

    /// The selected tab's value.
    let selection: Binding<AnyHashable>

    @Environment(\.tabViewSidebarAccessories) private var accessories

    /// `.contentToolbar(for: .tabViewSidebar)`'s, from TUIFoundation, where
    /// its toolbar-content form (TUIChrome) can write it too.
    @Environment(\.tabViewSidebarToolbar) private var toolbar

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        let compact = horizontalSizeClass == .compact
        let handedOn = _InheritedTabViewSidebarAccessories(
            header: accessories.header, footer: accessories.footer, bottomBar: accessories.bottomBar,
            toolbar: toolbar)
        _TabViewSidebarAccessoryModifier(content: drawn(compact: compact)) { environment in
            // Spent: drawn here. Left in place, a view in the environment,
            // which no stamp can compare, kept every memo in every tab's
            // content from serving (H-91, FSTY-4). Above, they stay
            // uncomparable, so nothing between the modifier that wrote them
            // and here serves an old one. A sidebar tab view nested in a tab
            // still draws each it sets none of, as SwiftUI's does (H91-NESTED):
            // handed on under a key no stamp compares, which it records a
            // read of where it takes one.
            environment.inheritedTabViewSidebarAccessories = handedOn
            environment.tabViewSidebarAccessories = _TabViewSidebarAccessories()
            environment.tabViewSidebarToolbar = nil
        }
    }

    /// The sidebar beside the content, or the content alone where `compact`.
    private func drawn(compact: Bool) -> some View {
        HStack(alignment: .top, spacing: 0) {
            if !compact {
                VStack(alignment: .leading, spacing: 0) {
                    // Fixed on its own as well as in the column: a list has no
                    // ideal width (SwiftUI's has none), so beside a toolbar or
                    // a bottom bar, which do, the column took theirs and cut
                    // the tabs to it. Fixed here, the list answers its hugged
                    // width, and the column is the wider of the two.
                    _TabSidebarList(
                        tabs: tabs, header: accessories.header, footer: accessories.footer, selection: selection
                    )
                    .fixedSize(horizontal: true, vertical: false)
                    if let toolbar { toolbar }
                    if let bottomBar = accessories.bottomBar { bottomBar }
                }
                .fixedSize(horizontal: true, vertical: false)
                Divider()
            }
            _TabViewCore(selection: selection, tabs: compact ? stripTabs : tabs)
        }
    }
}

/// The sidebar's list of tabs: a section per run of tabs, under the header of
/// the ``TabSection`` they were declared in (none for tabs outside one), with
/// the sidebar's header as its first row and its footer as its last.
private struct _TabSidebarList: View {
    let tabs: [_RawTab]
    let header: AnyView?
    let footer: AnyView?
    let selection: Binding<AnyHashable>

    /// The tab view's spring loading behaviour, which a tab without one of its
    /// own follows.
    @Environment(\.springLoadingBehavior) private var springLoading

    /// The customisation the tab view is bound to, which a person moving the
    /// identified sections writes their order through.
    @Environment(\.tabViewCustomization) private var customization

    /// The tabs, in runs of consecutive tabs of one section — or of none —
    /// each the list's section, with that section's header and actions: each
    /// section's, and each stretch between sections. A run's rows are its
    /// tabs' places in ``tabs``, each with what its row draws
    /// (``_TabRowLook``).
    ///
    /// A section's run is known by its section's ordinal, wherever the
    /// customisation puts it, so its fold and focus follow it; a stretch
    /// between sections by a negative number. A section a customisation
    /// identifies is movable where one is bound.
    private var runs: [_SidebarSection] {
        var runs: [_SidebarSection] = []
        // The section the last run's tabs were declared in, `nil` for none.
        var runSection: Int?
        for index in tabs.indices {
            let section = tabs[index].section
            let row = _SidebarRow(place: index, look: AnyHashable(look(of: tabs[index])))
            if !runs.isEmpty, runSection == section?.ordinal {
                runs[runs.count - 1].rows.append(row)
            } else {
                runs.append(
                    _SidebarSection(
                        id: section?.ordinal ?? -1 - runs.count, header: section?.header,
                        headerLook: section?.headerLook, actions: section?.actions, rows: [row],
                        isMovable: section?.customizationID != nil))
            }
            runSection = section?.ordinal
        }
        return runs
    }

    /// Writes a new order of the identified sections, by their ordinals,
    /// through the bound customisation; `nil` where none is bound.
    private var moveSections: (([Int]) -> Void)? {
        guard let binding = customization?.binding else { return nil }
        var identifiers: [Int: String] = [:]
        for tab in tabs {
            if let section = tab.section, let id = section.customizationID { identifiers[section.ordinal] = id }
        }
        return { order in binding.wrappedValue.orderSections(order.compactMap { identifiers[$0] }) }
    }

    /// What `tab`'s row draws and does, as ``row(_:)`` makes it.
    private func look(of tab: _RawTab) -> _TabRowLook {
        let interactions = tab.interactions
        let popoversShown = interactions.popovers.map(\.isPresented.wrappedValue)
        // What the look cannot compare: a view of the app's own the row
        // draws — its label, a popover it shows — or a closure of the app's
        // it calls, a drag's payload or a drop's action — or its swipe
        // actions, buttons of the app's that the row draws while revealed.
        let uncomparable =
            tab.customLabel != nil || popoversShown.contains(true) || interactions.dragPayload != nil
            || !interactions.drops.isEmpty || !tab.swipeActions.isEmpty
        return _TabRowLook(
            value: tab.value, title: tab.title, icon: tab.icon.map { _TabRowIcon(content: $0.content) },
            badge: tab.badgeSuffix.isEmpty ? nil : tab.badge?.displayText,
            isDisabled: tab.isDisabled, springLoads: tab.springLoads(inheriting: springLoading),
            hasContextMenu: interactions.contextMenu != nil, popoversShown: popoversShown,
            drawnAfresh: uncomparable ? _DrawnAfresh() : nil)
    }

    /// The row the selection names, by its place in ``tabs``.
    private var rowSelection: Binding<Int?> {
        let tabs = self.tabs
        let selection = self.selection
        return Binding(
            get: { tabs.firstIndex { $0.value == selection.wrappedValue } },
            set: { index in
                guard let index, tabs.indices.contains(index), !tabs[index].isDisabled else { return }
                selection.wrappedValue = tabs[index].value
            })
    }

    var body: some View {
        // Shift+F10 opens the selected tab's context menu while the list has
        // the focus, and Ctrl-R and Copy take its drag.
        _TabSidebarMenuKeys(
            content: list, selection: selection,
            hasMenusOrDrags: tabs.contains { $0.interactions.contextMenu != nil || $0.interactions.dragPayload != nil })
    }

    /// The sidebar list, which TUILists builds: a `.sidebar` `List` of the
    /// runs, each a section under its header with its actions, between the
    /// sidebar's header and footer (`_SidebarSectionList`, which says why it
    /// is built there).
    private var list: some View {
        _SidebarSectionList(
            sections: runs, header: header, footer: footer, selection: rowSelection, moveSections: moveSections
        ) { index in
            row(index)
        }
        // A tab's title is chrome, not text to select. Under an enabled scope
        // around the tab view, the list kept a press on one for a selection
        // (`PressRole.rows`): a click selected no tab, and a draggable tab
        // could not be dragged by its title. Here a press is the list's, as
        // a press on a strip's chip is the strip's.
        .textSelection(.disabled)
    }

    /// One tab's row: its label — a label view of the app's own drawn as
    /// itself — and its badge, faint and stepped over when the tab is
    /// disabled. Keyed by the tab's place, which is what the selection binds:
    /// no `.tag(_:)`, so the badge can be the row's outermost modifier, where
    /// the list reads it.
    ///
    /// A drag held still over the row selects its tab, as a pause over a
    /// strip's chip does.
    ///
    /// Its context menu, popovers, drag and drops hang from the row — the
    /// label, as the list draws it (`_TabInteractionsHost`); its swipe
    /// actions are the list row's own (`tabSwipeActions(_:)`).
    private func row(_ index: Int) -> some View {
        let tab = tabs[index]
        let badge: String? = tab.badgeSuffix.isEmpty ? nil : tab.badge?.displayText
        let selection = self.selection
        return _SpringLoadedRegion(
            content: interactive(label(of: tab), tab), isEnabled: tab.springLoads(inheriting: springLoading),
            activate: { selection.wrappedValue = tab.value }
        )
        .disabled(tab.isDisabled)
        .selectionDisabled(tab.isDisabled)
        .tabSwipeActions(tab.isDisabled ? _TabSwipeActions() : tab.swipeActions)
        .badge(badge)
    }

    /// `label` with the tab's interactions, where it has any.
    @ViewBuilder
    private func interactive(_ label: some View, _ tab: _RawTab) -> some View {
        if tab.interactions.isEmpty {
            label
        } else {
            // Its menu's opener goes where `_TabSidebarMenuKeys` put it.
            _TabInteractionsHost(content: label, traits: tab.interactions, value: tab.value, title: tab.title)
        }
    }

    /// A tab's label in the sidebar: the app's own label view, or the title —
    /// after the picture an `image:` initialiser named, in the two cells a
    /// symbol takes.
    ///
    /// The app's own is drawn afresh on every frame: its row's look
    /// (``_TabRowLook``) cannot say what it draws, so the look never matches
    /// the last (``_DrawnAfresh``).
    @ViewBuilder
    private func label(of tab: _RawTab) -> some View {
        if let customLabel = tab.customLabel {
            customLabel
        } else if let icon = tab.icon {
            TUIFoundation.Label { Text(verbatim: tab.title) } icon: { DefaultTabLabel.icon(icon) }
        } else {
            Text(verbatim: tab.title)
        }
    }
}

/// What a tab's sidebar row draws and does, compared to decide whether the
/// list's row memo may serve it (``_SidebarRow``): which tab it is, its title
/// and badge, whether it is disabled or spring-loads, whether a context menu
/// and popovers hang from it and whether each popover is showing.
///
/// Which tab, by its value: the row registers what it does under it — its
/// menu's opener, the selection a pause over it makes — and a row served for
/// a tab that left, whose place another took looking just the same, did it
/// for the one that left.
///
/// What a menu holds is not here: the row draws only its presence, and an
/// open menu is state of the row's own, whose change clears its memo. What
/// the look cannot compare — a view of the app's own the row draws, a closure
/// of the app's it calls — makes the row drawn afresh (``drawnAfresh``).
private struct _TabRowLook: Hashable {
    let value: AnyHashable
    let title: String
    let icon: _TabRowIcon?
    let badge: String?
    let isDisabled: Bool
    let springLoads: Bool
    let hasContextMenu: Bool
    let popoversShown: [Bool]
    /// A part of the row the look cannot compare — a label view of the app's
    /// own, a popover's content while it shows, a drag's payload, a drop's
    /// action, swipe actions — or `nil` for none: the row is drawn afresh every frame
    /// (``_DrawnAfresh``).
    let drawnAfresh: _DrawnAfresh?
}

/// The picture a tab's row draws, in its look: the picture's content, which
/// names its source, compared as `Image`'s own equality compares it. It
/// hashes as nothing, which equal values do alike; the rest of the look
/// tells rows apart.
private struct _TabRowIcon: Hashable {
    let content: Image.Content

    func hash(into hasher: inout Hasher) {}
}

/// A mark in a row's look that only it compares equal to, made anew with
/// each look: a look holding one never matches the last, so the list's row
/// memo misses that row on every frame and it is drawn afresh — for a row
/// that draws or calls what its look cannot compare, a view or a closure of
/// the app's own. Served, the row replayed a drop's action, say, from a frame
/// when its tab looked the same.
///
/// It is the row's own memo that misses, and only it. The memos around the
/// tab view are keyed by what the app hands them, which the app's view is a
/// function of, and keep what they kept. A read no memo keys on, which the
/// row declared before, turned every one of them off on every frame — an
/// `.equatable()` around the tab view, a row of a loop it is in.
private final class _DrawnAfresh: Hashable {
    static func == (lhs: _DrawnAfresh, rhs: _DrawnAfresh) -> Bool { lhs === rhs }

    func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(self))
    }
}

// MARK: - Where the tabs are

/// Where a tab view draws its tabs.
public struct TabBarPlacement: Hashable, Sendable {
    /// Which placement this is.
    private let name: String

    // Measured on macOS 15.8 for `.automatic`, `.tabBarOnly` and `.grouped`.
    /// The bar of tabs above a tab view's content: where every TUI tab view
    /// style except `.sidebarAdaptable` puts them, matching macOS.
    public static let topBar = Self(name: "topBar")

    /// A bar of tabs below the content. No TUI tab view style puts its tabs
    /// there.
    public static let bottomBar = Self(name: "bottomBar")

    /// The sidebar of a tab view: a `.sidebarAdaptable` one's.
    public static let sidebar = Self(name: "sidebar")

    /// Tabs floating beside a window, as visionOS draws them. No TUI tab view
    /// style puts its tabs there.
    public static let ornament = Self(name: "ornament")

    /// Dots that mark which page shows, in place of tabs. No TUI tab view
    /// style puts its tabs there.
    public static let pageIndicator = Self(name: "pageIndicator")
}

extension EnvironmentValues {
    // Matches macOS 15.8's reported values.
    /// Where the enclosing tab view draws its tabs: ``TabBarPlacement/topBar``
    /// inside a tab view that draws a strip, ``TabBarPlacement/sidebar``
    /// inside a `.sidebarAdaptable` one, and `nil` outside any.
    public var tabBarPlacement: TabBarPlacement? { tabBarPlacementValue }

    /// The tab view's placement of its tabs, for its content.
    private struct TabBarPlacementKey: EnvironmentKey {
        static let defaultValue: TabBarPlacement? = nil
    }

    /// ``tabBarPlacement``, as the tab view writes it.
    var tabBarPlacementValue: TabBarPlacement? {
        get { self[TabBarPlacementKey.self] }
        set { self[TabBarPlacementKey.self] = newValue }
    }

    // Matches macOS 15.8.
    /// Whether the enclosing tab view shows its sections as sections: `true`
    /// inside a `.sidebarAdaptable` tab view, whose sidebar lists each section
    /// under its header, and `false` in a strip, which lists a section's tabs
    /// among the others.
    public var isTabBarShowingSections: Bool { tabBarShowingSections }

    /// Whether the tab view shows its sections, for its content.
    private struct TabBarShowingSectionsKey: EnvironmentKey {
        static let defaultValue = false
    }

    /// ``isTabBarShowingSections``, as the tab view writes it.
    var tabBarShowingSections: Bool {
        get { self[TabBarShowingSectionsKey.self] }
        set { self[TabBarShowingSectionsKey.self] = newValue }
    }

    /// The placement of the tab view's bottom accessory: always `nil`, as on
    /// macOS, which has no bottom accessory to place.
    public var tabViewBottomAccessoryPlacement: TabViewBottomAccessoryPlacement? { nil }
}

/// Where a tab view puts its bottom accessory, the view iOS shows by its
/// tab bar.
///
/// The accessory is an iOS one (`tabViewBottomAccessory(content:)`, which macOS
/// does not have), so ``EnvironmentValues/tabViewBottomAccessoryPlacement`` is
/// always `nil` here, as it is on macOS.
public enum TabViewBottomAccessoryPlacement: Hashable, Sendable {
    /// Beside the tab bar, which has shrunk to make room.
    case inline
    /// Full size, above the tab bar.
    case expanded
}

// MARK: - Environment without reflection

extension _TabSidebarLayout: ResolvesOwnEnvironment {
    package func resolveOwnEnvironment(_ environment: EnvironmentValues) {
        _accessories.resolveEnvironment(environment)
        _toolbar.resolveEnvironment(environment)
        _horizontalSizeClass.resolveEnvironment(environment)
    }
}

extension _TabSidebarList: ResolvesOwnEnvironment {
    package func resolveOwnEnvironment(_ environment: EnvironmentValues) {
        _springLoading.resolveEnvironment(environment)
        _customization.resolveEnvironment(environment)
    }
}
