//  🖥️ TUI — A Terminal UI framework for Swift
//  TableColumnAlignment.swift
//
//  Created by Wade Tregaskis
//  License: MIT

// `Locale.NumberingSystem` is Foundation's.
import Foundation
import TUIFoundation

// MARK: - TableColumnAlignment

/// Where a table column places its header and its cells across its width.
///
/// The header's title and each row's cell take the same alignment:
///
/// ```swift
/// TableColumn("Price") { Text($0.price, format: .number) }
///     .alignment(.numeric)
/// ```
public struct TableColumnAlignment: Hashable, Sendable {
    /// What the alignment asks for.
    enum Kind: Hashable, Sendable {
        case automatic, leading, center, trailing
        /// Aligned for numbers in this numbering system, or in the current
        /// locale's when `nil`.
        case numeric(Locale.NumberingSystem?)
    }

    let kind: Kind

    /// The default: the same as `leading`.
    public static var automatic: Self { Self(kind: .automatic) }

    /// Against the column's leading edge.
    public static var leading: Self { Self(kind: .leading) }

    /// Centred in the column.
    public static var center: Self { Self(kind: .center) }

    /// Against the column's trailing edge.
    public static var trailing: Self { Self(kind: .trailing) }

    /// The alignment for a column of numbers.
    ///
    /// Use it for a column that is mostly numbers, so that their last digits
    /// line up and they are quick to compare. It aligns trailing.
    ///
    /// SwiftUI documents it as following the current locale's numbering
    /// system — trailing for a left-to-right one, leading for a right-to-left
    /// one. Measured on macOS 26.2, every numbering system tried aligned
    /// trailing (see `numeric(_:)`), and so does this.
    public static var numeric: Self { Self(kind: .numeric(nil)) }

    /// The alignment for a column of numbers written in
    /// `numberingSystem`. It aligns trailing: SwiftUI on macOS 26.2 aligned
    /// `latn`, `arab`, `arabext` and `hebr` numbers trailing alike.
    ///
    /// - Parameter numberingSystem: The numbering system the column's numbers
    ///   are written in.
    public static func numeric(_ numberingSystem: Locale.NumberingSystem) -> Self {
        Self(kind: .numeric(numberingSystem))
    }

    /// Where a column so aligned places its header and cells.
    ///
    /// Numeric alignment is trailing. SwiftUI's documentation promises
    /// leading for a right-to-left numbering system, but measured on macOS
    /// 26.2 every system tried — `latn`, `arab`, `arabext`, `hebr` — aligned
    /// trailing, as digits in each are written left to right; and a terminal
    /// lays out left to right regardless (``EnvironmentValues/layoutDirection``).
    var horizontal: HorizontalAlignment {
        switch kind {
        case .automatic, .leading: .leading
        case .center: .center
        case .trailing, .numeric: .trailing
        }
    }
}
