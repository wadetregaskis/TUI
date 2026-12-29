//  🖥️ TUI — A Terminal UI framework for Swift
//  ListSpacing.swift
//
//  The blank lines a `List` puts between its rows and between its sections:
//  `listRowSpacing(_:)` and `listSectionSpacing(_:)`, iOS's two spacing
//  modifiers. The modifiers are TUILists'; the values are here, where a
//  `Section` reads its own as the list takes it apart (`SectionInfo`).
//
//  Created by Wade Tregaskis
//  License: MIT

// MARK: - Section spacing

/// The spacing between a list's adjacent sections. Mirrors SwiftUI's
/// `ListSectionSpacing`.
///
/// A list puts no blank line between its sections by default: a section's
/// header line is what starts it. ``default`` and ``compact`` are both that,
/// and ``custom(_:)`` asks for blank lines.
///
/// ```swift
/// List {
///     Section("Fruit") { Text("Apple") }
///     Section("Nuts") { Text("Almond") }
/// }
/// .listSectionSpacing(.custom(1))
/// ```
public struct ListSectionSpacing: Sendable, Equatable {
    /// The blank lines after a section, before the next.
    package let lines: Int

    private init(lines: Int) {
        self.lines = lines
    }

    /// The list's own spacing between sections: none, the next section's
    /// header starting on the line after the last one's last row.
    public static let `default` = Self(lines: 0)

    /// Compact spacing between sections: none, as ``default``, which is as
    /// compact as a list's sections can be.
    public static let compact = Self(lines: 0)

    /// The given spacing between sections.
    ///
    /// - Parameter spacing: The blank lines between two sections, in whole
    ///   rows, as every spacing is: `custom(1)` is one blank line. A negative
    ///   spacing is none.
    /// - Returns: The spacing.
    public static func custom(_ spacing: Int) -> Self {
        Self(lines: max(0, spacing.heldToStatedLength))
    }
}

// MARK: - The environment

extension EnvironmentValues {
    private struct ListRowSpacingKey: EnvironmentKey {
        static let defaultValue: Int? = nil
    }

    /// The blank lines between a list's adjacent rows, or `nil` for the list's
    /// own spacing, which is none. Set by `listRowSpacing(_:)`; internal, as
    /// SwiftUI's is.
    package var listRowSpacing: Int? {
        get { self[ListRowSpacingKey.self] }
        set { self[ListRowSpacingKey.self] = newValue }
    }

    private struct ListSectionSpacingKey: EnvironmentKey {
        static let defaultValue: ListSectionSpacing? = nil
    }

    /// The spacing after each section of the lists below, or `nil` for the
    /// list's own. Set by `listSectionSpacing(_:)`, on a list or on one of its
    /// sections; internal, as SwiftUI's is.
    package var listSectionSpacing: ListSectionSpacing? {
        get { self[ListSectionSpacingKey.self] }
        set { self[ListSectionSpacingKey.self] = newValue }
    }
}
