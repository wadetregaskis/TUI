//  🖥️ TUI — A Terminal UI framework for Swift
//  StatusBarItemProtocol+State.swift
//
//  What the bar, and the list of shortcuts, ask of an item that only a
//  `StatusBarItem` can say: whether
//  it can be used, and whether what it names is on.
//
//  Created by Wade Tregaskis
//  License: MIT

extension StatusBarItemProtocol {
    /// Whether the item can be used: any but a ``StatusBarItem`` shown
    /// disabled.
    package var canBeUsed: Bool { (self as? StatusBarItem)?.isEnabled ?? true }

    /// The mark of an item that is on or off, a menu toggle's in
    /// `environment`; `nil` for any other item.
    @MainActor
    package func stateMark(in environment: EnvironmentValues) -> String? {
        guard let isOn = (self as? StatusBarItem)?.isOn else { return nil }
        return environment.effectiveToggleCharacterSet.mark(isOn: isOn)
    }
}
