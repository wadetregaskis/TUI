//  🖥️ TUI — A Terminal UI framework for Swift
//  TabBarVisibility.swift
//
//  What the views in a tab view's tabs say about its strip of tabs:
//  `.toolbarVisibility(_:for: .tabBar)`, which TUIChrome's bar modifiers
//  write and TUITabs' tab view reads, neither naming the other.
//
//  Created by Wade Tregaskis
//  License: MIT

// MARK: - The statements

/// The visibility the views in a tab view's selected tab state for its strip
/// of tabs, `.toolbarVisibility(_:for: .tabBar)`, gathered as the tab drew.
///
/// A tab view hands its tab's content one of these, emptied before the
/// content draws, and reads it after: the strip it draws is the one the
/// statements of the frame before asked for, as the window's bars are
/// (`WindowChromeState`), because the strip is laid out before the content
/// that hides it has drawn.
///
/// Only the drawn walk states anything, and not a navigation stack's root
/// drawn under a pushed screen only to keep its state: what is
/// not on the screen says nothing about the strip over it.
package final class TabBarVisibilityStatements {
    /// The presentation the tab view is drawn in, by the identity of the
    /// object that hosts its toolbar (``FeatureObjectSlot/presentationToolbar``),
    /// or `nil` outside one. Content presented from inside a tab, in a sheet,
    /// is another presentation's, and states nothing about this strip.
    private let presentation: ObjectIdentifier?

    /// The visibility stated last on this walk: ``Visibility/automatic``
    /// where nothing has stated one.
    package private(set) var declared = Visibility.automatic

    /// Creates the statements for a tab view drawn in `environment`.
    package init(in environment: EnvironmentValues) {
        presentation = Self.presentation(in: environment)
    }

    /// Forgets what the last walk stated, before the tab's content draws.
    package func begin() {
        declared = .automatic
    }

    /// Records a visibility the content drawn in `environment` stated. The
    /// last statement wins, the one closest to the content it wraps, as for
    /// the window's bars; ``Visibility/automatic`` states nothing.
    package func declare(_ visibility: Visibility, in environment: EnvironmentValues) {
        guard visibility != .automatic, !environment.isCoveredByPushedScreen,
            Self.presentation(in: environment) == presentation
        else { return }
        declared = visibility
    }

    /// The presentation `environment` is drawn in.
    private static func presentation(in environment: EnvironmentValues) -> ObjectIdentifier? {
        environment[featureObject: .presentationToolbar].map(ObjectIdentifier.init)
    }
}

// MARK: - Environment

extension EnvironmentValues {
    private struct TabBarVisibilityStatementsKey: EnvironmentKey {
        static var defaultValue: TabBarVisibilityStatements? { nil }
    }

    /// Where the views in the selected tab of the nearest tab view state the
    /// visibility of its strip, or `nil` outside a tab view's tab.
    package var tabBarVisibilityStatements: TabBarVisibilityStatements? {
        get { self[TabBarVisibilityStatementsKey.self] }
        set { self[TabBarVisibilityStatementsKey.self] = newValue }
    }
}
