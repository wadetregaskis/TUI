//  🖥️ TUI — A Terminal UI framework for Swift
//  SingleContentWrapper.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUICore

// MARK: - Single-Content Wrappers

// Not public. Could be public with child hosting (`renderToBuffer(_:context:)`), if wrappers an app writes need
// their content's guides and priorities to pass through.
/// A view whose whole job is to wrap exactly ONE content view and adjust
/// something about how it renders — the shape `.foregroundStyle`, `.opacity`,
/// `.frame` and dozens of other modifier factories return.
///
/// It exists for one reason: a wrapper stands between a container and the
/// content it was handed, and when that content is SEVERAL views rather than
/// one, the container must still see the members. SwiftUI states the rule for
/// `Group` ("The modifier applies to all members of the group — and not to the
/// group itself") and it holds for layout as well as for paint — measured, not
/// assumed: `HStack { Group { Text("AA"); Text("BB") }.frame(width: 80) }` in
/// the real framework lays the two texts out at exactly the frames writing
/// `.frame(width: 80)` on each member separately produces.
///
/// ``ModifiedView`` reaches its members without this, because a `BufferModifier`
/// is a VALUE it can carry to each of them (see `ChildView.modified(by:)`). A
/// bare wrapper has no such value — re-wrapping means calling its own
/// initialiser, whose content type is the wrapper's generic parameter and so
/// cannot be bound to an `any View`. ``ContentRewrapping/rewrapping(_:)`` is
/// that initialiser call, written once per wrapper, and it is the ONLY member a
/// conformance has to spell: it is generic over the new content, so passing an
/// existential to it opens the existential instead of failing to convert.
///
/// Public, where the rest of the view-resolution plumbing (`ChildViewProvider`,
/// `ChildInfoProvider`, `ExplicitIDProviding`, `ZIndexProviding`) is `package`,
/// for the witnesses it supplies: the extension on ``View`` below answers
/// `View._providesAlignmentGuide`, `View._providesZIndex` and the other
/// static questions for every wrapper, and those answer public requirements of
/// a public protocol, which an extension constrained to a `package` protocol
/// could not declare. It is not a protocol for an app's own views to adopt.
///
/// - Important: Conform a wrapper to `ChildViewProvider` only when its effect
///   is one every member should get. That is true of anything cosmetic, spatial
///   or environmental, and NOT true of a wrapper that performs an effect or
///   registers something: distributing it would multiply the effect by the
///   member count. `.onAppear` on a `ForEach` of fifty rows fires ONCE in
///   SwiftUI — also measured — so a blanket conformance would turn one call
///   into fifty while leaving every layout test green.
@MainActor
@usableFromInline
package protocol SingleContentWrapper {
    /// The type of the content this wrapper was built around.
    associatedtype WrappedContent: View

    /// The content this wrapper was built around.
    var wrappedContent: WrappedContent { get }

    /// Static witness: whether this wrapper lays its content out exactly
    /// where it is itself laid out — at its own size, origin and identity —
    /// so that a guide its content sets is its own, unmoved. The witness for
    /// size-neutrality that a guide needs before it may pass a wrapper: a
    /// guide is a closure evaluated against the dimensions its view laid out
    /// at, and one handed a wrapper's dimensions that are not its view's
    /// reports a position from the wrong coordinate space.
    ///
    /// `false` by default, so a wrapper that moves or resizes its content
    /// (a toolbar round it, a list row's insets) stops a guide rather than
    /// report it wrongly; a wrapper that only publishes to its subtree,
    /// rewrites the cells its content drew or records an effect answers
    /// `true`. A wrapper that moves its content by a known offset answers the
    /// guide query itself instead (`.padding`, `.frame`, `.border`).
    static var _keepsContentGeometry: Bool { get }

    /// The context this wrapper lays its content out in, given its own — the
    /// one its measure hands its content: the environment it publishes to its
    /// subtree, the flags it sets. For a walk that reads the content without
    /// laying the wrapper out: the resolution of its content's members
    /// (`ChildViewProvider` for a ``ContentRewrapping`` wrapper), which
    /// evaluates the body of a view of the app's own among them, and a guide
    /// query, which lays the content out to ask it.
    ///
    /// Not the context above it, even for a wrapper that draws its content
    /// unchanged and is its content's size: an environment write —
    /// `.lineLimit(1)`, `.controlSize(.large)`, `.textCase(.uppercase)`, a
    /// theme — lays the same content out at another size. A guide query that
    /// stepped through such a write in the context above it measured the
    /// content without the write, and placed the guide where nothing is
    /// drawn: `VStack { a text that wraps; Text("B").alignmentGuide(.top) { _
    /// in 0 } }.lineLimit(1)` reported its guide under a first row three lines
    /// tall, where the drawn row is one.
    ///
    /// `nil` by default — not said — and then the content's members are
    /// resolved in the wrapper's own context, and a guide query stops at the
    /// wrapper: a wrong position is worse than a documented stop. Worked out
    /// as the measure works it out — through the helper the measure uses, so
    /// the two cannot drift — so it notes what a measure notes (an
    /// environment value applied, once a pass) and does nothing more. A
    /// wrapper that starts writing to its content's context must say so here.
    func wrappedContentContext(_ context: RenderContext) -> RenderContext?
}

extension SingleContentWrapper {
    /// A wrapper is not taken to keep its content's geometry unless it says so.
    public static var _keepsContentGeometry: Bool { false }

    /// Not said, unless a wrapper says.
    @usableFromInline
    package func wrappedContentContext(_ context: RenderContext) -> RenderContext? { nil }

    /// The context this wrapper's content's members are resolved in: the one
    /// it lays its content out in (``wrappedContentContext(_:)``), at the wrapper's
    /// own identity — each member is drawn inside a copy of the wrapper, at
    /// the identity the container gives it, so it is pinned where a member
    /// resolved in the wrapper's own context was — or the wrapper's own where
    /// it has not said.
    package func membersContext(_ context: RenderContext) -> RenderContext {
        guard var inner = wrappedContentContext(context) else { return context }
        inner.identity = context.identity
        return inner
    }
}

extension SingleContentWrapper {
    /// Whether wrappers of this type lay their content out where they are laid out
    /// themselves: they say so (``SingleContentWrapper/_keepsContentGeometry``),
    /// or they draw their content unchanged at their own identity
    /// (`DrawsContentUnchanged`), which keeps its geometry a fortiori.
    @MainActor
    package static var keepsContentGeometry: Bool {
        _keepsContentGeometry || Self.self is any DrawsContentUnchanged.Type
    }
}

extension View {
    /// The nearest thing at or inside this view that conforms to `T`, looking through
    /// any number of single-content wrappers.
    ///
    /// This is the READ direction: metadata travelling UP to a container that is
    /// asking, rather than an adjustment travelling DOWN to members. A wrapper
    /// swallowed it before, so `.zIndex(1).padding(0)` silently lost its place in
    /// the draw order — measured in the real framework, SwiftUI keeps it:
    /// `ZStack { Color.red.zIndex(1).padding(0); Color.green }` renders red on top,
    /// exactly as `.zIndex(1)` alone does, where without the z-index green wins.
    ///
    /// - Important: NEVER call this without first checking the static witness that
    ///   gates it (``View/_providesZIndex`` and friends). The witness is a
    ///   compile-time constant chain and answers `false` for almost every child of
    ///   almost every container; this walk is a sequence of runtime conformance
    ///   casts on one of the hottest paths there is. The witness makes the walk
    ///   unreachable for a child that has nothing to find, which is the only reason
    ///   it is affordable.
    ///
    /// The loop terminates because each step moves strictly inward through a
    /// statically nested generic type, which is finite by construction — no view
    /// can be its own content.
    @MainActor
    package func throughWrappers<T>(as type: T.Type = T.self) -> T? {
        var current: any View = self
        while true {
            if let found = current as? T { return found }
            guard let wrapper = current as? any SingleContentWrapper else { return nil }
            current = wrapper.wrappedContent
        }
    }
}

// `.frame`, `.border` and `.offset` translate guides since 2026-10-18. The
// separator guide inside `.onTapGesture`: decisions B-D6L-3.
// Package, as the protocol is, so a PUBLIC wrapper cannot take these as its witnesses: `View`'s own defaults would
// answer for it, without a word. Each of the three (`ModifiedView`, `EquatableView`, `_MemoizedView`) states the
// same answers itself. `PublicWrapperWitnessTests` holds them to it.
/// The static witnesses, forwarded through a wrapper so the walk above is
/// reachable at all.
///
/// Each is a compile-time constant chain, so a wrapper around a `Text` still
/// folds to `false` and costs nothing — which is what makes forwarding them
/// affordable where a runtime probe of every child would not be.
///
/// ``View/_providesZIndex``, ``View/_providesContainerValues`` and
/// ``View/_statesSpacingPreference`` are forwarded.
/// A container value is a VALUE, the same whatever size the view ends up, which
/// is what makes a z-index safe to forward too; and SwiftUI documents and does
/// exactly this for it: a value "is unaffected by views that aren't
/// containers", so `Text("a").tag(5).padding()` still has tag 5 for the
/// container that reads it. The other two witnesses are NOT forwarded as they
/// stand, and neither omission is an oversight:
///
/// - ``View/_isSpacer`` is a claim about LAYOUT PARTICIPATION, and a wrapper is
///   entitled to change it. `Spacer().frame(width: 5)` is a fixed five-cell gap,
///   not a flexible one, and forwarding the flag would make the stack treat it
///   as flexible and ignore the frame. A spacer that must survive a wrapper
///   reaches its container by the other route, `ChildView.rewrapped(by:)`,
///   which carries the MEMBER's flag across rather than re-reading it off the
///   wrapper.
/// - ``View/_providesAlignmentGuide`` is worse than either, because it would
///   look like it worked. A guide is a closure EVALUATED AGAINST the dimensions
///   the view laid out at, and the walk would hand the inner view's closure
///   the OUTER, wrapped size — so `.alignmentGuide(.leading) { $0.width }
///   .padding(1)` would resolve against a width two cells larger than the one
///   the closure was written for, and report a position from the wrong
///   coordinate space. SwiftUI gets this right by TRANSLATING the guide as each
///   wrapper changes the geometry, and so does TUI where it can: the views
///   that know where they put their content — the stacks, and padding through
///   `BufferModifier._translatesAlignmentGuides` — forward the witness and
///   answer a context-carrying guide query that moves the content's guide by
///   that offset — and so do `.frame`, `.border` and `.offset`.
///   A wrapper that does not change its content's geometry at all forwards
///   it unmoved, and says so with the witness for size-neutrality,
///   ``SingleContentWrapper/_keepsContentGeometry``, or by drawing its
///   content unchanged at its own identity (`DrawsContentUnchanged`): a
///   list row's separator guide written inside `.onTapGesture` was not found
///   without it, nor a stack's alignment guide inside
///   one. Every other wrapper stops a guide rather than report the wrong
///   position.
///
///   The witness only says a guide may be inside. The guide query
///   (`AlignmentGuideQuery.explicitValue(of:in:context:)` in TUIFoundation) steps through
///   such a wrapper only where it states the context it lays its content out
///   in (``SingleContentWrapper/wrappedContentContext(_:)``), and asks in that
///   context. Where it states nothing the query answers `nil`, as for a
///   wrapper whose witness is `false`.
extension View where Self: SingleContentWrapper {
    /// The content's answer where this wrapper keeps its content's geometry
    /// (``keepsContentGeometry``): a guide set inside it is then the
    /// wrapper's own, as SwiftUI passes a guide through every single-child
    /// modifier. Otherwise the body's, as for any view. Kept per type
    /// (``BodyWitnessMemo``), since the question is a conformance check.
    @usableFromInline package static var _providesAlignmentGuide: Bool {
        unsafe BodyWitnessMemo.answer(in: BodyWitnessMemo.alignmentGuide, for: Self.self) {
            if keepsContentGeometry { return WrappedContent._providesAlignmentGuide }
            guard Body.self != Never.self, !(Self.self is any Renderable.Type) else { return false }
            return Body._providesAlignmentGuide
        }
    }

    /// The content's answer: a z-index bound inside this wrapper is still a
    /// z-index, so the gate that decides whether to look for one has to say so.
    ///
    /// A z-index is safe to forward unconditionally, where a spacer flag or a
    /// guide is not, and the reason is that it is **dimension-independent**:
    /// `.zIndex(1)` means the same number whatever size the view ends up, so a
    /// wrapper cannot invalidate it. See the type-level note for the other two.
    @usableFromInline package static var _providesZIndex: Bool { WrappedContent._providesZIndex }

    /// The content's answer, for the reason a z-index's is forwarded: a
    /// container value written inside this wrapper is still the view's.
    @usableFromInline package static var _providesContainerValues: Bool { WrappedContent._providesContainerValues }

    /// The content's answer, for the same reason: a layout priority is a
    /// number, the same whatever size the view ends up, so
    /// `Text(…).layoutPriority(1).foregroundStyle(.red)` keeps its priority,
    /// as SwiftUI's does. A wrapper that lays its content out anew answers
    /// `false` instead, as SwiftUI loses the priority there: `ModifiedView`
    /// whose modifier ``BufferModifier/_changesLayout`` (padding), a frame
    /// and a position.
    @usableFromInline package static var _providesLayoutValues: Bool { WrappedContent._providesLayoutValues }

    /// The content's answer: a `.frame` or a `.foregroundStyle` around a
    /// `TextEditor` still has the editor's surface at its edges, as
    /// `TextEditor(…).frame(height: 4).border()` writes it.
    @usableFromInline nonisolated package static var _paintsToItsEdges: Bool { WrappedContent._paintsToItsEdges }

    // SwiftUI measured in `Tools/SwiftUIProbes/Stack spacing per pair/spacing.out`.
    /// The content's answer: a spacing preference is about the view's EDGES,
    /// and a single-content wrapper — a tag, an `.id`, a focus or gesture
    /// modifier — moves none of them, so the content's preference is the
    /// wrapper's. SwiftUI keeps it through `.id` and `.padding(0)` too. Padding,
    /// a frame that sets a width or a height, and `.position`, which do move
    /// their content's edges, say so themselves: each states the default on
    /// the edges it moves (`StackSpacingPreference.swift`).
    @usableFromInline package static var _statesSpacingPreference: Bool { WrappedContent._statesSpacingPreference }
}

// GROUP-WRAPPERS (2026-12-06): SwiftUI measured in
// `Tools/SwiftUIProbes/Modified groups (GROUP-WRAPPERS)/`; some seventy-five
// wrappers failed `GroupWrapperWalkTests` when it was written.
/// A ``SingleContentWrapper`` that can also put a copy of itself around some
/// OTHER view — which is what a container needs to reach past it to the members
/// of multi-view content and still apply the adjustment to each of them.
///
/// Split from ``SingleContentWrapper`` because the two directions cost very
/// different things. Naming the content is one line and always safe; being
/// re-wrapped around each member is a decision per wrapper (see the note on
/// ``SingleContentWrapper``), and ``rewrapping(_:)`` is the only member of
/// either protocol that cannot be written mechanically. Keeping them apart lets
/// every single-content wrapper answer the READ question — where a wrapper
/// currently swallows a z-index, an alignment guide or a spacer flag — without
/// each one having to earn the right by answering the harder one.
///
/// Nearly every modifier's wrapper is one. SwiftUI puts a modifier written on a
/// group round each member, so the container round it still lays out, lists
/// or lays out as form rows each member, the modifier on each — overlays,
/// clips, context menus, hover and key actions, focus, list-row settings,
/// preferences. The
/// few it applies to the group as one view (`.focusSection()`,
/// `.onGeometryChange`, `.searchable`, …), those whose copy per member would
/// show twice what was written once (`.popover`, `.toolbar { … }`, which
/// SwiftUI does duplicate), and the rest that draw a group whole, are listed
/// with their reasons in `GroupWrapperWalkTests`, which fails for a new
/// modifier's wrapper that neither hands a group's members on nor is listed
/// there.
@MainActor
@usableFromInline
package protocol ContentRewrapping: SingleContentWrapper {
    /// A copy of this wrapper around `view` instead of its own content.
    ///
    /// Generic over the new content, which is what makes it usable at all:
    /// the caller holds an `any View`, and passing an existential to a generic
    /// parameter opens it to its dynamic type (SE-0352). The result is the
    /// concrete wrapper the render path measures and renders, never a wrapper
    /// around an existential — which would not compile, since an existential
    /// does not conform to the protocol it erases.
    func rewrapping<V: View>(_ view: V) -> any View
}

/// Child resolution straight through a single-content wrapper, for any wrapper
/// whose content has members of its own.
///
/// Every member comes back wrapped in a copy of the wrapper, so the adjustment
/// still applies — to each member, which is the rule. Conforming is therefore
/// a one-line `extension X: ChildViewProvider where Content: ChildViewProvider {}`
/// on top of the ``SingleContentWrapper`` conformance: there is no body to
/// write, and no per-wrapper chance to get the identity bookkeeping wrong.
///
/// Conditional on the content having members, so nothing else changes: a
/// wrapper around an ordinary single view stays exactly as opaque as it was,
/// and the witness is a compile-time fact rather than a cast per child.
extension ChildViewProvider where Self: ContentRewrapping, WrappedContent: ChildViewProvider {
    /// The content's members, each one back inside a copy of this wrapper.
    ///
    /// Resolved in the context the wrapper lays its content out in, at its own
    /// identity (``SingleContentWrapper/membersContext(_:)``): a view of the
    /// app's own among the members has its body evaluated there, so a body
    /// that reads the value an environment wrapper publishes chooses its views
    /// by it — `Group { Badge() }.environment(\.label, "set")` — as it does
    /// drawn whole. Resolved in the wrapper's own context, it read the value
    /// from above the wrapper.
    ///
    /// - Parameter context: The rendering context.
    /// - Returns: One `ChildView` per member of the content.
    package func childViews(context: RenderContext) -> [ChildView] {
        let wrapperZIndex = (self as? ZIndexProviding)?.zIndexValue
        return wrappedContent.childViews(context: membersContext(context)).map {
            $0.rewrapped(by: self, wrapperZIndex: wrapperZIndex)
        }
    }

    /// The content's answer: whether the resolution is worth remembering is a
    /// property of how many children it produces, which the wrapper does not
    /// change.
    package var childViewsAreWorthMemoising: Bool { wrappedContent.childViewsAreWorthMemoising }

    /// Forwarded, or a wrapped `if`/`else` would resolve both of its branches
    /// against one identity and the two arms would share a `@State` box — the
    /// defect `ChildViewProvider/identityBranchLabel` exists to prevent, one
    /// wrapper further out.
    package var identityBranchLabel: String? { wrappedContent.identityBranchLabel }

    /// The content's answer: a `Section` with a style on it is still a
    /// section to a container that keeps sections whole.
    package func staysWhole(in context: RenderContext) -> Bool { wrappedContent.staysWhole(in: context) }
}

extension ChildInfo {
    /// Creates a ChildInfo for a single view.
    ///
    /// If the view conforms to `SpacerProtocol`, the returned info marks it as such
    /// with its minimum length. Otherwise the view is rendered into a
    /// ``FrameBuffer`` via ``renderToBuffer(_:context:)``.
    ///
    /// - Parameters:
    ///   - view: The child view.
    ///   - context: The rendering context.
    /// - Returns: A `ChildInfo` describing the view.
    @MainActor
    package static func make<V: View>(for view: V, context: RenderContext) -> ChildInfo {
        // Static witnesses gate the rare conformance casts: only a z-index wrapper
        // is cast to `ZIndexProviding`, only a spacer to `SpacerProtocol`. The common
        // child (neither) does no speculative cast at all.
        let zIndex = ChildView.zIndexInfo(of: view)
        let spacer = ChildView.spacerInfo(of: view)
        if spacer.isSpacer {
            return ChildInfo(
                buffer: nil,
                isSpacer: true,
                spacerMinLength: spacer.minLength,
                size: nil,
                zIndex: zIndex
            )
        }
        return ChildInfo(
            buffer: renderToBuffer(view, context: context),
            isSpacer: false,
            spacerMinLength: nil,
            size: nil,
            zIndex: zIndex
        )
    }
}
