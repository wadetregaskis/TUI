//  🖥️ TUI — A Terminal UI framework for Swift
//  DepartingSlot.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

// MARK: - Finding a removal through the structure an `if` holds

/// Content that holds at most one view through structure of its own, and can
/// say where that view was addressed — so a `nil` that stands where the content
/// stood can find a removal still playing there.
///
/// ## Why the `nil` needs telling
///
/// A `nil` in a stack keeps a slot only for a removal it can find, and it finds
/// one by address: the present view was handed over as `(Wrapped, 0)` under the
/// optional's scope, so the `nil` claims that. It holds for a `Wrapped` that is
/// one plain view. It does not for a `Wrapped` that flattens through a provider
/// of its own, because then that provider addresses the view, not the optional:
///
/// - `if a { if b { X } }` — the inner optional hands `X` over as `(X, 0)`,
///   and the outer `nil` looked for `(Optional<X>, 0)`;
/// - `if a { Group { X } }` — the `Group` hands `X` over transparent, with no
///   step of its own;
/// - `if a { if c { X } else { Y } }` — the conditional pins its branch's one
///   view to the branch's own identity.
///
/// All three are one view, with nothing drawn between it and the `if`, so all
/// three removals are playable — and jumped. Each conforming type answers from
/// its TYPE alone: the `nil` has no value of what it held, only `Wrapped`.
///
/// ## Why only these
///
/// A provider with a picture of its own between the `if` and the view — a
/// modifier on a `Group`, say — cannot conform: the slot would draw the view's
/// parting picture without it. Nor can one with several members, which has no
/// single slot to keep. Both still remove at once; `View.transition(_:)`
/// lists them.
@MainActor
package protocol DepartingSlotAddressing {
    /// The slot a `nil` standing in for content of this type keeps open for a
    /// removal still playing there, or `nil` when nothing it held is leaving.
    ///
    /// - Parameters:
    ///   - context: The scope the content was resolved in.
    ///   - transparentAtScope: Where a view this content hands over TRANSPARENT
    ///     rendered: at the scope itself (a conditional's branch pins it there)
    ///     or a step below it, as `(its type, 0)` (an optional pins it there —
    ///     see `ChildView.addressedIfTransparent(under:)`). A content that hands
    ///     its view on untouched, like `Group`, passes this through.
    static func departingSlot(context: RenderContext, transparentAtScope: Bool) -> ChildView?
}

extension ChildView {
    /// The slot a `nil` keeps open for content of type `Content` that was resolved
    /// under `context`, or `nil` when nothing it held is leaving — the whole claim a
    /// `nil` optional makes, and the step each ``DepartingSlotAddressing`` content
    /// takes towards the one view it holds.
    ///
    /// The slot is a `DepartureSlot` for the view found, so it draws that view's
    /// picture and nothing else's. `Content` is where the slot is ADDRESSED; the
    /// picture it may draw is the one left by `Content` or by the view inside it
    /// that `Content` draws unchanged (``departingPictureType(heldAs:)``).
    @MainActor
    package static func departingSlot<Content: View>(
        heldAs content: Content.Type, context: RenderContext, transparentAtScope: Bool
    ) -> ChildView? {
        if let addressing = Content.self as? any DepartingSlotAddressing.Type {
            return addressing.departingSlot(context: context, transparentAtScope: transparentAtScope)
        }
        guard let storage = context.stateStorage else { return nil }
        // One read for both halves — see `AnimatableResolution`.
        let frame = context.environment.animationFrame
        let frameAnimation =
            frame.canAnimate ? context.environment.transaction.effectiveAnimation : nil
        let pictureType = departingPictureType(heldAs: Content.self)
        let slot = DepartureSlot(viewType: pictureType)
        if transparentAtScope {
            guard
                storage.departures.hasDeparture(
                    at: context.identity, ofType: pictureType, nowNanos: frame.nowNanos,
                    frameAnimation: frameAnimation)
            else { return nil }
            return departing(slot, identityType: nil)
        }
        guard
            storage.departures.hasDeparture(
                directlyUnder: context.identity, addressedAs: Content.self, ofType: pictureType,
                nowNanos: frame.nowNanos, frameAnimation: frameAnimation)
        else { return nil }
        return departing(slot, identityType: Content.self)
    }
}

// MARK: - Wrappers a parting picture passes through

/// A single-content wrapper that draws its content UNCHANGED, at its own
/// identity — so the picture a transition inside it leaves behind is the
/// picture the wrapper itself would have drawn, and a slot that held the
/// wrapper may play it.
///
/// ## Why a slot needs telling
///
/// A slot plays a parting picture only if the view it held is the view that
/// left it (`DepartureStore.Departure.viewType`), because the picture is the
/// transitioning view's alone: with `X.transition(t).padding(.leading, 3)` in
/// the `if`, the padding renders at the transition's identity, and a slot that
/// drew the transition's picture there dropped the padding — the view jumped
/// to the slot's edge on the first frame of its removal. But most of what is
/// written after a `.transition` draws nothing of its own: `.onAppear`,
/// `.foregroundStyle`, `.disabled`, `.onKeyEvent`. Their picture IS their
/// content's, and an exact match of types snapped
/// `if show { Toast().transition(.opacity).onAppear { … } }` — the commonest
/// toast there is — although the picture was right. A wrapper that conforms
/// is looked through, to the view inside it; see
/// `ChildView.departingPictureType(heldAs:)`.
///
/// ## What may conform
///
/// A wrapper whose render hands its content the context it was given — its
/// IDENTITY unchanged, whatever it does to the environment — and returns the
/// content's buffer with nothing visible added or changed. Environment and
/// style modifiers qualify: the transition inside renders under them, so its
/// picture already carries what they do. So do lifecycle, event, focus and
/// registration modifiers, including those that attach a hit-test region —
/// something no removal needs, the view being on its way out.
///
/// NOT, and each of these still snaps rather than play a picture without it:
/// - a wrapper that moves or resizes its content — `.padding`, `.frame`,
///   `.offset`, `.position`, a list row's insets;
/// - one that draws over, behind or instead of it — `.background`,
///   `.overlay`, `.border`, `.opacity`, `.hidden()`, a colour effect, a list
///   row's colours, `.help`'s tooltip, a drag source's blank, a
///   selection-disabled row's dim, the animated runs `AnimatedCellsModifier`
///   adds.
///
/// A wrapper that renders its content a step below its own identity is not one
/// either, but draws it unchanged as well, and says so as it draws
/// (`RenderContext.noteDepartureDrawnWhole(of:at:by:)`): any view with a `body`
/// (`.tag`, `.zIndex`, `.redacted`, `.alignmentGuide`, a view of your own), a
/// presentation modifier (`.sheet`, `.alert`, `.popover`, `.contextMenu`), `.id`,
/// a conditional.
///
/// `AnyView` draws its content unchanged at its own identity too, but what
/// that content is, is known only when it renders, so it cannot say so by
/// type: it vouches for the picture as it draws it instead
/// (`DepartureStore.noteDrawnUnchanged(at:leftBy:byErasing:)`).
///
/// Refines ``SingleContentWrapper`` for its ``SingleContentWrapper/WrappedContent``,
/// the type the look-through steps to.
///
/// A wrapper that draws its content unchanged is its content's size, so an
/// alignment guide its content states is the wrapper's at the same dimensions,
/// and its `View._providesAlignmentGuide` forwards its content's. That answer is
/// given by `SingleContentWrapper`'s extension, which asks whether the type
/// conforms here at run time, so this protocol supplies no public witness and
/// stays `package`.
@MainActor
package protocol DrawsContentUnchanged: SingleContentWrapper {}

/// A wrapper that draws its content unchanged a step below its own identity,
/// and says so as it draws, as a view with a `body` does: `EquatableView`. A
/// departing slot does not look through it (``ChildView/departingPictureType(heldAs:)``),
/// but a walk asking what a view draws does (``View/contentDrawnUnchanged``).
package protocol DrawsContentUnchangedBelow: SingleContentWrapper {}

extension View {
    /// The content this view draws unchanged, at its own identity or a step below it
    /// (``DrawsContentUnchanged``, ``DrawsContentUnchangedBelow``), or `nil` where
    /// it is not such a wrapper: one step of a walk that looks for what a view
    /// draws through the wrappers that change nothing of it.
    @MainActor
    package var contentDrawnUnchanged: (any View)? {
        if let wrapper = self as? any DrawsContentUnchanged { return wrapper.wrappedContent }
        if let wrapper = self as? any DrawsContentUnchangedBelow { return wrapper.wrappedContent }
        return nil
    }
}

extension ChildView {
    /// The type of view whose parting picture a slot that held a view of `type`
    /// may draw: `type` itself, or the view inside it, through every wrapper that
    /// draws its content unchanged at its own identity — a `DrawsContentUnchanged`
    /// wrapper, and an optional, which hands its view its own identity when it is
    /// rendered directly.
    ///
    /// `X` for `if a { if b { X } }` rendered directly, `_TransitionView<X>` for
    /// `X.transition(t).onAppear { … }`, and `ModifiedView<_TransitionView<X>,
    /// PaddingModifier>` — no further — for `X.transition(t).padding()`, whose
    /// picture the transition did not leave.
    ///
    /// By type alone: the slot has no value of what it held. It terminates for the
    /// reason ``View/throughWrappers(as:)`` does — each step moves strictly inward
    /// through a statically nested generic type.
    @MainActor
    package static func departingPictureType(heldAs type: Any.Type) -> Any.Type {
        var current = type
        while true {
            if let wrapper = current as? any DrawsContentUnchanged.Type {
                current = wrapper.wrappedContentType
            } else if let optional = current as? any OptionalOfView.Type {
                current = optional.wrappedViewType
            } else {
                return current
            }
        }
    }
}

extension SingleContentWrapper {
    /// The wrapper's content type, the existential metatype opened to reach it.
    @MainActor
    fileprivate static var wrappedContentType: Any.Type {
        WrappedContent.self
    }
}

extension ChildView {
    /// The slot a `nil` under an identity step keeps open, for `content`, an optional
    /// that a modifier written on it keys, or `nil` when nothing it held is leaving.
    ///
    /// `(show ? X.transition(t) : nil).id(k)` in a stack: the modifier reaches each member
    /// of what it wraps, so the view drew at `(X, 0)` and then its key, where the
    /// question a `nil` asks, directly under its scope, does not look. What is written on
    /// the optional stands for both, so the whole address is known: the question is asked
    /// there, and the slot, which the modifier then wraps, is drawn there.
    @MainActor
    package static func departingSlot(
        throughStep step: (RenderContext) -> RenderContext, of content: Any.Type, context: RenderContext
    ) -> ChildView? {
        guard let storage = context.stateStorage, !storage.departures.isEmpty,
            let optional = content as? any OptionalOfView.Type
        else { return nil }
        let held = optional.wrappedViewType
        let pictureType = departingPictureType(heldAs: held)
        let frame = context.environment.animationFrame
        guard
            storage.departures.hasDeparture(
                at: step(context.withChildIdentity(erasedType: held, index: 0)).identity, ofType: pictureType,
                nowNanos: frame.nowNanos,
                frameAnimation: frame.canAnimate ? context.environment.transaction.effectiveAnimation : nil)
        else { return nil }
        return departing(DepartureSlot(viewType: pictureType), identityType: held)
    }
}

/// An optional of a view, seen from where it is rendered directly: it hands
/// its view its OWN identity.
private protocol OptionalOfView {
    static var wrappedViewType: Any.Type { get }
}

extension Optional: OptionalOfView where Wrapped: View {
    fileprivate static var wrappedViewType: Any.Type { Wrapped.self }
}

extension RenderContext {
    /// Tells the departure store that the view rendering here, of type `wrapper`,
    /// drew what its content drew at `child`, a step below it, unchanged — so a slot
    /// that held `wrapper` may play the picture `content` left there
    /// (``DepartureStore/noteDrawnWhole(at:by:leftAt:by:)``).
    ///
    /// One check where no view with a transition of its own is on screen, which is
    /// every app that animates nothing: this is asked once per composite per frame.
    /// The rest is out of line, and its arguments are worked out only there.
    ///
    /// - Parameters:
    ///   - content: The type of what was drawn at `child`.
    ///   - child: Where it was drawn.
    ///   - wrapper: This view's type.
    @MainActor
    @inline(__always)
    package func noteDepartureDrawnWhole(
        of content: @autoclosure () -> Any.Type, at child: @autoclosure () -> ViewIdentity, by wrapper: Any.Type
    ) {
        guard let store = stateStorage?.departures, !store.isEmpty, !isMeasuring else { return }
        store.noteDrawnWhole(
            at: identity, by: wrapper, leftAt: child(), by: ChildView.departingPictureType(heldAs: content()))
    }

    /// ``noteDepartureDrawnWhole(of:at:by:)`` for a modifier told its `ModifiedView`'s
    /// type and no more: that type's content, which is what was drawn at `child`.
    @MainActor
    package func noteDepartureDrawnWhole(
        ofContentOf wrapper: Any.Type, at child: @autoclosure () -> ViewIdentity
    ) {
        guard let store = stateStorage?.departures, !store.isEmpty, !isMeasuring,
            let single = wrapper as? any SingleContentWrapper.Type
        else { return }
        store.noteDrawnWhole(
            at: identity, by: wrapper, leftAt: child(),
            by: ChildView.departingPictureType(heldAs: single.wrappedContentType))
    }

    /// Tells the departure store that the `AnyView` rendering here drew the
    /// picture its content left at this identity, unchanged — if the view that
    /// left it is `content`, or inside `content` behind wrappers that draw
    /// their content unchanged.
    ///
    /// The one wrapper that cannot say so by type (`DrawsContentUnchanged`),
    /// since what it wraps is known only now. A slot that held the `AnyView`
    /// then plays the picture: `if show { AnyView(X.transition(t)) }` snapped,
    /// where `AnyView(X.transition(t).padding())` still must.
    ///
    /// Render walk only, as the picture itself is recorded; a store with
    /// nothing in it — every app that animates nothing — pays one check.
    @MainActor
    func noteDepartureDrawnWhole(byErasing content: Any.Type) {
        guard !isMeasuring, let store = stateStorage?.departures, !store.isEmpty else { return }
        store.noteDrawnUnchanged(
            at: identity, leftBy: ChildView.departingPictureType(heldAs: content), byErasing: AnyView.self)
    }
}

/// `if a { if b { X } }`: the inner optional hands a plain `X` over as `(X, 0)`
/// in the same scope, and pins a transparent one there — whatever the outer
/// optional's caller would have done with it.
extension Optional: DepartingSlotAddressing where Wrapped: View {
    package static func departingSlot(
        context: RenderContext, transparentAtScope: Bool
    ) -> ChildView? {
        ChildView.departingSlot(heldAs: Wrapped.self, context: context, transparentAtScope: false)
    }
}

/// `if a { if c { X } else { Y } }`: each branch is resolved under a branch
/// step of its own, and a branch that is one plain view is pinned to that step
/// itself (`ChildView.resolvingIdentity(inBranch:)`). Whichever branch was
/// showing, its view's departure is there. Tried in order, since the `nil`
/// cannot know which branch it was.
@MainActor extension ConditionalView: DepartingSlotAddressing {
    package static func departingSlot(
        context: RenderContext, transparentAtScope: Bool
    ) -> ChildView? {
        slot(inBranch: "true", heldAs: TrueContent.self, context: context)
            ?? slot(inBranch: "false", heldAs: FalseContent.self, context: context)
    }

    /// The slot in the branch labelled `label`, resolved as
    /// ``resolveChildViews(from:context:)`` resolves that branch's children.
    private static func slot<Branch: View>(
        inBranch label: String, heldAs branch: Branch.Type, context: RenderContext
    ) -> ChildView? {
        let branchContext = context.withBranchIdentity(label)
        return ChildView.departingSlot(
            heldAs: Branch.self, context: branchContext, transparentAtScope: true
        )?
        .resolvingIdentity(inBranch: branchContext.identity)
    }
}

// MARK: - Members a transition written on the structure was put round

/// `if show { Group { a; b }.transition(t) }`, `if show { (c ? A : B).transition(t) }`:
/// a transition written on structure that hands its members to the stack is
/// put round each member (``ContentRewrapping``), as SwiftUI puts a modifier
/// written on a group. Each member then leaves its own picture, at the address
/// the structure gave it, left by the copy of the transition round it — a type
/// only that member's wrapper can make, from a value.
///
/// The `nil` cannot work either out from `Wrapped`, which is all it has: the
/// question ``DepartingSlotAddressing`` answers, of where ONE view went and
/// whose picture it left, has no answer by type here, and none at all for
/// several members. So the present `if` remembers the members it handed over,
/// and its `nil` keeps a slot for each one still leaving, at that member's
/// address, for that member's picture. Only an `if` whose own picture is a
/// transition's — the transition written on the structure itself, give or take
/// wrappers that draw nothing (`ChildView.departingPictureType(heldAs:)`) — remembers
/// anything: one with a modifier that draws outside the transition, as
/// `Group { X }.transition(t).padding()`, still goes at once, since the
/// members' pictures lack what is drawn round them.
extension StateStorage {
    /// Records `members`, what the `if` at `scope` handed over this render, on
    /// structure that hands its members to the stack: that it holds them, so
    /// that the render that finds it empty drops their state, as
    /// ``holdOptional(at:drawnAt:)`` records one view; and, where a transition
    /// written on the structure was put round each (`transitioned`), the
    /// members themselves, for the slots its `nil` keeps.
    ///
    /// Not the slots of members already leaving, which a `nil` inside handed
    /// over, sharing this `if`'s record (`if a { if b { … } }`): what they
    /// left is theirs to find, and an `if` holding nothing else holds nothing,
    /// or the record the inner `nil` just emptied would be filled again, and
    /// emptied, and its state swept for, on every frame. Where the view was
    /// drawn is left as the inner `if` recorded it. One access to the table,
    /// stamped with the pass as every `if` record is, so the sweep keeps it;
    /// none for an `if` holding nothing and no transition.
    func holdProvidedMembers(_ members: [ChildView], at scope: ViewIdentity, transitioned: Bool) {
        let present = transitioned ? members.filter { !$0.isDeparting } : []
        let holds = transitioned ? !present.isEmpty : members.contains { !$0.isDeparting }
        guard holds || transitioned else { return }
        let pass = currentPass
        Self.hold(
            &optionalPresence[scope, default: OptionalPresence()], members: present, holds: holds, pass: pass)
    }

    private static func hold(_ record: inout OptionalPresence, members: [ChildView], holds: Bool, pass: UInt32) {
        record.transitionedMembers = members
        if holds {
            record.holds = true
            record.seen = true
        }
        record.pass = pass
    }

    /// The slots the `nil` at `scope` keeps for the members its `if` last
    /// handed over that are still leaving, or `nil` where none is.
    ///
    /// A render that finds none leaving forgets them, and one that finds some
    /// stamps the record, so it lasts as long as a removal plays and no longer.
    /// A measure only asks.
    @MainActor
    func departingTransitionedMembers(at scope: ViewIdentity, context: RenderContext) -> [ChildView]? {
        guard let members = optionalPresence[scope]?.transitionedMembers, !members.isEmpty else { return nil }
        // One read for both halves — see `AnimatableResolution`.
        let frame = context.environment.animationFrame
        let frameAnimation = frame.canAnimate ? context.environment.transaction.effectiveAnimation : nil
        let slots = members.compactMap {
            $0.departingSlot(
                under: scope, departures: departures, nowNanos: frame.nowNanos, frameAnimation: frameAnimation)
        }
        if !context.isMeasuring {
            if slots.isEmpty {
                optionalPresence[scope]?.transitionedMembers = []
            } else {
                optionalPresence[scope]?.pass = currentPass
            }
        }
        return slots.isEmpty ? nil : slots
    }
}
