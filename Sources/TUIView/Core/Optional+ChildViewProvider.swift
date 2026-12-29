//  🖥️ TUI — A Terminal UI framework for Swift
//  Optional+ChildViewProvider.swift
//
//  Created by LAYERED.work
//  License: MIT

// MARK: - Optional Child Flattening

/// An optional view (an `if` without `else`) flattens the same way: present
/// content contributes its children, `nil` contributes nothing — *unless* what
/// was there is still leaving.
///
/// ## Why `nil` is sometimes not nothing
///
/// A removal transition has no view to play it: the body no longer produces
/// one. What plays it is whatever still stands in its place, and for an
/// optional rendered directly (a page's body, a modifier's content) that is the
/// `nil` itself — see ``DepartureStore``.
///
/// Flattening took even that away. `if` inside a stack is the commonest way a
/// view comes and goes, and flattening `nil` to *no children at all* meant the
/// instant the condition went false there was no slot left to draw into: such
/// views animated in and jumped out. So a `nil` that something is still leaving
/// from keeps one slot — a `DepartureSlot`, drawing the picture that view left
/// behind — until the removal has played out, and then goes back to
/// contributing nothing. Whether the slot takes room is the container's
/// business: an eager stack gives the room back at once and draws the slot
/// where the view was (`StackGlide`).
///
/// The slot borrows `Wrapped`'s identity rather than `Optional`'s, so it lands
/// on exactly the address the present view rendered at and finds what that view
/// left behind. It is claimed only when the store confirms a live departure at
/// that address, LEFT BY a view of that type or by one inside it that it draws
/// unchanged (`ChildView.departingPictureType(heldAs:)`) — the transition must be the
/// view the `if` held, give or take wrappers that draw nothing of their own,
/// or the picture would be drawn without what stood around it (see
/// `DepartureStore.departing(at:ofType:nowNanos:frameAnimation:)`). The
/// store's emptiness is checked first, which is what keeps every `nil` in every
/// app that animates nothing costing exactly what it did before.
///
/// ## The present view is addressed the way the `nil` will be
///
/// "Exactly the address the present view rendered at" holds only if the
/// present view is given that address outright, as `(Wrapped, 0)` under the
/// context this is handed — the same child the `nil` below builds. Handed over
/// as a bare child instead, its address was worked out later from whatever it
/// had become by then, and two ordinary shapes made that something else:
///
/// - Under a wrapper that distributes over its content's members (`.frame`,
///   `.opacity`, `.disabled` — ``ContentRewrapping``), the member is re-wrapped
///   before anything addresses it, so it rendered as `FlexibleFrameView<Wrapped>`
///   while the `nil` looked for `Wrapped`. `(show ? panel : nil).frame(…)` in a
///   stack animated in and jumped out.
/// - As a container's only content, or a lone branch's, a bare child is
///   TRANSPARENT — it renders at the container's own identity — while the
///   `nil` claims a step below it. `VStack { if show { panel } }` did the same.
///
/// Content that is itself a provider still flattens through that provider, and
/// its members are addressed by it rather than by this. Where it holds ONE view
/// with nothing drawn between — a nested `if`, a `Group` of one view, an
/// `if`/`else` — the provider says where it put that view
/// (`DepartingSlotAddressing`), and the `nil` claims that instead. A `Group`
/// of one view comes back transparent, so it is pinned to `(its type, 0)` here,
/// the step a tuple splice would give it, or as a container's only content it
/// rendered at the container's own identity. Content with several members (a
/// tuple, a `ForEach`) has no single slot to keep; `View.transition(_:)`
/// lists it among the removals that still jump.
///
/// Unless the transition is written on the structure itself, `Group { a; b
/// }.transition(t)`: it is put round each member, and each leaves a picture of
/// its own, at the member's address, which only this side knows. So the
/// present view records the members it hands over, and the `nil` keeps a slot
/// for each still leaving (`StateStorage.departingTransitionedMembers(at:context:)`).
extension Optional: ChildViewProvider where Wrapped: View {
    package func childViews(context: RenderContext) -> [ChildView] {
        switch self {
        case .some(let wrapped):
            guard let provider = wrapped as? ChildViewProvider, !provider.staysWhole(in: context) else {
                // A view of the app's own whose body is several views is those
                // views, at the identity it would have drawn at.
                if Wrapped._handsOverChildren,
                    let members = wrapped.compositeMembers(context: context.withChildIdentity(erasedType: Wrapped.self, index: 0))
                {
                    return members
                }
                let child = ChildView(wrapped, childIndex: 0)
                let pictureType = ChildView.departingPictureType(heldAs: Wrapped.self)
                guard DefaultTransition.applies(toPictureType: pictureType) else {
                    // Drawn by the stack, below this identity.
                    DefaultTransition.held(scope: context.identity, drawnAt: nil, context: context)
                    return [child]
                }
                return [child.transitioningByDefault()]
            }
            let resolved = resolveChildViews(from: wrapped, as: provider, context: context)
            let children =
                resolved.count == 1 ? [resolved[0].addressedIfTransparent(under: context.identity)] : resolved
            // The members are held as one view is (`DefaultTransition.held`),
            // so that the render that finds the `if` empty drops their state.
            // And where a transition written on the structure was put round
            // each member, the `nil` finds them only by what was handed over
            // here. Static, by `Wrapped`; on a render only.
            if !context.isMeasuring, let storage = context.stateStorage, !storage.isDrawingThrowaway {
                storage.holdProvidedMembers(
                    children, at: context.identity,
                    transitioned: !DefaultTransition.applies(toPictureType: ChildView.departingPictureType(heldAs: Wrapped.self)))
            }
            return children
        case .none:
            let pictureType = ChildView.departingPictureType(heldAs: Wrapped.self)
            if DefaultTransition.applies(toPictureType: pictureType) {
                DefaultTransition.absent(scope: context.identity, pictureType: pictureType, context: context)
            } else {
                DefaultTransition.emptied(scope: context.identity, context: context)
            }
            // The fast path, and all an app that animates nothing pays.
            guard let storage = context.stateStorage, !storage.departures.isEmpty else { return [] }
            // A transition written on the structure: a slot for each member
            // still leaving, where the present `if` handed it over.
            if !DefaultTransition.applies(toPictureType: pictureType),
                let members = storage.departingTransitionedMembers(at: context.identity, context: context)
            {
                return members
            }
            // The present view's address — `(Wrapped, 0)` for a plain view,
            // wherever its provider put it otherwise. A splice keeps a
            // positional child's inner index and a resolved child's identity,
            // so both land on the same step under the same parent.
            return ChildView.departingSlot(
                heldAs: Wrapped.self, context: context, transparentAtScope: false
            ).map { [$0] } ?? []
        }
    }
}
