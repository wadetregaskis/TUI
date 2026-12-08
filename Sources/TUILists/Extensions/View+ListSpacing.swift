//  🖥️ TUI — A Terminal UI framework for Swift
//  View+ListSpacing.swift
//
//  `listRowSpacing(_:)` and `listSectionSpacing(_:)`: blank lines between a
//  list's rows, and between its sections. The values are TUIFoundation's
//  (`ListSpacing.swift`); `_ListCore` puts the lines in (`RowSource.gapBelow`).
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

extension View {
    /// Sets the blank lines between adjacent rows of the lists in this view.
    ///
    /// Spacing is in whole rows, as every spacing is: `listRowSpacing(1)`
    /// puts one blank line between two rows. It goes between the rows of a
    /// section, not between a section's header or footer and its rows, nor
    /// between two sections (``listSectionSpacing(_:)-(ListSectionSpacing)``
    /// sets that). The blank lines are the list's, not the rows': a selected
    /// row's highlight stops at its own last line.
    ///
    /// ```swift
    /// List(tasks) { task in
    ///     Text(task.title)
    /// }
    /// .listRowSpacing(1)
    /// ```
    ///
    /// - Parameter spacing: The blank lines between two rows, or `nil` for the
    ///   list's own spacing, which is none. A negative spacing is none.
    /// - Returns: A view whose lists space their rows apart.
    nonisolated public func listRowSpacing(_ spacing: Int?) -> some View {
        environment(\.listRowSpacing, spacing.map { max(0, $0.heldToStatedLength) })
    }

    /// Sets the spacing between adjacent sections of the lists in this view.
    ///
    /// Written on a list, it spaces every section of it; written on a
    /// `Section`, it sets the spacing after that section, before the next.
    /// A list puts no blank line between sections of its own accord, so
    /// ``ListSectionSpacing/default`` and ``ListSectionSpacing/compact`` are
    /// both none, and ``ListSectionSpacing/custom(_:)`` asks for blank lines.
    ///
    /// ```swift
    /// List {
    ///     Section("Fruit") { Text("Apple") }
    ///         .listSectionSpacing(.custom(2))
    ///     Section("Nuts") { Text("Almond") }
    ///     Section("Seeds") { Text("Sesame") }
    /// }
    /// .listSectionSpacing(.compact)
    /// ```
    ///
    /// - Parameter spacing: The spacing between sections.
    /// - Returns: A view whose lists space their sections apart.
    nonisolated public func listSectionSpacing(_ spacing: ListSectionSpacing) -> some View {
        environment(\.listSectionSpacing, spacing)
    }

    /// Sets the blank lines between adjacent sections of the lists in this
    /// view: ``listSectionSpacing(_:)-(ListSectionSpacing)`` with
    /// ``ListSectionSpacing/custom(_:)``.
    ///
    /// - Parameter spacing: The blank lines between two sections, in whole
    ///   rows. A negative spacing is none.
    /// - Returns: A view whose lists space their sections apart.
    nonisolated public func listSectionSpacing(_ spacing: Int) -> some View {
        listSectionSpacing(.custom(spacing))
    }
}
