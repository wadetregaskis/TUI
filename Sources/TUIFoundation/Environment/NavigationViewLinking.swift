//  🖥️ TUI — A Terminal UI framework for Swift
//  NavigationViewLinking.swift
//
//  How a control in a module below TUINavigation pushes a screen of its own
//  onto the enclosing NavigationStack: through the stack's coordinator, which
//  makes it a NavigationLink, without either module naming the other.
//
//  Created by Wade Tregaskis
//  License: MIT

/// The enclosing navigation stack, as a control that pushes a screen of its
/// own sees it: what makes a link to that screen.
///
/// TUINavigation's coordinator is the one conformer, kept in the
/// ``FeatureObjectSlot/navigationCoordinator`` slot. A `.navigationLink` picker
/// (TUIPickers) is the control: its row is a `NavigationLink` the coordinator
/// makes, so it pushes, pops and keeps the focus as every link does.
package protocol NavigationViewLinking: AnyObject {
    /// A `NavigationLink(destination:label:)` to `destination`, drawn as
    /// `label` with its disclosure indicator.
    @MainActor func link(to destination: AnyView, label: AnyView) -> AnyView
}

extension EnvironmentValues {
    /// The enclosing navigation stack, as what makes a link onto it, or `nil`
    /// outside any stack.
    package var navigationViewLinking: (any NavigationViewLinking)? {
        self[featureObject: .navigationCoordinator] as? any NavigationViewLinking
    }
}
