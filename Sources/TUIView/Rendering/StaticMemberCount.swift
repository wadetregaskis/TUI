//  🖥️ TUI — A Terminal UI framework for Swift
//  StaticMemberCount.swift
//
//  How many children a view hands its container, known from its type alone —
//  what lets a `ForEach` whose rows are several views each map a child's
//  ordinal to its element by arithmetic, so a lazy stack over a million such
//  rows still builds only the rows it draws.
//
//  Created by Wade Tregaskis
//  License: MIT

/// A provider that knows from its TYPE how many children it hands the
/// container resolving it — `nil` when that depends on the instance (an `if`
/// whose arms differ, an `if` without `else`, a loop, a section).
///
/// Asked through ``View/typeMemberCount``, which answers for the types that
/// do not conform: one for any view that is no provider, none for `EmptyView`
/// (under any wrappers that draw nothing of their own), the content's count
/// for a provider that wraps one view (``ContentRewrapping``), and `nil` —
/// "build the row and count" — for any other provider. So a provider added
/// later is counted correctly by default, only more slowly.
///
/// A count is a promise every walk relies on: a loop whose rows count `k`
/// each is `k` children per element to a lazy stack, a list and the subview
/// APIs, which never build a row to check. So `nil` is the answer whenever an
/// instance can make any other number — an `if` without `else` makes none
/// while its condition is false.
@MainActor
package protocol StaticMemberCounting {
    /// How many children an instance of this type contributes, or `nil` when
    /// that depends on the instance.
    static var staticMemberCount: Int? { get }

    /// How many children an instance contributes when it is a `ForEach`'s
    /// whole row, or `nil` — ``staticMemberCount`` for every type but an `if`
    /// without `else` around one view (see ``View/typeRowMemberCount``).
    static var staticRowMemberCount: Int? { get }
}

extension StaticMemberCounting {
    package static var staticRowMemberCount: Int? { staticMemberCount }
}

extension View {
    /// How many children a view of type `Self` contributes to the container
    /// resolving it — see ``StaticMemberCounting``.
    ///
    /// An `EmptyView` contributes none, as SwiftUI counts it, and so does one
    /// under wrappers that draw nothing of their own (`EmptyView().padding()`),
    /// which the walks drop the same way (`isEmptyMember`). A view that is no
    /// `ChildViewProvider` — almost every view — is one child.
    @MainActor
    package static var typeMemberCount: Int? {
        if let counting = Self.self as? any StaticMemberCounting.Type { return counting.staticMemberCount }
        if Self.self == EmptyView.self { return 0 }
        guard Self.self is any ChildViewProvider.Type else {
            // A view of the app's own whose body hands over children is what its
            // body is (`compositeMembers(of:context:)`).
            if isCompositeHandingOverChildren {
                return CompositeBodyDescent.counting(Self.self) { Body.typeMemberCount }
            }
            // And so is one under wrappers that hand each member a copy of
            // themselves, each member in a copy.
            if isWrapperOverComposite, let wrapper = Self.self as? any SingleContentWrapper.Type {
                return wrapper.wrappedMemberCount
            }
            return wrapsOnlyEmptyView ? 0 : 1
        }
        // A wrapper that is a provider because its content is hands over its
        // content's children, one for one.
        if let wrapper = Self.self as? any ContentRewrapping.Type { return wrapper.wrappedMemberCount }
        return nil
    }

    // Decisions D1S, B-D1S-3 and B-D1S-5: a loop places such a row whole.
    /// How many children a view of type `Self` contributes as a `ForEach`'s whole
    /// row: ``typeMemberCount``, except that an `if` without `else` around
    /// ONE view is one — and so is an `if`/`else` of one view and an `EmptyView`
    /// — and so is an `AnyView` — through the wrappers that hand
    /// over their content's children, the arms of an `if`/`else` and the content
    /// of an `if`, too. A loop places such a row whole — one child, drawing
    /// nothing while an `if`'s condition is false — as it always has here, where
    /// SwiftUI counts none for the `if` and what it erases for the `AnyView`:
    /// counting it as it is spliced would build
    /// every row of a loop that filters its elements with an `if`, or erases its
    /// rows, to learn how many views each is. `.border()` erased its rings in an
    /// `if`/`else` arm until it handed them over as a type that counts one
    /// (`_BorderRings`), so that was a bordered row.
    @MainActor
    package static var typeRowMemberCount: Int? {
        if let counting = Self.self as? any StaticMemberCounting.Type { return counting.staticRowMemberCount }
        if Self.self is any ChildViewProvider.Type, let wrapper = Self.self as? any ContentRewrapping.Type {
            return wrapper.wrappedRowMemberCount
        }
        if isCompositeHandingOverChildren {
            return CompositeBodyDescent.counting(Self.self) { Body.typeRowMemberCount }
        }
        if isWrapperOverComposite, let wrapper = Self.self as? any SingleContentWrapper.Type {
            return wrapper.wrappedRowMemberCount
        }
        return typeMemberCount
    }
}

/// The bodies of views of the app's own the counts are descending through, so
/// a view whose body holds its own type — a tree drawn by `if`/`else` around a
/// view of its own type; `TextField`'s formatted form does — is answered `nil`
/// ("build and count") where it meets itself, rather than descended again. The
/// count's own types say nothing that would stop it, and an `if`/`else` counts
/// both arms: bounded by depth alone, a row type with itself in both arms of an
/// `if`/`else` was descended twice at every level, 2³² times before the bound.
/// Met again, a type is counted once per arm and stops there.
@MainActor
package enum CompositeBodyDescent {
    /// The view types whose bodies are being counted through now.
    private static var descending: Set<ObjectIdentifier> = []

    /// Deeper than any written view nests its own types' bodies: past it a
    /// count is unknown.
    private static let limit = 32

    /// How many bodies have been counted through, ever — for a test to read.
    package static var bodiesCounted = 0

    /// `count` of `type`'s body — or `nil` when `type`'s body is already being
    /// counted further out, or past ``limit``.
    static func counting<V: View>(_ type: V.Type, _ count: () -> Int?) -> Int? {
        let id = ObjectIdentifier(type)
        guard descending.count < limit, descending.insert(id).inserted else { return nil }
        bodiesCounted &+= 1
        defer { descending.remove(id) }
        return count()
    }
}

extension View {
    /// Whether `Self` is a view of the app's own whose body hands over children
    /// (``View/_handsOverChildren``), which a container takes apart into its body's
    /// views (`compositeMembers(of:context:)`) — the same test, from the type.
    @MainActor
    package static var isCompositeHandingOverChildren: Bool {
        _handsOverChildren && Body.self != Never.self && !(Self.self is any ChildViewProvider.Type)
            && !(Self.self is any Renderable.Type)
    }

    /// Whether `Self` is a view of the app's own whose body hands over children
    /// under wrappers that hand each member of their content a copy of themselves
    /// — a modifier (`ModifiedView`), a ``ContentRewrapping`` — at any depth of
    /// them: taken apart into its body's views as the view is, each member in a
    /// copy of the wrappers (`compositeMembers(of:context:)`) — an effect's
    /// (`.onAppear`) keyed so it fires once (``OnceAcrossMembers``).
    @MainActor
    package static var isWrapperOverComposite: Bool {
        _handsOverChildren && !(Self.self is any ChildViewProvider.Type)
            && (Self.self is any CompositeMembersModifying.Type || Self.self is any ContentRewrapping.Type)
    }

    /// Whether a container resolving a view of type `Self` takes it apart into
    /// its body's views: a view of the app's own whose body hands over children
    /// (``isCompositeHandingOverChildren``), bare or under wrappers that hand
    /// those on (``isWrapperOverComposite``).
    @MainActor
    package static var isTakenApartAsComposite: Bool {
        isCompositeHandingOverChildren || isWrapperOverComposite
    }
}

extension View {
    /// Whether `Self` is an `EmptyView` under nothing but single-content
    /// wrappers — what `isEmptyMember` finds at run time, `throughWrappers`
    /// answered from the type.
    fileprivate static var wrapsOnlyEmptyView: Bool {
        if Self.self == EmptyView.self { return true }
        guard let wrapper = Self.self as? any SingleContentWrapper.Type else { return false }
        return wrapper.wrappedIsOnlyEmptyView
    }
}

extension SingleContentWrapper {
    /// ``View/typeMemberCount`` of the wrapper's content, the existential opened.
    fileprivate static var wrappedMemberCount: Int? { WrappedContent.typeMemberCount }

    /// ``View/typeRowMemberCount`` of the wrapper's content, the existential opened.
    fileprivate static var wrappedRowMemberCount: Int? { WrappedContent.typeRowMemberCount }

    /// ``View/wrapsOnlyEmptyView`` of the wrapper's content, the existential opened.
    fileprivate static var wrappedIsOnlyEmptyView: Bool { WrappedContent.wrapsOnlyEmptyView }
}

// MARK: - The Framework's Own Providers

@MainActor extension TupleView: StaticMemberCounting {
    /// The sum of the elements' counts, if each has one.
    package static var staticMemberCount: Int? {
        var total: Int? = 0
        func add<T: View>(_: T.Type) {
            guard let sum = total, let count = T.typeMemberCount else {
                total = nil
                return
            }
            total = sum + count
        }
        repeat add((each V).self)
        return total
    }
}

@MainActor extension ConditionalView: StaticMemberCounting {
    /// The arms' count when they agree; otherwise it depends on which is live.
    package static var staticMemberCount: Int? {
        let whenTrue = TrueContent.typeMemberCount
        return whenTrue == FalseContent.typeMemberCount ? whenTrue : nil
    }

    // `EmptyView` became no member in decisions B-LAYOUT-5.
    /// The arms' counts as a loop's whole row, when they agree: the row is
    /// whichever arm is live, and the loop places it as it would that arm
    /// alone — an `AnyView` arm whole, as an `AnyView` row. Not the arms'
    /// spliced counts: `.border()` was `if width <= 0 { self } else {
    /// AnyView(rings) }`, an `AnyView` counts no number spliced, and a loop of
    /// bordered rows was built and taken apart on every walk, its row memo
    /// never consulted (`modifiers`: 1,611 measures a frame to 22,412). Its
    /// rings count one now (`_BorderRings`); an app's own erased arm still
    /// needs this.
    ///
    /// One, too, for an arm of one view beside an arm of none — `if shown {
    /// row } else { EmptyView() }`, or a `switch` whose `default` is an
    /// `EmptyView` — which is the row an `if` without `else` around one view
    /// is, and is placed whole as that one is (`Optional`): one child,
    /// drawing nothing while the empty arm is live. Counted as the arms
    /// disagree, such a row was built and counted on every walk — a lazy
    /// stack of 3,000 of them evaluated every row's body to draw ten, since
    /// `EmptyView` became no member.
    package static var staticRowMemberCount: Int? {
        let whenTrue = TrueContent.typeRowMemberCount
        let whenFalse = FalseContent.typeRowMemberCount
        if whenTrue == whenFalse { return whenTrue }
        switch (whenTrue, whenFalse) {
        case (1, 0), (0, 1): return 1
        default: return nil
        }
    }
}

extension Optional: StaticMemberCounting where Wrapped: View {
    /// Never known: spliced into its container, an `if` without `else` hands
    /// over its content's children while its condition holds and none while
    /// it does not — or, while what it held is still leaving, the one slot
    /// that plays the removal (`Optional.childViews`). So a row of several
    /// views with one among them — `Text(name); if flagged { Text("!") }` —
    /// is built and counted, never taken for a fixed number.
    package static var staticMemberCount: Int? { nil }

    /// One for an `if` that is a loop's whole row around what the loop places
    /// whole as one — one view, or a bordered or erased one: the loop places
    /// it whole, as it always has (``View/typeRowMemberCount``).
    package static var staticRowMemberCount: Int? {
        Wrapped.typeRowMemberCount == 1 ? 1 : nil
    }
}

@MainActor extension ModifiedView: StaticMemberCounting where Content: ChildViewProvider {
    /// The content's: a modifier on several views reaches each of them.
    package static var staticMemberCount: Int? { Content.typeMemberCount }

    /// The content's, as a loop's whole row.
    package static var staticRowMemberCount: Int? { Content.typeRowMemberCount }
}
