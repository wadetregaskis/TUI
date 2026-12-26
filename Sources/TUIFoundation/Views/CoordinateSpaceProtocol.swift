//  🖥️ TUI — A Terminal UI framework for Swift
//  CoordinateSpaceProtocol.swift
//
//  The coordinate spaces a frame can be asked in: the view's own (`.local`),
//  the screen's (`.global`), one a view named (`.named(_:)`, declared by
//  `coordinateSpace(_:)`), and the nearest scroll view's (`.scrollView`). How a
//  view learns where it sits in one of them while it is still being built is
//  `GeometryCoordinator`'s business (design study A2): the containers above it
//  predict it (`RenderContext.placingChild(gradient:x:y:)`), and the space's
//  owner checks the prediction against where it drew the view.
//
//  Created by Wade Tregaskis
//  License: MIT

// MARK: - Coordinate Space

/// The space a ``CoordinateSpaceProtocol`` value stands for, once resolved.
///
/// An app rarely names this type. It writes `.global`, `.local` or
/// `.named(_:)` where a ``CoordinateSpaceProtocol`` is wanted, and TUI turns
/// that into one of these cases.
///
/// Not `Sendable`, as SwiftUI's is not: a name is any `Hashable`, held as an
/// `AnyHashable`, and nothing says the value inside is safe to share.
public enum CoordinateSpace: Hashable {
    /// The global coordinate space: the terminal's top-left cell.
    ///
    /// The whole screen, the window's bars included — the space a pointer's
    /// `.global` location is reported in, so a view's global frame and a
    /// click's global location agree.
    case global

    /// The local coordinate space of the current view: its origin is `(0, 0)`.
    case local

    // Fallback to global when undeclared verified against SwiftUI on macOS 15.
    /// A named reference to a view's local coordinate space — one
    /// ``View/coordinateSpace(_:)`` declared, or the nearest scroll view's
    /// (``CoordinateSpaceProtocol/scrollView``).
    ///
    /// Where no view declares the name around the asking view, the space falls
    /// back to the global coordinate space.
    case named(AnyHashable)
}

extension CoordinateSpace {
    /// Whether this is the global coordinate space.
    public var isGlobal: Bool { self == .global }

    /// Whether this is the local coordinate space.
    public var isLocal: Bool { self == .local }
}

// MARK: - Coordinate Space Protocol

/// A space to measure a view's position in: an origin cell and the columns
/// and rows counted from it.
///
/// A view's size and position start out relative to its parent. Pass a value
/// of a conforming type to a function such as `GeometryProxy.frame(in:)` to
/// have them given relative to some other place instead: the screen, a view
/// you named, or the nearest scroll view.
public protocol CoordinateSpaceProtocol {
    /// The resolved coordinate space.
    var coordinateSpace: CoordinateSpace { get }
}

/// The local coordinate space of the current view: its origin is `(0, 0)`.
public struct LocalCoordinateSpace: CoordinateSpaceProtocol, Sendable {
    /// Creates the local coordinate space.
    public init() {}

    /// ``CoordinateSpace/local``.
    public var coordinateSpace: CoordinateSpace { .local }
}

/// The global coordinate space, at the root of the view hierarchy: the
/// terminal's top-left cell (see ``CoordinateSpace/global``).
public struct GlobalCoordinateSpace: CoordinateSpaceProtocol, Sendable {
    /// Creates the global coordinate space.
    public init() {}

    /// ``CoordinateSpace/global``.
    public var coordinateSpace: CoordinateSpace { .global }
}

/// A coordinate space picked out by a name.
///
/// Give a view's space a name with ``View/coordinateSpace(_:)``; any view
/// inside it can then measure itself against that view by passing
/// `.named(_:)` with the same name.
public struct NamedCoordinateSpace: CoordinateSpaceProtocol, Equatable {
    /// The name the space resolves to: the one given, or the scroll view's.
    let name: AnyHashable

    /// The resolved coordinate space.
    public var coordinateSpace: CoordinateSpace { .named(name) }
}

/// The name `.scrollView` and `.scrollView(axis:)` resolve to: the nearest
/// scroll view, or the nearest one scrolling along `axis`.
///
/// Internal, as SwiftUI's is: no view can declare it, so only a scroll view
/// answers it — the scroll view's own viewport, which moves with the scroll
/// (measured on macOS 15: a reader forty rows down a view scrolled forty rows
/// reports `y == 0`).
struct ScrollViewSpaceName: Hashable, Sendable {
    /// The axis the scroll view must scroll along, or `nil` for any.
    let axis: Axis?
}

extension CoordinateSpaceProtocol where Self == LocalCoordinateSpace {
    /// The asking view's own space, with `(0, 0)` at its top-left cell.
    public static var local: LocalCoordinateSpace { LocalCoordinateSpace() }
}

extension CoordinateSpaceProtocol where Self == GlobalCoordinateSpace {
    /// The whole screen's space, with `(0, 0)` at the terminal's top-left cell.
    public static var global: GlobalCoordinateSpace { GlobalCoordinateSpace() }
}

extension CoordinateSpaceProtocol where Self == NamedCoordinateSpace {
    /// The space of the view around this one that took `name`.
    ///
    /// A view takes a name with ``View/coordinateSpace(_:)``. Pass the same
    /// name here, from any view inside it, to measure against it.
    ///
    /// - Parameter name: The name, which no other space in scope should share.
    /// - Returns: The space that answers to `name`.
    public static func named(_ name: some Hashable) -> NamedCoordinateSpace {
        NamedCoordinateSpace(name: AnyHashable(name))
    }

    /// The space of the nearest scroll view around the asking view, which TUI
    /// names for you.
    ///
    /// The scroll view's viewport: content moves through it as it scrolls. A
    /// view in no scroll view is answered in the global space, as SwiftUI's is.
    public static var scrollView: NamedCoordinateSpace {
        NamedCoordinateSpace(name: AnyHashable(ScrollViewSpaceName(axis: nil)))
    }

    /// The space of the nearest scroll view around the asking view that
    /// scrolls along `axis`, which TUI names for you.
    ///
    /// - Parameter axis: The axis the scroll view must scroll along.
    /// - Returns: That scroll view's space.
    public static func scrollView(axis: Axis) -> Self {
        NamedCoordinateSpace(name: AnyHashable(ScrollViewSpaceName(axis: axis)))
    }
}
