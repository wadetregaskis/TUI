//  🖥️ TUI — A Terminal UI framework for Swift
//  CommandGroup.swift
//
//  An addition to one of the standard groups of the menu bar's standard menus.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// MARK: - Command Group

/// Where a ``CommandGroup``'s views go in its group.
enum CommandGroupPosition {
    case before, after, replacing
}

// Probe: `Tools/SwiftUIProbes/The menu bar (O13)/menus.swift`.
/// Menu items added to one of the menu bar's standard menus, or put in place
/// of some of its items — mirrors SwiftUI's `CommandGroup`.
///
/// A group goes into one of the standard groups of the standard menus
/// (``CommandGroupPlacement``): before what the group holds, after it, or in
/// its place. Within a group the additions run on with no separator between
/// them, the newest `before:` first and the `after:`s in order, and the last
/// `replacing:` is the one that counts, matching how SwiftUI composes them on macOS.
///
/// ```swift
/// CommandGroup(replacing: .newItem) {
///     Button("New Note") { newNote() }
///         .keyboardShortcut("n")
/// }
/// ```
public struct CommandGroup<Content: View>: Commands {
    /// The group.
    let placement: CommandGroupPlacement

    /// Where in the group.
    let position: CommandGroupPosition

    /// The views.
    let content: Content

    /// Whether the content is TUI's own and only names keys
    /// (``CommandItems/onlyNameKeys``).
    private var onlyNamesKeys = false

    /// Adds views at the start of one of the standard groups.
    ///
    /// - Parameters:
    ///   - group: The group to add to.
    ///   - addition: The views.
    public init(before group: CommandGroupPlacement, @ViewBuilder addition: () -> Content) {
        self.placement = group
        self.position = .before
        self.content = addition()
    }

    /// Adds views at the end of one of the standard groups.
    ///
    /// - Parameters:
    ///   - group: The group to add to.
    ///   - addition: The views.
    public init(after group: CommandGroupPlacement, @ViewBuilder addition: () -> Content) {
        self.placement = group
        self.position = .after
        self.content = addition()
    }

    /// Puts views in place of everything one of the standard groups holds.
    ///
    /// - Parameters:
    ///   - group: The group to replace.
    ///   - addition: The views.
    public init(replacing group: CommandGroupPlacement, @ViewBuilder addition: () -> Content) {
        self.placement = group
        self.position = .replacing
        self.content = addition()
    }

    /// Never called: a command group hands itself over to the menu bar.
    public var body: Never { fatalError("CommandGroup hands its commands over itself") }
}

extension CommandGroup {
    /// This group, whose content is TUI's own and only names keys where `only`
    /// says so (``CommandItems/onlyNameKeys``).
    func namingKeys(only: Bool = true) -> Self {
        var group = self
        group.onlyNamesKeys = only
        return group
    }
}

extension CommandGroup: _CommandsPrimitive {
    func collectCommands(into collector: inout CommandsCollector) {
        collector.edit(placement.group, position, with: collector.items(content, onlyNameKeys: onlyNamesKeys))
    }
}
