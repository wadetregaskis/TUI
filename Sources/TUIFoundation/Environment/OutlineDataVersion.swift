//  🖥️ TUI — A Terminal UI framework for Swift
//  OutlineDataVersion.swift
//
//  Lets an app supply an equality-comparable version token so hierarchical
//  `List` and `Table` outlines over computed or class-backed children keep
//  their flattened nodes across passes while the data is unchanged.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIView

extension EnvironmentValues {
    private struct OutlineDataVersionKey: EnvironmentKey {
        // Computed rather than stored so Swift 6 does not require `Sendable`
        // on `AnyEquatableBox?` for a static property.
        static var defaultValue: AnyEquatableBox? { nil }
    }

    /// The version token set by ``View/outlineDataVersion(_:)``, or `nil`
    /// when none was supplied.
    package var outlineDataVersion: AnyEquatableBox? {
        get { self[OutlineDataVersionKey.self] }
        set { self[OutlineDataVersionKey.self] = newValue }
    }
}

extension View {
    /// Supplies an equality-comparable version token for hierarchical `List`
    /// and `Table` outlines beneath this view.
    ///
    /// Outlines over stored value-type trees skip re-flattening automatically
    /// while their backing array buffer is unchanged. Trees whose `children`
    /// key path is computed, class-backed, or rebuilt into a fresh array each
    /// pass cannot be compared by storage and are otherwise flattened again on
    /// every pass. Pass a version token that changes whenever the tree's nodes
    /// or parent-child relationships change so unchanged passes reuse the
    /// flattened outline and branch toggles splice only the changed subtree.
    ///
    /// ```swift
    /// List(roots, children: \.children, expansion: $open) { node in
    ///     Text(node.name)
    /// }
    /// .outlineDataVersion(store.generation)
    /// ```
    ///
    /// - Parameter version: A value that compares equal while the outline's
    ///   underlying nodes and hierarchy remain unchanged.
    /// - Returns: A view carrying the version token in its environment.
    nonisolated public func outlineDataVersion<V: Equatable>(_ version: V) -> some View {
        environment(\.outlineDataVersion, AnyEquatableBox(version))
    }
}
