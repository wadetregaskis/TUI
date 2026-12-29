//  🖥️ TUI — A Terminal UI framework for Swift
//  CompositeMembers.swift
//
//  A view of the app's own whose `body` is several views is, to the container
//  resolving it, those views — as SwiftUI's is.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore

// MARK: - The Bodies That Are Taken Apart

@MainActor extension TupleView {
    /// A tuple of views is several (``View/_handsOverChildren``).
    public static var _handsOverChildren: Bool { true }
}

extension Optional where Wrapped: View {
    /// An `if` without `else` is none of its view while its condition is false
    /// (``View/_handsOverChildren``).
    public static var _handsOverChildren: Bool { true }
}

@MainActor extension ConditionalView {
    // SwiftUI measured in
    // `Tools/SwiftUIProbes/Sections and subview counting/composite-bodies.out`.
    /// An `if`/`else` hands over what its live arm hands over, so it may hand
    /// over several when either arm may (``View/_handsOverChildren``) — and a
    /// view whose body is one is taken apart, as SwiftUI's is (measured:
    /// `if flag { a; b } else { c }` as a body lays `a` and `b` along an
    /// `HStack`). An `if`/`else` of one view each — the body of many of the
    /// framework's own controls (`TextField`'s is) — answers `false`, and is
    /// never evaluated to find out. One of one view and an `EmptyView` answers
    /// `true`, as an `if` does: it is one view or none, and a loop still
    /// places it whole (``View/typeRowMemberCount``).
    public static var _handsOverChildren: Bool {
        TrueContent._handsOverChildren || FalseContent._handsOverChildren
    }
}

@MainActor extension ModifiedView {
    /// A modifier on views that hand over several hands over each of them,
    /// modified (`ModifiedView`'s `ChildViewProvider` conformance) — so a
    /// view whose body is `Group { a; b }.padding()` is `a` and `b`, each
    /// padded, as SwiftUI's is (``View/_handsOverChildren``).
    public static var _handsOverChildren: Bool { Content._handsOverChildren }
}

extension View where Self: ContentRewrapping {
    /// A wrapper that hands its content's members on, each inside a copy of
    /// itself, hands over what its content does (``View/_handsOverChildren``):
    /// `Group { a; b }.frame(width: 3)` as a body is `a` and `b`, each framed.
    /// The effect wrappers (`.onAppear`, `.task`, …) are not
    /// `ContentRewrapping`, and answer `false`: SwiftUI fires such an effect
    /// on several views once, so a view whose body is one stays one child.
    @usableFromInline package static var _handsOverChildren: Bool { WrappedContent._handsOverChildren }
}

// An `AnyView` answers `false` — what it erases is not in its type — so a view
// whose body is one is the one child it was. An `AnyView` itself is taken
// apart where it erases such a view (`AnyView.childViews(context:)`).

extension View {
    // Probe: `Tools/SwiftUIProbes/Sections and subview counting/composite.swift`
    // (macOS 15.8). Decisions D1S, B-D1S-6.
    /// The children a view of the app's own hands the container resolving it,
    /// when its `body` is a provider of children, or `nil` for any other view —
    /// which is the one child it always was.
    ///
    /// Measured on macOS 15.8: `struct Rows: View { var body: some View { a; b } }`
    /// beside a view is three subviews of a `Layout`, an `HStack` lays all three
    /// along its row, a `VStack` spaces each, a `ZStack` overlaps them,
    /// `Group(subviews:)` counts two, a `List` draws three rows; so is one inside
    /// another, a body that is a loop (each row), and one that is an
    /// `if` (none while false). Here such a view was one child everywhere, its body
    /// stacked in a column.
    ///
    /// `context` is the view's own — the identity it would draw at as one child.
    /// Its body is evaluated as a render evaluates it (`RenderWalk.evaluateCompositeBody`:
    /// `@State` bound at that identity, `@Environment` resolved, observed) and
    /// resolved one identity step in, where the render walk puts a body, each
    /// child pinned there: so the view keeps its `@State`, and every view of its
    /// body the identity, the `@State` and the render-cache entries it had when
    /// the view was drawn whole.
    ///
    /// Gated by ``View/_handsOverChildren`` — its type's kept answer, worked out
    /// once down the chain of `body` types — so a view whose body is a stack, a
    /// `Text`, or anything else that is one view is never evaluated here.
    ///
    /// A view nested in itself through such bodies is taken apart at every level
    /// at once, each level a descent of this walk, so the walk stops where the
    /// stack runs short (`StackGuard.hasHeadroomUncounted()`): the view is then
    /// the one child it was, drawn whole, and its own descent truncates under the
    /// render's guard, which counts.
    ///
    /// Such a view under modifiers that hand each member a copy of themselves
    /// (``View/isWrapperOverComposite``) is its body's views too, each modified,
    /// as SwiftUI's is (measured, `composite-bodies.out`: `Rows().padding(.leading,
    /// 5)` pads each): resolved where a modifier on a `Group` of them resolves
    /// its members, so a body that reads what an environment wrapper publishes
    /// chooses its views by it, as drawn whole.
    @MainActor
    package func compositeMembers(context: RenderContext) -> [ChildView]? {
        guard Self._handsOverChildren, context.stateStorage != nil, !(Self.self is any ChildViewProvider.Type) else {
            return nil
        }
        guard Body.self != Never.self, !(Self.self is any Renderable.Type) else {
            return wrappedCompositeMembers(context: context)
        }
        guard StackGuard.hasHeadroomUncounted() else {
            StackGuard.noteReadThroughStop()
            return nil
        }
        // What the body's walk hands the `@Environment`s in a class property the
        // view holds, as other than the object's primary holder, is put back only
        // after the content of the composite around the container, not after
        // these members: the container draws them among its other children
        // (decisions-DYNVFIX B-DYNVFIX-3, "Left").
        let body = RenderWalk.evaluateCompositeBody(of: self, context: context)
        let bodyContext = context.withChildIdentity(type: Body.self)
        return resolveChildViews(from: body, context: bodyContext).map {
            $0.pinningIdentity(to: bodyContext.identity)
        }
    }
}

// MARK: - Under Modifiers

extension View {
    // Probe: `Tools/SwiftUIProbes/Sections and subview counting/composite-bodies.swift`
    // (macOS 15.8): `Rows().padding(.leading, 5)` lays `a` at 5 and `b` at 30.
    /// The members of a view of the app's own under this one, a wrapper that hands
    /// each member of its content a copy of itself, each in that copy — or `nil`
    /// for any other wrapper.
    ///
    /// Resolved as the wrapper resolves a `Group`'s members: a modifier's in the
    /// context it is given (`ModifiedView`'s `ChildViewProvider` conformance), a
    /// ``ContentRewrapping``'s in the one it lays its content out in, at its own
    /// identity (``SingleContentWrapper/membersContext(_:)``), and an effect's
    /// copies keyed to one place, so `.onAppear` written once fires once, as
    /// SwiftUI's does (``OnceAcrossMembers``).
    @MainActor
    private func wrappedCompositeMembers(context: RenderContext) -> [ChildView]? {
        if let modified = self as? any CompositeMembersModifying {
            return modified.modifiedCompositeMembers(context: context)
        }
        if let effect = self as? any OnceAcrossMembers {
            return effect.anchoredCompositeMembers(context: context)
        }
        if let wrapper = self as? any ContentRewrapping {
            return wrapper.rewrappedCompositeMembers(context: context)
        }
        return nil
    }
}

extension ContentRewrapping {
    /// ``wrappedCompositeMembers(of:context:)`` of a ``ContentRewrapping``, the
    /// existential opened.
    @MainActor
    fileprivate func rewrappedCompositeMembers(context: RenderContext) -> [ChildView]? {
        let wrapperZIndex = (self as? ZIndexProviding)?.zIndexValue
        return wrappedContent.compositeMembers(context: membersContext(context))?.map {
            $0.rewrapped(by: self, wrapperZIndex: wrapperZIndex)
        }
    }
}

extension OnceAcrossMembers {
    /// ``wrappedCompositeMembers(of:context:)`` of an effect's wrapper, the
    /// existential opened: each copy keyed to the place the effect written once
    /// keys (``OnceAcrossMembers/anchoredMembers(_:context:)``).
    @MainActor
    fileprivate func anchoredCompositeMembers(context: RenderContext) -> [ChildView]? {
        guard let members = wrappedContent.compositeMembers(context: membersContext(context)) else {
            return nil
        }
        return anchoredMembers(members, context: context)
    }
}

/// A `ModifiedView`, whose content type only a conformance can name: the
/// members of the view of the app's own it modifies, each modified.
@MainActor
package protocol CompositeMembersModifying {
    /// The content's members (`compositeMembers(context:)`), each in a
    /// copy of this modifier, or `nil` where the content is one child.
    func modifiedCompositeMembers(context: RenderContext) -> [ChildView]?
}

@MainActor extension ModifiedView: CompositeMembersModifying {
    package func modifiedCompositeMembers(context: RenderContext) -> [ChildView]? {
        content.compositeMembers(context: context)?.map { $0.modified(by: modifier) }
    }
}
