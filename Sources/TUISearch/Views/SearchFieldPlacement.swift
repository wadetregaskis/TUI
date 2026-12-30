//  🖥️ TUI — A Terminal UI framework for Swift
//  SearchFieldPlacement.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUIFoundation

/// Where a searchable view would like its search field to go. Mirrors
/// SwiftUI's `SearchFieldPlacement`.
///
/// A terminal has no navigation toolbar or sidebar chrome to host a search
/// field, so every placement collapses to "the top of the searchable subtree".
/// The cases exist for source compatibility; the value is otherwise inert.
public struct SearchFieldPlacement: Sendable, Equatable {
    enum Kind: Sendable, Equatable {
        case automatic
        case toolbar
        case sidebar
        case navigationBarDrawer(NavigationBarDrawerDisplayMode)
        case toolbarPrincipal
    }

    let kind: Kind

    /// The default placement; drawn at the top of the searchable subtree.
    public static let automatic = Self(kind: .automatic)
    /// The search field in a toolbar — drawn at the top of the searchable subtree on a terminal.
    public static let toolbar = Self(kind: .toolbar)

    /// The search field in the principal section of the toolbar — drawn, as
    /// every placement is here, at the top of the searchable subtree.
    public static var toolbarPrincipal: Self { Self(kind: .toolbarPrincipal) }
    /// The search field in a sidebar — drawn at the top of the searchable subtree on a terminal.
    public static let sidebar = Self(kind: .sidebar)

    /// The search field in a drawer below an iPhone's navigation bar — drawn,
    /// as every placement is here, at the top of the searchable subtree, and
    /// always shown: ``navigationBarDrawer(displayMode:)`` with its
    /// ``NavigationBarDrawerDisplayMode/automatic`` mode.
    public static let navigationBarDrawer = Self(kind: .navigationBarDrawer(.automatic))

    /// The search field in a drawer below an iPhone's navigation bar, shown as
    /// `displayMode` says.
    ///
    /// The field is drawn at the top of the searchable subtree, as every
    /// placement's is, and in either mode it stays there while the content
    /// scrolls. On an iPhone, ``NavigationBarDrawerDisplayMode/automatic``
    /// tucks the field away as the content scrolls up and brings it back when
    /// it's pulled down. A terminal has no pull to bring it back with, so the
    /// field never goes: both modes draw it as
    /// ``NavigationBarDrawerDisplayMode/always`` does.
    ///
    /// ```swift
    /// List(contacts) { Text($0.name) }
    ///     .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always))
    /// ```
    ///
    /// - Parameter displayMode: Whether the field is always shown, or as the
    ///   system decides; the field is always shown either way.
    /// - Returns: The placement.
    public static func navigationBarDrawer(displayMode: NavigationBarDrawerDisplayMode) -> Self {
        Self(kind: .navigationBarDrawer(displayMode))
    }
}

extension SearchFieldPlacement {
    /// When a search field in a navigation bar's drawer is shown. Mirrors
    /// SwiftUI's `SearchFieldPlacement.NavigationBarDrawerDisplayMode`.
    ///
    /// A terminal shows the field in both modes: see
    /// ``SearchFieldPlacement/navigationBarDrawer(displayMode:)``.
    public struct NavigationBarDrawerDisplayMode: Sendable, Equatable {
        // Kept, though nothing draws differently by it, so a placement says
        // the mode it was made with when it is compared or printed.
        private enum Mode: Sendable, Equatable {
            case automatic, always
        }

        private let mode: Mode

        /// Shown as the system decides: on an iPhone, tucked away as the
        /// content scrolls. A terminal shows it always, as ``always`` does,
        /// since it has no gesture to bring a tucked-away field back.
        public static let automatic = Self(mode: .automatic)

        /// Always shown.
        public static let always = Self(mode: .always)
    }
}
