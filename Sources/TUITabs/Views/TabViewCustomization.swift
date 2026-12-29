//  🖥️ TUI — A Terminal UI framework for Swift
//  TabViewCustomization.swift
//
//  What a person changed about a `.sidebarAdaptable` tab view's sidebar —
//  which tabs it shows, and in what order — and the modifiers that identify
//  tabs and sections to it.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import TUIFoundation
import TUIView

// MARK: - TabViewCustomization

// Measured on macOS 15.8: `.hidden` removes a tab from the sidebar but not from a tab strip.
/// What a person has changed in a `.sidebarAdaptable` tab view's sidebar:
/// which tabs it shows, and in what order.
///
/// Bind a `.sidebarAdaptable` tab view to one with
/// ``View/tabViewCustomization(_:)``, and give the tabs and sections that may
/// be customised a ``TabContent/customizationID(_:)``. The value records what
/// has been changed and nothing else: a tab's sidebar visibility reads
/// `.automatic` until something sets it, and a section's tab order reads `nil`
/// while its tabs keep their declared order.
///
/// ```swift
/// @AppStorage("sidebar") private var customization: TabViewCustomization
///
/// TabView {
///     Tab("Home", systemImage: "house") { HomeView() }
///         .customizationID("com.myApp.home")
///     TabSection("Categories") {
///         Tab("Climate", systemImage: "fan") { ClimateView() }
///             .customizationID("com.myApp.climate")
///     }
///     .customizationID("com.myApp.categories")
/// }
/// .tabViewStyle(.sidebarAdaptable)
/// .tabViewCustomization($customization)
/// ```
///
/// A tab whose sidebar visibility is `.hidden` is left out of the sidebar —
/// not out of a tab strip, which customisation does not change, matching macOS.
/// A section's tab order, and the order of the
/// sections, are applied to the sidebar when the value holds one. A person
/// reorders the identified sections in the sidebar, as macOS lets them be
/// dragged: from the keyboard with a section's header focused — Ctrl-R, the
/// arrows, then Return, as a list's row is moved — or by dragging a header
/// onto another; the new order is written through the binding. Nothing in
/// TUI sets a section's tab order, so only a decoded value has one.
///
/// It is `Codable`, so it can be persisted as is. The encoding is TUI's own,
/// not SwiftUI's, which is private.
public struct TabViewCustomization: Equatable, Sendable, Codable {
    /// Each tab's stated sidebar visibility, by identifier. A tab with no
    /// entry is `.automatic`.
    private var sidebarVisibilities: [String: Visibility] = [:]

    /// Each section's tab order, by the section's identifier, once something
    /// has reordered its tabs.
    private var tabOrders: [String: [String]] = [:]

    /// The order of the identified sections, once something has reordered
    /// them; `nil` while they keep their declared order.
    private var sectionOrder: [String]?

    /// Creates an empty tab view customization: every tab shown as its
    /// content declares, in the declared order.
    public init() {}

    /// What a person has changed about one tab section.
    public struct SectionCustomization: Equatable, Sendable {
        /// The section's tabs in the order a person put them, by their
        /// customisation identifiers, or `nil` while they keep the order they
        /// were declared in.
        public fileprivate(set) var tabOrder: [String]?

        /// Puts the section's tabs back in the order they were declared in.
        public mutating func resetTabOrder() {
            tabOrder = nil
        }
    }

    /// What a person has changed about one tab.
    public struct TabCustomization: Equatable, Sendable {
        /// The visibility of the tab in the sidebar: `.hidden` leaves it out,
        /// and `.automatic` and `.visible` show it.
        public var sidebarVisibility: Visibility
    }

    /// The customisations made to the section with this customisation
    /// identifier.
    public subscript(section id: String) -> SectionCustomization {
        get { SectionCustomization(tabOrder: tabOrders[id]) }
        set { tabOrders[id] = newValue.tabOrder }
    }

    /// The customisations made to the tab with this customisation identifier.
    ///
    /// Setting `.automatic` forgets what was set before.
    public subscript(tab id: String) -> TabCustomization {
        get { TabCustomization(sidebarVisibility: sidebarVisibilities[id] ?? .automatic) }
        set {
            let visibility = newValue.sidebarVisibility
            sidebarVisibilities[id] = visibility == .automatic ? nil : visibility
        }
    }

    /// Resets the order of the sections back to the order they are declared
    /// in.
    public mutating func resetSectionOrder() {
        sectionOrder = nil
    }

    /// Orders the identified sections `ids` lists as it lists them — what a
    /// person moving a section in the sidebar writes, for the sections it
    /// shows with a header.
    ///
    /// They take the places the stored order gave them, and one it did not
    /// list a place at its end; every other section it lists keeps its own.
    /// Written over with `ids` alone, a section the sidebar did not show — its
    /// tabs all hidden for now, or no header to move it by — lost its place,
    /// and went back to where it was declared: moving one section moved
    /// another.
    mutating func orderSections(_ ids: [String]) {
        // Each once: a stated order ranks only an identifier's first place.
        var listed = Set<String>()
        var order = (sectionOrder ?? []).filter { listed.insert($0).inserted }
        var moving = Set<String>()
        let ids = ids.filter { moving.insert($0).inserted }
        var places = order.indices.filter { moving.contains(order[$0]) }
        for id in ids where !listed.contains(id) {
            places.append(order.count)
            order.append(id)
        }
        for (place, id) in zip(places, ids) {
            order[place] = id
        }
        sectionOrder = order
    }

    /// Resets every tab's visibility back to its default.
    public mutating func resetVisibility() {
        sidebarVisibilities = [:]
    }

    // MARK: Applying it

    /// The tabs a sidebar lists, as this customisation arranges them: a tab
    /// whose sidebar visibility is `.hidden` left out, each identified
    /// section's tabs in its stated order, and the identified sections in the
    /// stated order, each taking a slot an identified section had.
    func arrangedSidebar(_ tabs: [_RawTab]) -> [_RawTab] {
        let shown = tabs.filter { tab in
            tab.customizationID.map { self[tab: $0].sidebarVisibility != .hidden } ?? true
        }
        // The sidebar's runs: a section's tabs, or the loose tabs between.
        var runs: [[_RawTab]] = []
        for tab in shown {
            if let last = runs.last?.last, last.section?.ordinal == tab.section?.ordinal {
                runs[runs.count - 1].append(tab)
            } else {
                runs.append([tab])
            }
        }
        runs = runs.map { run in
            guard let id = run.first?.section?.customizationID, let order = tabOrders[id] else { return run }
            return Self.arranged(run, by: order, id: \.customizationID)
        }
        if let sectionOrder {
            runs = Self.arranged(runs, by: sectionOrder) { $0.first?.section?.customizationID }
        }
        return runs.flatMap { $0 }
    }

    /// `items` with those `id` ranks in `order` moved, in that order, into the
    /// slots ranked items had; any other item keeps its own slot.
    private static func arranged<Item>(_ items: [Item], by order: [String], id: (Item) -> String?) -> [Item] {
        let rank = Dictionary(order.enumerated().map { ($1, $0) }) { first, _ in first }
        func position(_ item: Item) -> Int? { id(item).flatMap { rank[$0] } }
        let slots = items.indices.filter { position(items[$0]) != nil }
        let sorted = slots.map { items[$0] }.sorted { (position($0) ?? 0) < (position($1) ?? 0) }
        var result = items
        for (slot, item) in zip(slots, sorted) {
            result[slot] = item
        }
        return result
    }

    // MARK: Coding

    private enum CodingKeys: String, CodingKey {
        case sidebarVisibility, tabOrder, sectionOrder
    }

    /// Creates a customisation by decoding one this type encoded.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let stated = try container.decodeIfPresent([String: String].self, forKey: .sidebarVisibility) ?? [:]
        sidebarVisibilities = stated.compactMapValues { name in
            switch name {
            case "visible": .visible
            case "hidden": .hidden
            default: nil
            }
        }
        tabOrders = try container.decodeIfPresent([String: [String]].self, forKey: .tabOrder) ?? [:]
        sectionOrder = try container.decodeIfPresent([String].self, forKey: .sectionOrder)
    }

    /// Encodes this customization: the stated sidebar visibilities by tab
    /// identifier, each reordered section's tab order, and the section order
    /// when one was set.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(
            sidebarVisibilities.mapValues { $0 == .hidden ? "hidden" : "visible" }, forKey: .sidebarVisibility)
        try container.encode(tabOrders, forKey: .tabOrder)
        try container.encodeIfPresent(sectionOrder, forKey: .sectionOrder)
    }
}

// MARK: - Binding a tab view to one

/// The customisation a tab view is bound to: its value as it last drew, and
/// the binding a person's reordering of the sidebar's sections writes through.
///
/// Compared by the value alone, so it compares where a binding would not and
/// the render memos below the tab view stay on; it changes exactly when what
/// the sidebar draws from it does. The binding a memo below replays is the
/// last frame's, which writes where this frame's does: to the app's storage.
struct _BoundTabViewCustomization: Equatable {
    let value: TabViewCustomization
    let binding: Binding<TabViewCustomization>

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.value == rhs.value }
}

extension EnvironmentValues {
    private struct TabViewCustomizationKey: EnvironmentKey {
        // Computed, not stored: a binding is not `Sendable`, so a stored default
        // would be a global the compiler cannot prove safe, and `nil` costs
        // nothing to make.
        static var defaultValue: _BoundTabViewCustomization? { nil }
    }

    /// The customisation a tab view below applies to its sidebar, bound with
    /// ``View/tabViewCustomization(_:)`` (``_BoundTabViewCustomization``).
    var tabViewCustomization: _BoundTabViewCustomization? {
        get { self[TabViewCustomizationKey.self] }
        set { self[TabViewCustomizationKey.self] = newValue }
    }
}

extension View {
    /// Binds a tab view's sidebar to a record of what a person has changed in
    /// it.
    ///
    /// Only the ``TabViewStyle/sidebarAdaptable`` style supports
    /// customization: its sidebar leaves out a tab the customisation hides
    /// and lists the tabs in any order it states, and a person moving an
    /// identified section there writes its new order through the binding. See
    /// ``TabViewCustomization``.
    ///
    /// - Parameter customization: The customisation, or `nil` for none.
    nonisolated public func tabViewCustomization(_ customization: Binding<TabViewCustomization>?) -> some View {
        environment(
            \.tabViewCustomization,
            customization.map { _BoundTabViewCustomization(value: $0.wrappedValue, binding: $0) })
    }
}

// MARK: - Identifying tabs and sections

extension TabContent {
    /// Names this tab or tab section for a ``TabViewCustomization``, which
    /// records changes to it under this name.
    ///
    /// On a ``TabSection`` it identifies the section; on a ``Tab``, the tab.
    ///
    /// - Parameter id: The customisation identifier.
    public func customizationID(_ id: String) -> some TabContent<TabValue> {
        _TabCustomizationIDContent(content: self, id: id)
    }

    // Measured on macOS 15.8: hiding a tab for `.tabBar` or `.automatic` leaves it in both the tab
    // bar and the sidebar, with or without a customisation bound.
    /// Says whether this tab or tab section starts out shown in the
    /// placements given.
    ///
    /// Matching macOS, hiding a tab for `.tabBar` or `.automatic` leaves it in
    /// both the tab bar and the sidebar, with or without a customisation bound;
    /// the placement it acts on, `.sidebar`, is not one macOS has.
    ///
    /// - Parameters:
    ///   - visibility: Whether it starts out shown.
    ///   - placements: The placements it applies to.
    public func defaultVisibility(
        _ visibility: Visibility, for placements: AdaptableTabBarPlacement...
    ) -> some TabContent<TabValue> {
        self
    }

    /// Says how far a person may customise this tab or tab section in the
    /// placements given.
    ///
    /// macOS has one behaviour, ``TabCustomizationBehavior/automatic``, which
    /// is every tab's already.
    ///
    /// - Parameters:
    ///   - behavior: How far it may be customised.
    ///   - placements: The placements it applies to.
    public func customizationBehavior(
        _ behavior: TabCustomizationBehavior, for placements: AdaptableTabBarPlacement...
    ) -> some TabContent<TabValue> {
        self
    }
}

/// Tab content with a customisation identifier: its section's, when the
/// content is a section, else its tabs'.
struct _TabCustomizationIDContent<Content: TabContent>: TabContent, _TabContentPrimitive {
    typealias TabValue = Content.TabValue

    let content: Content
    let id: String

    var body: _TabCustomizationIDContent<Content> {
        return self  // swiftlint:disable:this implicit_return
    }

    func appendTabs(to tabs: inout _TabList) {
        tabs.identifying(id) { TUITabs.appendTabs(content, to: &$0) }
    }
}

// MARK: - Placements and behaviors

/// A place a `.sidebarAdaptable` tab view can show its tabs, for the
/// visibility and customisation modifiers to name.
public struct AdaptableTabBarPlacement: Hashable, Sendable {
    /// Which placement this is.
    private let name: String

    /// Wherever the tab view puts its tabs.
    public static let automatic = Self(name: "automatic")

    /// The bar of tabs, rather than the sidebar.
    public static let tabBar = Self(name: "tabBar")
}

/// How far a person may customise a tab or tab section.
public struct TabCustomizationBehavior: Equatable, Sendable {
    /// Which behaviour this is.
    private let name: String

    /// As far as the tab view allows.
    public static var automatic: Self { Self(name: "automatic") }
}

// MARK: - Persisting it

// SwiftUI's forms take a `UserDefaults`, which TUI has only on Apple
// platforms (decisions A18): there each takes one, and elsewhere none.

#if canImport(Darwin)
    extension SceneStorage {
        /// Saves a tab view customisation with the scene under `key`, and
        /// restores it when the scene comes back.
        ///
        /// - Parameters:
        ///   - wrappedValue: The customisation to start from while none is
        ///     saved under `key`.
        ///   - key: The name the customisation is saved under.
        ///   - store: The user defaults store to save it in, or `nil` for the
        ///     store the view's environment names (`defaultAppStorage(_:)`).
        public init(wrappedValue: Value = TabViewCustomization(), _ key: String, store: UserDefaults? = nil)
        where Value == TabViewCustomization {
            self.init(key: key, defaultValue: wrappedValue, store: store.map { UserDefaultsStorage($0) })
        }
    }

    extension AppStorage {
        /// Saves a tab view customisation in the app's settings under `key`,
        /// and restores it at the next launch.
        ///
        /// - Parameters:
        ///   - wrappedValue: The customisation to start from while none is
        ///     saved under `key`.
        ///   - key: The name the customisation is saved under.
        ///   - store: The user defaults store to save it in, or `nil` for the
        ///     store the view's environment names (`defaultAppStorage(_:)`).
        public init(wrappedValue: Value = TabViewCustomization(), _ key: String, store: UserDefaults? = nil)
        where Value == TabViewCustomization {
            self.init(key: key, defaultValue: wrappedValue, store: store.map { UserDefaultsStorage($0) })
        }
    }
#else
    extension SceneStorage {
        /// Saves a tab view customisation with the scene under `key`, and
        /// restores it when the scene comes back.
        ///
        /// - Parameters:
        ///   - wrappedValue: The customisation to start from while none is
        ///     saved under `key`.
        ///   - key: The name the customisation is saved under.
        public init(wrappedValue: Value = TabViewCustomization(), _ key: String) where Value == TabViewCustomization {
            self.init(key: key, defaultValue: wrappedValue, store: nil)
        }
    }

    extension AppStorage {
        /// Saves a tab view customisation in the app's settings under `key`,
        /// and restores it at the next launch.
        ///
        /// - Parameters:
        ///   - wrappedValue: The customisation to start from while none is
        ///     saved under `key`.
        ///   - key: The name the customisation is saved under.
        public init(wrappedValue: Value = TabViewCustomization(), _ key: String) where Value == TabViewCustomization {
            self.init(key: key, defaultValue: wrappedValue, store: nil)
        }
    }
#endif
