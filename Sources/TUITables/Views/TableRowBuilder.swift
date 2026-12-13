//  🖥️ TUI — A Terminal UI framework for Swift
//  TableRowBuilder.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIFoundation

// MARK: - Table Row Builder

/// Turns the rows listed in a closure into one piece of ``TableRowContent``.
///
/// You never name this type: it is what lets the `rows` closure of a
/// ``Table`` initialiser, and a `ForEach` among those rows, list rows one
/// after another.
///
/// An `if` and an `if`/`else` compose rows; a `for` loop does not, exactly as
/// in SwiftUI — ``ForEach`` builds rows from a collection.
@MainActor
@resultBuilder
public struct TableRowBuilder<Value: Identifiable> {
    /// Passes each row the closure lists through unchanged.
    public static func buildExpression<Content: TableRowContent>(_ content: Content) -> Content
    where Value == Content.TableRowValue {
        content
    }

    /// A closure that lists a single row: that row, as it is.
    public static func buildBlock<C: TableRowContent>(_ content: C) -> C
    where Value == C.TableRowValue {
        content
    }

    /// Produces optional row content for an `if` with no `else`.
    public static func buildIf<C: TableRowContent>(_ content: C?) -> C?
    where Value == C.TableRowValue {
        content
    }

    /// The rows of an `if`/`else`'s `if` branch.
    public static func buildEither<T: TableRowContent, F: TableRowContent>(
        first: T
    ) -> _ConditionalContent<T, F>
    where Value == T.TableRowValue, T.TableRowValue == F.TableRowValue {
        .trueContent(first)
    }

    /// The rows of an `if`/`else`'s `else` branch.
    public static func buildEither<T: TableRowContent, F: TableRowContent>(
        second: F
    ) -> _ConditionalContent<T, F>
    where Value == T.TableRowValue, T.TableRowValue == F.TableRowValue {
        .falseContent(second)
    }

    /// Unavailable, as it is in SwiftUI: an `if #available(…)` goes around
    /// the table rather than inside its rows.
    @available(
        *, unavailable,
        message: "add 'if #available' version check around the Table instead"
    )
    public static func buildLimitedAvailability(
        _ content: some TableRowContent<Value>
    ) -> some TableRowContent<Value> {
        content
    }
}
