//  🖥️ TUI — A Terminal UI framework for Swift
//  ToolbarItem.swift
//
//  The pieces of toolbar content: an item, a group of items, and a spacer.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// MARK: - Toolbar Item

/// One view placed in a window's top or bottom bar — mirrors SwiftUI's
/// `ToolbarItem`.
///
/// ```swift
/// NoteList()
///     .toolbar {
///         ToolbarItem(placement: .primaryAction) {
///             Button("New") { addNote() }
///         }
///     }
/// ```
///
/// The item's view is drawn in the bar its ``ToolbarItemPlacement`` names, in
/// the environment of the view that declared it: a `.foregroundStyle(_:)` or a
/// `.disabled(_:)` written above `.toolbar` reaches the item, as it would reach
/// a child. Its controls are in the Tab ring, after the page's, and their
/// keyboard shortcuts are live.
nonisolated public struct ToolbarItem<ID, Content: View>: ToolbarContent {
    /// The item's identifier: `()` for an item made without one.
    public let id: ID

    /// Where the item goes.
    let placement: ToolbarItemPlacement

    /// What the item draws.
    let content: Content

    /// Never called: an item hands itself to the bar.
    @MainActor public var body: Never { fatalError("ToolbarItem hands itself to the bar") }
}

extension ToolbarItem where ID == () {
    /// Makes a toolbar item that draws `content` where `placement` says.
    ///
    /// - Parameters:
    ///   - placement: Where in the window's bars the item goes.
    ///   - content: What the item draws.
    public init(placement: ToolbarItemPlacement = .automatic, @ViewBuilder content: () -> Content) {
        self.id = ()
        self.placement = placement
        self.content = content()
    }
}

extension ToolbarItem where ID == String {
    /// Makes a toolbar item with an identifier, so the person can add,
    /// remove or move it in a customisable toolbar.
    ///
    /// The identifier is the item's identity in the bar, so its `@State`
    /// follows it rather than its position, and in a customizable toolbar
    /// (`toolbar(id:content:)`) it is what the person customizes the item by.
    ///
    /// - Parameters:
    ///   - id: The item's name, unique within its toolbar.
    ///   - placement: Where in the window's bars the item goes.
    ///   - content: What the item draws.
    public init(id: String, placement: ToolbarItemPlacement = .automatic, @ViewBuilder content: () -> Content) {
        self.id = id
        self.placement = placement
        self.content = content()
    }
}

extension ToolbarItem: @MainActor Identifiable where ID: Hashable {}

@MainActor extension ToolbarItem: _ToolbarContentPrimitive {
    func appendToolbarItems(to items: inout _ToolbarItemCollector) {
        items.append(placement: placement, view: AnyView(content), id: id as? String)
    }
}

// MARK: - Toolbar Item Group

/// Several views placed together in a window's top or bottom bar — mirrors
/// SwiftUI's `ToolbarItemGroup`.
///
/// The group's views sit side by side in the bar its placement names, one
/// column apart.
nonisolated public struct ToolbarItemGroup<Content: View>: ToolbarContent {
    /// Where the group goes.
    let placement: ToolbarItemPlacement

    /// The group's views.
    let content: Content

    /// Makes a group that draws the views of `content` together, where
    /// `placement` says.
    ///
    /// - Parameters:
    ///   - placement: Where in the window's bars the whole group goes.
    ///   - content: The group's views.
    public init(placement: ToolbarItemPlacement = .automatic, @ViewBuilder content: () -> Content) {
        self.placement = placement
        self.content = content()
    }

    /// Never called: a group hands itself to the bar.
    @MainActor public var body: Never { fatalError("ToolbarItemGroup hands itself to the bar") }
}

extension ToolbarItemGroup {
    /// Makes a group of views with a label that stands in for them when the
    /// bar is short of room.
    ///
    /// The group's views sit side by side while the bar has room for them;
    /// when it does not, the group collapses to its label, a pull-down that
    /// opens the views as a menu — as SwiftUI's labelled group, which wraps its
    /// content in a `ControlGroup`, collapses into a menu "based on available
    /// space".
    ///
    /// ```swift
    /// ToolbarItemGroup(placement: .primaryAction) {
    ///     Button("Bold") { … }
    ///     Button("Italic") { … }
    /// } label: {
    ///     Label("Format", systemImage: "textformat")
    /// }
    /// ```
    ///
    /// - Parameters:
    ///   - placement: Where in the window's bars the group goes.
    ///   - content: The group's views.
    ///   - label: What the group shows, as a pull-down, when its views do not
    ///     fit.
    public init<C: View, L: View>(
        placement: ToolbarItemPlacement = .automatic, @ViewBuilder content: () -> C, @ViewBuilder label: () -> L
    ) where Content == LabeledToolbarItemGroupContent<C, L> {
        self.placement = placement
        self.content = LabeledToolbarItemGroupContent(content: content(), label: label())
    }
}

/// What a labelled ``ToolbarItemGroup`` draws: its views, or its label when
/// they do not fit — mirrors SwiftUI's `LabeledToolbarItemGroupContent`.
///
/// You don't create this type directly: ``ToolbarItemGroup`` makes one from
/// ``ToolbarItemGroup/init(placement:content:label:)``. It draws the group's
/// views side by side where they fit across the room the bar gives it, and
/// otherwise its label, as a pull-down of the views.
nonisolated public struct LabeledToolbarItemGroupContent<Content: View, Label: View>: View {
    /// The group's views.
    let content: Content

    /// What the group collapses to.
    let label: Label

    @MainActor public var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 1) { content }
            _ToolbarPullDown(label: label, items: content)
        }
    }
}

@MainActor extension ToolbarItemGroup: _ToolbarContentPrimitive {
    func appendToolbarItems(to items: inout _ToolbarItemCollector) {
        items.append(placement: placement, view: AnyView(HStack(spacing: 1) { content }))
    }
}

// MARK: - Toolbar Spacer

/// How a ``ToolbarSpacer`` sizes itself — mirrors SwiftUI's `SpacerSizing`.
public struct SpacerSizing: Sendable, Equatable {
    /// Whether the spacer takes the room the bar has to spare.
    let isFlexible: Bool

    /// A spacer of set width: one column, the gap a terminal bar
    /// puts between groups.
    public static let fixed = Self(isFlexible: false)

    /// A spacer that stretches: it takes the room the bar has to spare,
    /// shared with any other flexible spacer.
    public static let flexible = Self(isFlexible: true)
}

/// A gap between toolbar items — mirrors SwiftUI's `ToolbarSpacer`.
///
/// A ``SpacerSizing/flexible`` spacer pushes the items after it along the bar;
/// a ``SpacerSizing/fixed`` one is a column of space.
nonisolated public struct ToolbarSpacer: ToolbarContent {
    /// How the spacer sizes itself.
    let sizing: SpacerSizing

    /// Where the spacer goes.
    let placement: ToolbarItemPlacement

    /// Makes a gap in the window's bars.
    ///
    /// - Parameters:
    ///   - sizing: Whether the gap is one column or stretches.
    ///   - placement: Where in the window's bars the gap goes.
    public init(_ sizing: SpacerSizing = .flexible, placement: ToolbarItemPlacement = .automatic) {
        self.sizing = sizing
        self.placement = placement
    }

    /// Never called: a spacer hands itself to the bar.
    @MainActor public var body: Never { fatalError("ToolbarSpacer hands itself to the bar") }
}

@MainActor extension ToolbarSpacer: _ToolbarContentPrimitive {
    /// A fixed spacer is a column of space, drawn as an item; a flexible one is
    /// marked, and the bar lays it out as a `Spacer` of its own — wrapped in an
    /// item it was no spacer to the bar's stack, which tells spacers by type,
    /// and the items either side of it stayed together.
    func appendToolbarItems(to items: inout _ToolbarItemCollector) {
        let view =
            sizing.isFlexible
            ? AnyView(Spacer(minLength: 0)) : AnyView(Text(" "))
        items.append(placement: placement, view: view, isFlexibleSpace: sizing.isFlexible)
    }
}
