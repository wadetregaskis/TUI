//  🖥️ TUI — A Terminal UI framework for Swift
//  ThemeManager.swift
//
//  What holds the app's choice of a palette, a border appearance or a control
//  style, and goes through TUI's own.
//
//  Created by LAYERED.work
//  License: MIT

// MARK: - Theme Manager

// Public until 2026-12-28 (owner, API-SERVICES).
/// The app's choice among a kind of item: its palette, its border appearance
/// or its control style.
///
/// The run loop has one of each, and reads ``current`` as it builds each
/// frame's environment. The `t` and `a` keys go through the first two, the
/// View menu and the settings panel choose through all three, and an app does
/// through `\.choosePalette`, `\.chooseAppearance` and `\.chooseControlStyle`.
///
/// ``items`` is the list the keys go through. An item that is not in it can be
/// chosen too, such as a palette an app made: it is ``current`` until the next
/// choice, and the list keeps its place meanwhile.
///
/// Not public: an app has the actions.
@MainActor
package final class ThemeManager<Item: Sendable> {
    /// The items to go through, in order.
    package let items: [Item]

    /// An item's identifier, which says whether two are the same choice.
    private let id: @Sendable (Item) -> String

    /// The place in ``items`` of the last of them chosen.
    private var index = 0

    /// The item chosen outright, or `nil` where ``items`` were gone through
    /// since. Kept even where an item of ``items`` has its identifier: an app's
    /// own palette may be one of TUI's under the same name, with other colours.
    private var chosen: Item?

    /// Asks for the frame that draws a new choice.
    private let renderTrigger: @Sendable () -> Void

    /// Creates a manager of `items`, the first of them chosen.
    ///
    /// - Parameters:
    ///   - items: The items to go through. Must not be empty.
    ///   - id: An item's identifier.
    ///   - renderTrigger: Called on every choice, to ask for a frame.
    nonisolated package init(
        items: [Item], id: @escaping @Sendable (Item) -> String, renderTrigger: @escaping @Sendable () -> Void = {}
    ) {
        precondition(!items.isEmpty, "ThemeManager requires at least one item")
        self.items = items
        self.id = id
        self.renderTrigger = renderTrigger
    }

    /// The item in force.
    package var current: Item { chosen ?? items[index] }

    /// Chooses the next item of the list, the first after the last. From an
    /// item that is not in the list, it goes on from the last that was.
    package func cycleNext() { step(by: 1) }

    /// Chooses the previous item of the list, the last before the first, as
    /// ``cycleNext()``.
    package func cyclePrevious() { step(by: -1) }

    private func step(by offset: Int) {
        index = (index + offset + items.count) % items.count
        chosen = nil
        renderTrigger()
    }

    /// Chooses `item`, in the list or not.
    package func setCurrent(_ item: Item) {
        chosen = item
        if let index = place(of: id(item)) { self.index = index }
        renderTrigger()
    }

    private func place(of identifier: String) -> Int? { items.firstIndex { id($0) == identifier } }
}

// MARK: - By Identifier

/// A ``ThemeManager``, whatever it holds: what a choice kept by its identifier
/// asks of one, as TUI's saved settings keep theirs.
@MainActor
package protocol ChoosesByIdentifier: AnyObject {
    /// The identifier of the item in force.
    var currentID: String { get }

    /// Chooses the item of the list with this identifier; nothing where there
    /// is none.
    func setCurrent(id identifier: String)
}

extension ThemeManager: ChoosesByIdentifier {
    package var currentID: String { id(current) }

    package func setCurrent(id identifier: String) {
        if let index = place(of: identifier) { setCurrent(items[index]) }
    }
}

// MARK: - Of Each Kind

extension ThemeManager where Item == any Palette {
    /// A manager of `items`, palettes.
    nonisolated package convenience init(items: [any Palette], renderTrigger: @escaping @Sendable () -> Void = {}) {
        self.init(items: items, id: { $0.id }, renderTrigger: renderTrigger)
    }
}

extension ThemeManager where Item == Appearance {
    /// A manager of `items`, border appearances.
    nonisolated package convenience init(items: [Appearance], renderTrigger: @escaping @Sendable () -> Void = {}) {
        self.init(items: items, id: { $0.id }, renderTrigger: renderTrigger)
    }
}
