//  🖥️ TUI — A Terminal UI framework for Swift
//  StaticViewListCount.swift
//
//  How many views a type puts where it is written, counted as SwiftUI counts
//  them from the type alone — what decides whether a stack reports an edge
//  or centre guide out of itself.
//
//  Created by Wade Tregaskis
//  License: MIT

/// A type that says how many views it puts where it is written, counted from
/// the type alone as SwiftUI counts them, or `nil` when the count depends on
/// the instance — see ``View/typeViewListCount``.
@MainActor
package protocol StaticViewListCounting {
    /// How many views a value of this type puts where it is written, or `nil`
    /// when that depends on the value.
    static var staticViewListCount: Int? { get }
}

extension View {
    // Decisions A-GUIDE-2; SwiftUI measured in
    // `Tools/SwiftUIProbes/Alignment guides/layout1.out`.
    /// How many views a value of `Self` puts where it is written, counted from the
    /// type alone as SwiftUI counts them, or `nil` when that depends on the value.
    ///
    /// SwiftUI's stacks report an edge or centre guide (`.leading`, `.top`, …)
    /// out of themselves only when their content is statically one view, and this
    /// is that count (measured): `VStack { G }`, `VStack { G; EmptyView() }`,
    /// `VStack { Group { G } }`, `VStack { G.padding(0) }` and a view of the app's
    /// own whose body is `G` count one; a `ForEach` of one row, an `if`, an
    /// `if`/`else` — even one whose arms are each one view — and a view of the
    /// app's own whose body is one of those count none known.
    ///
    /// Not ``View/typeMemberCount``, which answers how many children TUI's
    /// containers resolve and counts an `if`/`else` whose arms agree, so a loop of
    /// such rows stays lazy. The rules here are SwiftUI's: `EmptyView` is none, a
    /// tuple the sum of its elements, a `Group` its content, a single-content
    /// wrapper — a modifier — its content, any other provider unknown, a view of
    /// the app's own its body (unknown where its body holds its own type), and
    /// any other view one.
    @MainActor
    package static var typeViewListCount: Int? {
        if let counting = Self.self as? any StaticViewListCounting.Type { return counting.staticViewListCount }
        if Self.self == EmptyView.self { return 0 }
        if let wrapper = Self.self as? any SingleContentWrapper.Type { return wrapper.wrappedViewListCount }
        if Self.self is any ChildViewProvider.Type { return nil }
        guard Body.self != Never.self, !(Self.self is any Renderable.Type) else { return 1 }
        return CompositeBodyDescent.counting(Self.self) { Body.typeViewListCount }
    }

    /// Whether a value of `Self` is statically one view (``View/typeViewListCount``
    /// is one), kept per type (``BodyWitnessMemo``): for a container that asks it
    /// of its content on every walk — a stack of one view passes an unspecified
    /// width on to it, as SwiftUI's does.
    @MainActor
    package static var isStaticallyOneView: Bool {
        unsafe BodyWitnessMemo.answer(in: BodyWitnessMemo.staticallyOneView, for: Self.self) { typeViewListCount == 1 }
    }
}

extension SingleContentWrapper {
    /// ``View/typeViewListCount`` of the wrapper's content, the existential opened.
    fileprivate static var wrappedViewListCount: Int? { WrappedContent.typeViewListCount }
}

@MainActor extension TupleView: StaticViewListCounting {
    /// The sum of the elements' counts, if each has one.
    package static var staticViewListCount: Int? {
        var total: Int? = 0
        func add<T: View>(_: T.Type) {
            guard let sum = total, let count = T.typeViewListCount else {
                total = nil
                return
            }
            total = sum + count
        }
        repeat add((each V).self)
        return total
    }
}
