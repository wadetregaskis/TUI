//  🖥️ TUI — A Terminal UI framework for Swift
//  AlternatingRowBackgroundsModifier.swift
//
//  `alternatingRowBackgrounds(_:)` — whether the lists and tables in a subtree
//  tint every other row.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

// MARK: - AlternatingRowBackgroundBehavior

/// Whether a list's or a table's rows are striped, every other row tinted.
///
/// Use values of this type with the ``View/alternatingRowBackgrounds(_:)``
/// modifier.
public struct AlternatingRowBackgroundBehavior: Hashable, Sendable {
    private enum Kind: Hashable, Sendable { case automatic, enabled, disabled }

    private let kind: Kind

    // Measured on macOS: Table stripes under every style; List stripes only when its style asks.
    /// Stripes as the list or table does by itself.
    ///
    /// This defers to the component, matching macOS: a `Table` stripes under
    /// every style, and a `List` stripes only when its style asks
    /// (`ListStyle.alternatingRowColors`), which none of the built-in ones does.
    public static let automatic = Self(kind: .automatic)

    /// Stripes the rows.
    public static let enabled = Self(kind: .enabled)

    /// Leaves the rows unstriped.
    public static let disabled = Self(kind: .disabled)

    /// Whether rows stripe, given what the component does on its own.
    package func stripes(byDefault componentDefault: Bool) -> Bool {
        switch kind {
        case .automatic: componentDefault
        case .enabled: true
        case .disabled: false
        }
    }
}

// MARK: - Environment

/// EnvironmentKey for the alternating row background behaviour of a subtree.
private struct AlternatingRowBackgroundsKey: EnvironmentKey {
    static let defaultValue: AlternatingRowBackgroundBehavior = .automatic
}

extension EnvironmentValues {
    /// Whether the lists and tables in this subtree stripe their rows.
    package var alternatingRowBackgrounds: AlternatingRowBackgroundBehavior {
        get { self[AlternatingRowBackgroundsKey.self] }
        set { self[AlternatingRowBackgroundsKey.self] = newValue }
    }
}

// MARK: - Modifier

extension View {
    /// Stripes, or stops striping, the rows of the lists and tables in this
    /// view.
    ///
    /// A striped row is tinted with the palette's accent at low opacity — the
    /// tint a `ListStyle` that asks for stripes has always drawn — under every
    /// other row: the second, the fourth and so on, counting from each
    /// section's first row however far the content has scrolled, so the
    /// stripes stay on their rows. A focused or selected row keeps its own
    /// highlight.
    ///
    /// ```swift
    /// Table(people) {
    ///     TableColumn("Name", value: \.name)
    /// }
    /// .alternatingRowBackgrounds()
    /// ```
    ///
    /// - Parameter behavior: `.enabled` to stripe, `.disabled` not to, or
    ///   `.automatic` to leave it to each list or table.
    /// - Returns: A view whose lists and tables stripe as `behavior` says.
    nonisolated public func alternatingRowBackgrounds(
        _ behavior: AlternatingRowBackgroundBehavior = .enabled
    ) -> some View {
        environment(\.alternatingRowBackgrounds, behavior)
    }
}
