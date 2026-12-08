//  🖥️ TUI — A Terminal UI framework for Swift
//  RecheckedByParts.swift
//
//  How a row composed of the framework's wrappers is re-checked (Option C):
//  part by part, each part by what it is.
//
//  A row is re-checked after its parent's write by its view's `==`
//  (`RenderCache+Revalidation.swift`). A row of an app's `Equatable` views
//  composed through the framework's wrappers — an `if` in a row, a
//  `.padding()`, a `.border()`, the `HStack` and the `TupleView` holding them —
//  has no `==`: the wrappers are public types and not `Equatable`, and the
//  stacks and the tuple are `Equatable` only where every part is. So a wrapper
//  says what its parts are (``_RecheckedByParts``), and the re-check compares
//  each part by its own `==`, by its fields (``_RecheckedByFields``) or, a
//  wrapper itself, by its parts, down to the leaves (``RowPartComparison``).
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation

/// A wrapper of TUI's own that a re-check compares by its parts: what it holds
/// of its own (an alignment, a spacing, a modifier's value) by `==`, and each
/// view it wraps by what that view is (``RowPartComparison``).
///
/// Not `Equatable`, for the reason ``_RecheckedByFields`` is not: the wrappers
/// are public types, a conformance of one would be public, and an app's own
/// `extension ModifiedView: Equatable` would no longer compile. And not an
/// `Equatable` conditional on its parts' conformances, which cannot say "each
/// part is `Equatable` *or* compared by its fields or parts".
///
/// A row of such a type can be re-checked only if every part named by
/// ``recheckedPartTypes`` can be (``RevalidationState/eligibility(ofRowsOf:)``),
/// decided once per type. So a part that holds a closure — a modifier with an
/// action — is not `Equatable` and keeps the whole row from a re-check: no
/// closure is ever compared.
package protocol _RecheckedByParts {
    /// The types of the parts a value of this type is compared by: a row of it
    /// can be re-checked only if each of these can be. A part whose type the
    /// type cannot name (an erased view) is checked at the comparison instead
    /// (``RowPartComparison/erased(_:_:)``).
    static var recheckedPartTypes: [Any.Type] { get }

    /// Whether `lhs` and `rhs` draw the same under the same environment: what
    /// they hold of their own equal, and each part equal by `parts`.
    static func partsEqual(_ lhs: Self, _ rhs: Self, by parts: RowPartComparison) -> Bool
}

/// What a wrapper's parts are compared by: the re-check's own rules for a row,
/// asked of each part's type and kept per type by the cache's
/// ``RevalidationState``.
///
/// Made for one row's comparison by the closure that compares it, which holds
/// the state weakly and keeps it alive while it compares; so this holds it
/// unowned.
package struct RowPartComparison {
    unowned let state: RevalidationState

    /// Whether two parts of type `T` compare equal: `false` for a type that
    /// cannot be re-checked.
    package func callAsFunction<T>(_ lhs: T, _ rhs: T) -> Bool {
        withUnsafePointer(to: lhs) { left in
            withUnsafePointer(to: rhs) { right in
                unsafe state.partsEqual(T.self, UnsafeRawPointer(left), UnsafeRawPointer(right), by: self)
            }
        }
    }

    /// Whether two erased views compare equal: the same type erased, a type a
    /// row of which can be re-checked, and the two equal by it.
    package func erased(_ lhs: AnyView, _ rhs: AnyView) -> Bool {
        AnyView.partsEqual(lhs, rhs, by: self)
    }
}

/// How a part is compared, by its type: kept per type.
enum RowPartKind {
    // Owner's ruling O-26: rows compare by bytes first.
    /// By its own `==`, or by its bytes first where every byte of it is
    /// defined, as a row is.
    case equatable(any Equatable.Type, comparesBytes: Bool)
    case fields(any _RecheckedByFields.Type)
    case parts(any _RecheckedByParts.Type)
    /// Not comparable: a row holding it is drawn again.
    case none
}

extension RowPartKind {
    /// Whether the values at `lhs` and `rhs`, of the type this kind is of,
    /// compare equal.
    func equal(_ lhs: UnsafeRawPointer, _ rhs: UnsafeRawPointer, by parts: RowPartComparison) -> Bool {
        switch self {
        case .equatable(let type, let comparesBytes):
            return unsafe Self.equal(type, lhs, rhs, comparesBytes: comparesBytes)
        case .fields(let type):
            return unsafe Self.fieldsEqual(type, lhs, rhs)
        case .parts(let type):
            return unsafe Self.partsEqual(type, lhs, rhs, by: parts)
        case .none:
            return false
        }
    }

    private static func equal<E: Equatable>(
        _: E.Type, _ lhs: UnsafeRawPointer, _ rhs: UnsafeRawPointer, comparesBytes: Bool
    ) -> Bool {
        if comparesBytes, unsafe memcmp(lhs, rhs, MemoryLayout<E>.size) == 0 { return true }
        return unsafe lhs.assumingMemoryBound(to: E.self).pointee == rhs.assumingMemoryBound(to: E.self).pointee
    }

    private static func fieldsEqual<R: _RecheckedByFields>(
        _: R.Type, _ lhs: UnsafeRawPointer, _ rhs: UnsafeRawPointer
    ) -> Bool {
        unsafe R.rowsEqual(lhs.assumingMemoryBound(to: R.self).pointee, rhs.assumingMemoryBound(to: R.self).pointee)
    }

    private static func partsEqual<P: _RecheckedByParts>(
        _: P.Type, _ lhs: UnsafeRawPointer, _ rhs: UnsafeRawPointer, by parts: RowPartComparison
    ) -> Bool {
        unsafe P.partsEqual(
            lhs.assumingMemoryBound(to: P.self).pointee, rhs.assumingMemoryBound(to: P.self).pointee, by: parts)
    }
}

// MARK: - The wrappers of this module

/// By its modifier and its content: a modifier that holds a closure is not
/// `Equatable`, and keeps the row from a re-check.
extension ModifiedView: _RecheckedByParts {
    package static var recheckedPartTypes: [Any.Type] { [Content.self, Modifier.self] }

    package static func partsEqual(_ lhs: Self, _ rhs: Self, by parts: RowPartComparison) -> Bool {
        parts(lhs.modifier, rhs.modifier) && parts(lhs.content, rhs.content)
    }
}

/// By the arm taken, and that arm's content.
extension ConditionalView: _RecheckedByParts {
    package static var recheckedPartTypes: [Any.Type] { [TrueContent.self, FalseContent.self] }

    package static func partsEqual(_ lhs: Self, _ rhs: Self, by parts: RowPartComparison) -> Bool {
        switch (lhs, rhs) {
        case (.trueContent(let left), .trueContent(let right)): parts(left, right)
        case (.falseContent(let left), .falseContent(let right)): parts(left, right)
        default: false
        }
    }
}

/// By whether it is there, and what is (an `if` with no `else`).
extension Optional: _RecheckedByParts {
    package static var recheckedPartTypes: [Any.Type] { [Wrapped.self] }

    package static func partsEqual(_ lhs: Self, _ rhs: Self, by parts: RowPartComparison) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil): true
        case (let left?, let right?): parts(left, right)
        default: false
        }
    }
}

/// Element by element.
extension TupleView: _RecheckedByParts {
    package static var recheckedPartTypes: [Any.Type] {
        var types: [Any.Type] = []
        repeat types.append((each V).self)
        return types
    }

    package static func partsEqual(_ lhs: Self, _ rhs: Self, by parts: RowPartComparison) -> Bool {
        var result = true
        repeat result = result && parts(each lhs.children, each rhs.children)
        return result
    }
}
