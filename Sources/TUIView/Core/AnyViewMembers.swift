//  🖥️ TUI — A Terminal UI framework for Swift
//  AnyViewMembers.swift
//
//  An `AnyView` around several views hands its container each of them, as
//  SwiftUI's does: type erasure hides the type, not the structure.
//
//  Created by Wade Tregaskis
//  License: MIT

// Probe: Tools/SwiftUIProbes/Sections and subview counting/b15.swift; decisions
// D1S, B-D1S-3.
/// An `AnyView` is, to the container resolving it, what it erases: one child
/// when that is one view, as it always was, and each of its views when it is
/// several — measured on macOS 15.8: `AnyView(Group { a; b })` is two
/// subviews of a `Layout`, an `HStack` lays the two along its row, and the
/// Wave 5 probe counted the same. Until then an `AnyView` was one child
/// everywhere, so the same `HStack` stacked the pair in a column.
///
/// Whole (``staysWhole(in:)``) unless what it erases is a provider of children
/// taken apart there, so an `AnyView` around one view is the child it always
/// was, at the identity it always had: every walk that expands a provider asks
/// first. Taken apart, its views resolve as its content's would, under the
/// step the walk gives the `AnyView`, after the erased type is noted there as
/// it is for content drawn whole (`AnyView.contentContext(noting:)`): two
/// contents that differ only by a modifier spread over their views — `flag ?
/// AnyView(Group { a; b }.foregroundStyle(.red)) : AnyView(Group { a; b })`
/// — resolve their views at the same identities, and only the note clears
/// what was kept there when the erased type changes.
///
/// As a `ForEach`'s row an `AnyView` stays one child (``StaticMemberCounting``),
/// and so does one in an arm of the row's `if`/`else` or under its `if` — as a
/// bordered row's was, before `.border()` handed its erased rings over as a
/// type that counts one: its type cannot say how many views it holds, and building
/// every row to count them would cost a loop of erased rows its row memo and a
/// lazy stack its window.
///
/// So is a view of the app's own whose body is several views, bare or under
/// modifiers (`AnyView(Rows().padding())`), which a container takes apart where
/// it meets one unerased (`compositeMembers(context:)`): an app that erases
/// a view of its items to hand it on — a menu's items, chosen at run time —
/// hands on its items, as SwiftUI's does.
@MainActor extension AnyView: ChildViewProvider {
    package func childViews(context: RenderContext) -> [ChildView] {
        // Whole, for a caller that asks a provider for its children without
        // asking first whether it stays whole.
        guard let provider = erasedView as? ChildViewProvider, !provider.staysWhole(in: context) else {
            return erasedCompositeMembers(of: erasedView, context: context) ?? [ChildView(self)]
        }
        // Its views are drawn by the container, below this identity and out
        // of its sight, so the state storage is told: a change of type drops
        // everything below (`handsOverMembers`).
        return Self.erasedMembers(
            of: erasedView, as: provider,
            context: contentContext(noting: context, comparing: true, handsOverMembers: true))
    }

    package func staysWhole(in context: RenderContext) -> Bool {
        // An `AnyView` of an `AnyView` asks the one it erases, so a chain of
        // them asks down its whole length, a call or two a level. Out of stack,
        // one is whole, and its draw is cut short under the draw's own guard
        // (`renderToBuffer(context:)`). A chain of 20,000 built at run time
        // overflowed a Windows thread's 1 MiB here (DepthLimitTests); an 8 MiB
        // stack held it, and would not have held a longer one.
        guard StackGuard.hasHeadroomUncounted() else { return true }
        guard let provider = erasedView as? ChildViewProvider else { return !Self.erasesComposite(erasedView) }
        return provider.staysWhole(in: context)
    }

    /// The members of `erased`, a view of the app's own taken apart into its
    /// body's views (``View/isTakenApartAsComposite``), resolved under the step
    /// the walk gives this `AnyView`, as a provider's are; `nil` for any other
    /// view, or where it is drawn whole after all (no state storage, or the
    /// stack short).
    private func erasedCompositeMembers<E: View>(of erased: E, context: RenderContext) -> [ChildView]? {
        guard E.isTakenApartAsComposite else { return nil }
        return erased.compositeMembers(context: contentContext(noting: context, comparing: true, handsOverMembers: true))
    }

    /// Whether `erased` is a view of the app's own taken apart into its body's
    /// views, the existential opened.
    fileprivate static func erasesComposite<E: View>(_: E) -> Bool {
        E.isTakenApartAsComposite
    }
}

@MainActor extension AnyView {
    /// Whether `view` is an `AnyView` around one view — one child in every
    /// context, so the tuple splice hands it over before building the step its
    /// views would resolve under (``staysWhole(in:)`` would answer `true`
    /// there whatever the context). A metatype compare for any other view.
    @inline(__always)
    package static func erasesOneView<V: View>(_ view: V) -> Bool {
        guard V.self == AnyView.self, let erased = view as? AnyView else { return false }
        return !(erased.erasedView is ChildViewProvider) && !erasesComposite(erased.erasedView)
    }
}

extension AnyView {
    /// The children of `view`, which `provider` is — the existential opened.
    @MainActor
    fileprivate static func erasedMembers<V: View>(of view: V, as provider: ChildViewProvider, context: RenderContext)
        -> [ChildView]
    {
        resolveChildViews(from: view, as: provider, context: context)
    }
}

@MainActor extension AnyView: StaticMemberCounting {
    /// Never known: what is erased may be several views.
    package static var staticMemberCount: Int? { nil }

    /// One, as a `ForEach`'s whole row: the loop places such a row whole, as
    /// it always has (see the conformance to `ChildViewProvider`).
    package static var staticRowMemberCount: Int? { 1 }
}
