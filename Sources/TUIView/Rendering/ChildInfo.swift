//  🖥️ TUI — A Terminal UI framework for Swift
//  ChildInfo.swift
//
//  Created by LAYERED.work
//  License: MIT

import Observation
import TUICore

// MARK: - Child Info

/// A view that can report the explicit identity key `View.id(_:)` bound
/// somewhere in its modifier chain.
///
/// `ModifiedView` is the sole conformer and it conforms UNCONDITIONALLY —
/// hence the optional answer, `nil` for the overwhelming majority that wrap
/// some other modifier. Unconditional because the tag has to be found through
/// the chain above it: `.id(k).padding()` is a `ModifiedView` whose own
/// modifier is the padding, and only a conformer can be asked for what is
/// inside it.
@MainActor
package protocol ExplicitIDProviding {
    /// The key `View.id(_:)` bound to this view, or `nil` if it bound none.
    var explicitIDKey: String? { get }

    /// The id VALUE `View.id(_:)` bound to this view — what ``explicitIDKey``
    /// is the string of — or `nil` if it bound none: what a scroll view
    /// reports back to a `.scrollPosition(id:)` binding, which a key, being
    /// `String(describing:)` of the value, cannot be turned back into.
    var explicitID: AnyHashable? { get }
}

/// A view that carries an explicit z-index for sibling draw ordering.
///
/// Implemented by the wrapper produced by `View.zIndex(_:)`. Container views
/// that overlap their children — notably `ZStack` — read this to decide the
/// order in which children are drawn.
@MainActor
package protocol ZIndexProviding {
    /// The z-index of the view. Higher values draw later (on top).
    var zIndexValue: Double { get }
}

/// Describes a child view within a stack for layout purposes.
package struct ChildInfo {
    /// The rendered buffer of this child (nil for spacers, computed later).
    package let buffer: FrameBuffer?

    /// Whether this child is a Spacer.
    package let isSpacer: Bool

    /// The minimum length of this spacer (only relevant if isSpacer is true).
    package let spacerMinLength: Int?

    /// The size this child needs (from sizeThatFits).
    /// Only available when using two-pass layout.
    package let size: ViewSize?

    /// The child's explicit z-index (`0` unless set via `View.zIndex(_:)`).
    ///
    /// Overlapping containers like `ZStack` draw children in ascending order
    /// of this value; ties keep their original tree order.
    package let zIndex: Double

    /// Creates a new child info.
    package init(
        buffer: FrameBuffer?,
        isSpacer: Bool,
        spacerMinLength: Int?,
        size: ViewSize?,
        zIndex: Double = 0
    ) {
        self.buffer = buffer
        self.isSpacer = isSpacer
        self.spacerMinLength = spacerMinLength
        self.size = size
        self.zIndex = zIndex
    }
}

// MARK: - Child Info Provider

/// Internal protocol that allows stack containers to extract individual
/// child info from their content (which is typically a TupleView).
@MainActor
package protocol ChildInfoProvider {
    /// Returns an array of `ChildInfo`, one per child view.
    ///
    /// - Parameter context: The rendering context for child rendering.
    /// - Returns: An array of child descriptions for layout.
    func childInfos(context: RenderContext) -> [ChildInfo]
}

// MARK: - Child View Provider

/// Protocol for views that can provide type-erased children for two-pass layout.
///
/// This enables measuring children before rendering them with final sizes.
@MainActor
package protocol ChildViewProvider {
    /// Returns an array of type-erased child views for two-pass layout.
    ///
    /// - Parameter context: The rendering context (for child identity).
    /// - Returns: An array of `ChildView` wrappers.
    func childViews(context: RenderContext) -> [ChildView]

    /// Whether ``childViews(context:)`` is worth remembering for the rest of
    /// the pass — see `resolveChildViews(from:context:)`. `false` by
    /// default: a tuple of three views resolves in less time than the memo
    /// takes to look it up. `ForEach` answers `true` once it has enough rows
    /// for the reverse to hold.
    var childViewsAreWorthMemoising: Bool { get }

    /// A label naming WHICH content this provider is currently offering, when
    /// it can offer more than one and they must not share an identity.
    ///
    /// Only `ConditionalView` answers it. An `if`/`else` renders one branch or
    /// the other, and `renderToBuffer` distinguishes them with
    /// `withBranchIdentity` — but a stack does not reach that method: it
    /// FLATTENS the conditional through `childViews`, which resolved both
    /// branches against the same context. Two same-typed branches then landed
    /// on one identity and shared a `@State` box, so flipping the condition
    /// carried the old branch's state into the new one.
    ///
    /// Honoured in exactly three places, and a caller must go through one of
    /// them: the tuple splice (`TupleView.appendChildViews`, a conditional with
    /// siblings), `resolveChildViews(from:context:)` (a conditional that is a
    /// container's ONLY content, which `buildBlock` hands over bare), and the
    /// `List`'s and `Section`'s look-through (`ConditionalView.listRowsContext`
    /// in TUI, a conditional around a list's loop). The second was missing,
    /// so `VStack { if a { Row("1") } else { Row("2") } }` kept both branches at
    /// the stack's own identity. Asking a provider for `childViews(context:)`
    /// directly bypasses all three — `List` and `Section` did, and had the same
    /// hole.
    ///
    /// A label on the provider rather than a field on `ChildView`, because
    /// `ChildView` is built and copied per child per pass and its size is
    /// load-bearing — the last field added to it cost `churn` ~16% (see
    /// `ChildView.providerSlot`). This costs a word on a protocol nothing
    /// else implements.
    var identityBranchLabel: String? { get }

    /// Whether this provider is handed to the container resolving it as ONE
    /// child — itself — rather than taken apart, asked with the context its
    /// children would resolve in.
    ///
    /// Only a `Section`, and a wrapper around one, answers `true` for its own
    /// sake: a section is its header's, content's and footer's views in every
    /// container except the ones that read it as a section — a `List` and the
    /// section APIs, which resolve with `RenderContext.keepsSectionsWhole`, and
    /// a lazy stack that pins its own sections' headers and footers. An
    /// `AnyView` answers for what it erases, and is whole around one view. Honoured
    /// wherever a provider is expanded into its container: the tuple splice,
    /// `resolveChildViews(from:context:)` for a provider that is a
    /// container's whole content, and a `ForEach` row.
    func staysWhole(in context: RenderContext) -> Bool
}

extension ChildViewProvider {
    /// Not worth it, unless a provider says otherwise.
    package var childViewsAreWorthMemoising: Bool { false }

    /// Nothing to distinguish, unless a provider says otherwise.
    package var identityBranchLabel: String? { nil }

    /// Taken apart, unless a provider says otherwise.
    package func staysWhole(in context: RenderContext) -> Bool { false }
}

// MARK: - Single-Content Wrappers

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
public protocol SingleContentWrapper {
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
    public func wrappedContentContext(_ context: RenderContext) -> RenderContext? { nil }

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

/// Whether wrappers of `type` lay their content out where they are laid out
/// themselves: they say so (``SingleContentWrapper/_keepsContentGeometry``),
/// or they draw their content unchanged at their own identity
/// (`DrawsContentUnchanged`), which keeps its geometry a fortiori.
@MainActor
package func keepsContentGeometry<W: SingleContentWrapper>(_ type: W.Type) -> Bool {
    W._keepsContentGeometry || type is any DrawsContentUnchanged.Type
}

/// The nearest thing at or inside `view` that conforms to `T`, looking through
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
package func throughWrappers<T>(_ view: any View, as type: T.Type = T.self) -> T? {
    var current: any View = view
    while true {
        if let found = current as? T { return found }
        guard let wrapper = current as? any SingleContentWrapper else { return nil }
        current = wrapper.wrappedContent
    }
}

// `.frame`, `.border` and `.offset` translate guides since 2026-10-18. The
// separator guide inside `.onTapGesture`: decisions B-D6L-3.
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
///   (`explicitGuide(of:_:in:context:)` in TUIFoundation) steps through
///   such a wrapper only where it states the context it lays its content out
///   in (``SingleContentWrapper/wrappedContentContext(_:)``), and asks in that
///   context. Where it states nothing the query answers `nil`, as for a
///   wrapper whose witness is `false`.
extension View where Self: SingleContentWrapper {
    /// The content's answer where this wrapper keeps its content's geometry
    /// (``keepsContentGeometry(_:)``): a guide set inside it is then the
    /// wrapper's own, as SwiftUI passes a guide through every single-child
    /// modifier. Otherwise the body's, as for any view. Kept per type
    /// (``BodyWitnessMemo``), since the question is a conformance check.
    public static var _providesAlignmentGuide: Bool {
        unsafe BodyWitnessMemo.answer(in: BodyWitnessMemo.alignmentGuide, for: Self.self) {
            if keepsContentGeometry(Self.self) { return WrappedContent._providesAlignmentGuide }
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
    public static var _providesZIndex: Bool { WrappedContent._providesZIndex }

    /// The content's answer, for the reason a z-index's is forwarded: a
    /// container value written inside this wrapper is still the view's.
    public static var _providesContainerValues: Bool { WrappedContent._providesContainerValues }

    /// The content's answer, for the same reason: a layout priority is a
    /// number, the same whatever size the view ends up, so
    /// `Text(…).layoutPriority(1).foregroundStyle(.red)` keeps its priority,
    /// as SwiftUI's does. A wrapper that lays its content out anew answers
    /// `false` instead, as SwiftUI loses the priority there: `ModifiedView`
    /// whose modifier ``BufferModifier/_changesLayout`` (padding), a frame
    /// and a position.
    public static var _providesLayoutValues: Bool { WrappedContent._providesLayoutValues }

    /// The content's answer: a `.frame` or a `.foregroundStyle` around a
    /// `TextEditor` still has the editor's surface at its edges, as
    /// `TextEditor(…).frame(height: 4).border()` writes it.
    nonisolated public static var _paintsToItsEdges: Bool { WrappedContent._paintsToItsEdges }

    // SwiftUI measured in `Tools/SwiftUIProbes/Stack spacing per pair/spacing.out`.
    /// The content's answer: a spacing preference is about the view's EDGES,
    /// and a single-content wrapper — a tag, an `.id`, a focus or gesture
    /// modifier — moves none of them, so the content's preference is the
    /// wrapper's. SwiftUI keeps it through `.id` and `.padding(0)` too. Padding,
    /// a frame that sets a width or a height, and `.position`, which do move
    /// their content's edges, say so themselves: each states the default on
    /// the edges it moves (`StackSpacingPreference.swift`).
    public static var _statesSpacingPreference: Bool { WrappedContent._statesSpacingPreference }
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
public protocol ContentRewrapping: SingleContentWrapper {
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
        wrappedContent.childViews(context: membersContext(context)).map { $0.rewrapped(by: self) }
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
package func makeChildInfo<V: View>(for view: V, context: RenderContext) -> ChildInfo {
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

// MARK: - Two-Pass Layout Support

/// Measures a child view without rendering it.
///
/// Uses `sizeThatFits` if the view is `Layoutable`, otherwise falls back
/// to rendering and measuring the buffer.
///
/// - Parameters:
///   - view: The child view.
///   - proposal: The proposed size from the parent.
///   - context: The rendering context.
/// - Returns: The size this view needs.
@MainActor
package func measureChild<V: View>(_ view: V, proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
    memoizedMeasure(view, proposal: proposal, context: context, remembersDescendants: true)
}

/// ``measureChild(_:proposal:context:)`` for a question nothing else in the
/// pass will ask: this pass's memo keeps the answer, and none of the answers
/// the measure found on the way to it.
///
/// For a probe — a measure made to learn one thing about a subtree that is
/// drawn, and so measured, somewhere else, at another identity or from a
/// view value built afresh. Every node a measure visits leaves an entry in
/// the per-pass memo, and a probe's are dead weight: nothing but the probe
/// measures there, and the probe's own entry already answers a repeat of it.
/// They are not free, either. The memo is one dictionary, emptied every pass
/// with its capacity kept, so what a probe adds to the biggest pass is paid
/// until the scratch trimmer next looks, and enough of it tips the table past
/// a power of two — a doubled table kept for hundreds of frames, and the old
/// one alive beside the new one while it rehashes.
///
/// Lookups still read the memo, the probe's own and every one beneath it: an
/// answer another measure stored is as good here as anywhere, and the subtree
/// a probe asks about has usually just been measured by the render that laid
/// it out. Only storing stops — beneath the probe a miss is measured and kept
/// nowhere, which a probe inside a probe finds too (``RenderCache/isProbing``).
@MainActor
package func measureChildRememberingOnlyItself<V: View>(
    _ view: V, proposal: ProposedViewSize, context: RenderContext
) -> ViewSize {
    memoizedMeasure(view, proposal: proposal, context: context, remembersDescendants: false)
}

/// The body of ``measureChild(_:proposal:context:)`` and its probe twin
/// ``measureChildRememberingOnlyItself(_:proposal:context:)``: the
/// deep-nesting guard, this pass's measure memo, and the measure itself.
///
/// Inlined into both, so the flag is a constant each folds away:
/// `measureChild` is on the path deep nesting recurses through, and a branch
/// or a larger frame there is paid by every measured node.
@inline(__always)
@MainActor
private func memoizedMeasure<V: View>(
    _ view: V, proposal: ProposedViewSize, context: RenderContext, remembersDescendants: Bool
) -> ViewSize {
    // Deep-nesting guard: if the recursion is about to overflow the stack, stop
    // descending and answer the size of the notice drawn in its place, rather
    // than crash with SIGSEGV. See StackGuard — this measures the real remaining
    // stack, so it only ever trips on pathologically deep trees. Not zero: see
    // `DepthLimit`.
    if !StackGuard.hasHeadroom() { return DepthLimit.measured(V.self, proposal: proposal, context: context) }

    // Serve this pass's memo if the same view has already been measured at the
    // same proposal. Two-pass layout re-measures a subtree once per enclosing
    // level, so a chain of N nested containers measures the tail N times —
    // O(depth²) work for O(depth) tree (measured: the `deep` stress scenario
    // costs 7.0ms / 78.2ms / 474.7ms per frame at 1×/4×/10× depth).
    //
    // Only when a `VolatileReadTracker` is already installed: the render loop
    // installs one for each walk, and requiring it keeps this off standalone
    // measurement paths (and off the cost of minting one per call) and off
    // what is measured between walks, when the loop has taken it down
    // (`RenderCache.endVolatileReadTracking()`).
    //
    // Read off the CACHE, not out of the environment. It is the same object —
    // `EnvironmentValues.installVolatileReadTracker` puts it in both places —
    // but this gate is passed once per measured node, ~14,400 times on a
    // `fanout` frame, and an `EnvironmentValues` read of a present key is a
    // hash, an `[ObjectIdentifier: Any]` probe, a `swift_dynamicCast` and a
    // retain, where the mirror is a load from a class this context already
    // holds as a stored field. The same hoist `renderCache` and `stateStorage`
    // got, one level further in.
    if let cache = context.renderCache, let tracker = cache.volatileReadTracker {
        // Debug-only, and the whole reason reading the mirror is sound: if some
        // path installed a tracker into the environment WITHOUT mirroring it,
        // or measured in a context an earlier walk captured after a later walk
        // installed its own, the counters snapshotted below belong to a
        // different object than the one this subtree's volatile reads record
        // to, and every unsafe measurement would be stored as safe — wrong
        // sizes, no diagnostic.
        // Costs exactly the environment probe this change removes, in builds
        // where nothing is being measured.
        assert(
            context.environment.volatileReadTracker === tracker,
            "the pass's volatile-read tracker was installed without mirroring it onto the render "
                + "cache — install one with EnvironmentValues.installVolatileReadTracker(_:) — or "
                + "outlived its walk (RenderCache.endVolatileReadTracking())")
        // `nil` for a view whose value cannot be hashed without reading bytes
        // it may leave undefined (see `ValueHashPlan.Shape.bypass`): measured,
        // and neither looked up nor kept.
        let key = measureKey(for: view, proposal: proposal, context: context, cache: cache)
        if let key,
            let served = servedMeasure(view, key: key, proposal: proposal, context: context, cache: cache)
        {
            return served
        }
        // The same gate `EquatableView`/`_MemoizedRow` use: a subtree that
        // declares a render side effect or reads a per-frame-volatile value is
        // measured, but not remembered.
        let unsafeBefore = tracker.cacheUnsafeCount
        // A computation of its own, whose lease the entry records and a hit
        // hands on: a size measured here and served later this pass into a
        // computation whose result is kept — a hug's walk, a memo's size —
        // keeps the scopes this measure armed. Its OWN lease, never the one
        // enclosing it: that may be the frame's, which a kept result must never
        // hold (it holds every lease the frame used, and each frame would hold
        // the one before), or an enclosing computation's, which holds this one
        // (see `ObservationLeases`).
        let leaseMark = cache.leases.beginComputation()
        let size: ViewSize
        if remembersDescendants {
            size = measureChildUncached(view, proposal: proposal, context: context)
        } else {
            // The memo detached from everything beneath, and read-only there:
            // the probe's subtree reads it (below) but stores nothing, and this
            // measure's own store below is the one entry a probe keeps.
            // Detached rather than held by a count every store would test:
            // that check, on the store path every measured node takes, cost
            // `churn` 2.1% and `gradients` 1.2% with no probe in the tree at
            // all. Put back as found, for a tracker installed beneath a probe
            // (`withVolatileReadTracker`) with a probe of its own under it.
            let wasProbing = cache.isProbing
            cache.volatileReadTracker = nil
            cache.isProbing = true
            size = measureChildUncached(view, proposal: proposal, context: context)
            cache.isProbing = wasProbing
            cache.volatileReadTracker = tracker
        }
        let lease = cache.leases.endComputation(leaseMark)
        if let key, tracker.cacheUnsafeCount == unsafeBefore {
            cache.storeMeasure(
                key: key,
                proposalWidthWasSpecified: proposal.width != nil,
                proposalHeight: proposal.height,
                availableHeight: context.availableHeight,
                size: size,
                lease: lease,
                measuring: view)
        }
        return size
    }
    // Beneath a probe: asked only where the gate above found no tracker, so an
    // ordinary measure in the render loop, which always has one, never reads it.
    if let cache = context.renderCache, cache.isProbing {
        return measureBeneathProbe(view, proposal: proposal, context: context, cache: cache)
    }
    return measureChildUncached(view, proposal: proposal, context: context)
}

/// A measure beneath a probe: served from this pass's memo when it can be, and
/// measured and kept nowhere when it cannot. See
/// ``measureChildRememberingOnlyItself(_:proposal:context:)``.
///
/// Out of line, so the path an ordinary measure takes is only the call to it,
/// behind a test it never passes.
@inline(never)
@MainActor
private func measureBeneathProbe<V: View>(
    _ view: V, proposal: ProposedViewSize, context: RenderContext, cache: RenderCache
) -> ViewSize {
    let key = measureKey(for: view, proposal: proposal, context: context, cache: cache)
    if let key, let served = servedMeasure(view, key: key, proposal: proposal, context: context, cache: cache) {
        return served
    }
    cache.measuresBeneathProbes &+= 1
    if cache.probeMissLog != nil {
        if let key {
            cache.probeMissLog?.append(
                "\(V.self) \(key); held: \(cache.measureKeys(sharingTypeAndIdentityWith: key))")
        } else {
            cache.probeMissLog?.append("\(V.self) unhashable")
        }
    }
    return measureChildUncached(view, proposal: proposal, context: context)
}

/// This pass's measure-memo key for `view` asked `proposal` in `context`, or
/// `nil` when `view`'s value cannot be hashed — its type holds something the
/// value hash cannot read without reading bytes a value may leave undefined —
/// and the memo must measure it without looking it up or keeping it.
@inline(__always)
@MainActor
private func measureKey<V: View>(
    for view: V, proposal: ProposedViewSize, context: RenderContext, cache: RenderCache
) -> RenderCache.MeasureKey? {
    // An action never sizes a view: see `_SizedWithoutItsActions`.
    guard let valueHash = viewValueHash(view, plans: cache.valueHashPlans, leavingOutActions: true) else {
        cache.noteMeasureMemoBypass()
        // A chain of `AnyView`s too long to hash asks for a whole stack of steps
        // at every level: it counts toward what stops the walk.
        if cache.valueHashPlans.takeStackRanShort() { StackGuard.noteStop() }
        return nil
    }
    return RenderCache.MeasureKey(
        identityHash: measureIdentityHash(context),
        effectiveWidth: proposal.width ?? context.availableWidth,
        availableWidth: context.availableWidth,
        hasExplicitWidth: context.hasExplicitWidth,
        hasExplicitHeight: context.hasExplicitHeight,
        viewType: ObjectIdentifier(V.self),
        valueHash: valueHash)
}

/// What this pass's measure memo holds at `key` for this query, or `nil` when
/// it holds nothing that can serve it.
///
/// Under ``RenderCache/verifiesMeasureMemo`` a hit is measured afresh and the
/// fresh size returned, with any difference from the served one noted.
@inline(__always)
@MainActor
private func servedMeasure<V: View>(
    _ view: V, key: RenderCache.MeasureKey, proposal: ProposedViewSize, context: RenderContext,
    cache: RenderCache
) -> ViewSize? {
    // What this query can accept without a clamp — the gate a stored
    // ``ViewSize/isNaturalSize`` answer has to clear to serve it.
    let verticalBudget = min(proposal.height ?? Int.max, context.availableHeight)
    guard
        let cached = cache.lookupMeasure(
            key: key,
            proposalWidthWasSpecified: proposal.width != nil,
            proposalHeight: proposal.height,
            availableHeight: context.availableHeight,
            verticalBudget: verticalBudget)
    else { return nil }
    if RenderCache.verifiesMeasureMemo {
        // The fresh size, not the served one: a debugging aid the layout
        // shows, as the render verifier draws its fresh render. Observing
        // nothing past the check (see `verifyServe`).
        let checkMark = cache.leases.beginDetachedComputation()
        let fresh = measureChildUncached(view, proposal: proposal, context: context)
        _ = cache.leases.endComputation(checkMark)
        if fresh != cached {
            cache.noteMeasureMemoMismatch(
                viewType: String(describing: V.self), served: cached, fresh: fresh,
                proposal: proposal, availableWidth: context.availableWidth,
                availableHeight: context.availableHeight,
                identity: context.identity.path)
        }
        return fresh
    }
    return cached
}

/// The identity half of a ``RenderCache/MeasureKey``: the identity's structural
/// hash, with ``RenderContext/measureGeneration`` folded in when a container has
/// set one.
///
/// Folded here rather than carried as its own key field because the key is
/// probed around two thousand times a frame and copied on every probe: an eighth
/// field grew it by a word and cost **+2.1% on the `anyview` stress scenario**,
/// for a value that is 0 for every view in almost every pass. This way the
/// common path is one integer compare.
/// Branchless, and deliberately: generation 0 multiplies to zero and the xor is
/// the identity, so the common path is one multiply and one xor with no
/// prediction to get wrong. A `guard generation != 0` here measured +1.5% on the
/// `modifiers` stress scenario, which is the shape with the most `measureChild`
/// calls per row.
@inline(__always)
private func measureIdentityHash(_ context: RenderContext) -> Int {
    measureIdentityHash(context.identity, generation: context.measureGeneration)
}

/// `measureChild`'s key hash for `identity` measured under `generation` — also
/// what `RenderCache.forgetSizes(of:measureGeneration:)` matches a per-pass
/// entry by, so the two cannot disagree about where an entry lives.
@inline(__always)
func measureIdentityHash(_ identity: ViewIdentity, generation: UInt8) -> Int {
    let structural = UInt64(bitPattern: Int64(identity.structuralHash))
    // The golden-ratio odd constant: each of the 255 non-zero generations gets a
    // distinct, well-spread mask, and generation 0 gets none at all.
    let folded = UInt64(generation) &* 0x9E37_79B9_7F4A_7C15
    return Int(truncatingIfNeeded: structural ^ folded)
}

/// ``measureChild`` without the per-pass memo — the measurement itself.
@MainActor
private func measureChildUncached<V: View>(
    _ view: V, proposal: ProposedViewSize, context: RenderContext
) -> ViewSize {
    // Measure what will be DRAWN: an `Animatable` view mid-animation is a
    // different size from the one the tree describes, and a measure that used
    // the target would lay out for a frame that is not on screen yet. Here
    // rather than in `measureChild` so it falls INSIDE that memo's
    // cache-unsafe window — an animating subtree must be measured every frame,
    // not remembered. Reads the store without writing it.
    //
    // Branched, not folded, for the reason `renderToBuffer` gives: rebinding
    // `view` unconditionally copies the struct on every measured child, and
    // deep nesting measures the tail once per enclosing level.
    if V._isAnimatable { return measureAnimating(view, proposal: proposal, context: context) }
    return measureResolved(view, proposal: proposal, context: context)
}

/// ``measureChildUncached(_:proposal:context:)`` for an `Animatable` view, out
/// of line for the reason `renderAnimating` is: its `V?` was an `Optional<V>`
/// metadata lookup at the unspecialised caller's entry, paid by every measured
/// view.
@MainActor
@inline(never)
private func measureAnimating<V: View>(
    _ view: V, proposal: ProposedViewSize, context: RenderContext
) -> ViewSize {
    if let animated = resolvingAnimation(view, context: context, isMeasuring: true) {
        return measureResolved(animated, proposal: proposal, context: context)
    }
    return measureResolved(view, proposal: proposal, context: context)
}

/// ``measureChildUncached(_:proposal:context:)`` once the animation
/// substitution is settled.
@MainActor
private func measureResolved<V: View>(
    _ view: V, proposal: ProposedViewSize, context: RenderContext
) -> ViewSize {
    #if DEBUG
    context.renderCache?.witnessWalk(V.self, context: context, isMeasuring: true)
    #endif
    // Use Layoutable if available (mark as measuring to suppress side-effects).
    //
    // Spacer is handled here too: it conforms to `Layoutable` and its
    // `sizeThatFits` returns the same fully-flexible size a dedicated
    // `SpacerProtocol` branch would build by hand — so checking `as?
    // SpacerProtocol` first only added a redundant runtime conformance cast to
    // EVERY measured child (Spacer is the sole conformer and is `Layoutable`).
    // `SpacerProtocol` is still used by the stacks for fill distribution.
    // The common path, and the one deep nesting recurses through. When the
    // parent is already measuring, the context is unchanged — skip the copy
    // that only flips `isMeasuring` (a no-op then), so a deep chain doesn't
    // re-copy the context at every level.
    if context.isMeasuring {
        if let size = V._measureSelf(view, proposal: proposal, context: context) {
            return size
        }
    } else {
        var measureContext = context
        measureContext.isMeasuring = true
        if let size = V._measureSelf(view, proposal: proposal, context: measureContext) {
            return size
        }
    }

    // For composite views (Body != Never, NOT Renderable), descend into the
    // body — extracted into a separate, non-inlined function so materialising
    // `body` (a stack local as large as `V.Body`) stays OUT of this frame. The
    // common `Layoutable` path above then recurses with a smaller frame, which
    // matters under deep nesting where every level adds one.
    //
    // Skip Renderable views: their rendering logic (including environment
    // injection) lives in renderToBuffer, not in body. They fall through
    // to the single-render fallback below.
    if !(view is Renderable), V.Body.self != Never.self {
        if let comparison = context.plainMemoComparison(of: V.self) {
            return measurePlainMemoized(view, comparison: comparison, proposal: proposal, context: context) {
                measureCompositeBody($0, proposal: proposal, context: $1)
            }
        }
        return measureCompositeBody(view, proposal: proposal, context: context)
    }

    // Fallback: a `Renderable` view with no `Layoutable` conformance. Measure by
    // a SINGLE render, reported fixed.
    //
    // This used to render the view *twice* — once at the proposal, then again at
    // `naturalWidth + 8` to probe whether the view grows (and so is width-
    // flexible). That probe is now retired: every view whose measure depends on
    // width-flexibility (the stacks, frames, containers, controls, the
    // behavioural decorators, AnyView, …) conforms to `Layoutable` and is handled
    // above, where its `sizeThatFits` reports flexibility precisely. The probe was
    // also imprecise — it called any view that *reflows* wider (a wrapping `Text`)
    // "flexible", contradicting the `ViewSize` flexibility contract.
    //
    // What reaches here now is the fixed-size Renderable long tail: structural
    // wrappers that vertically stack (`TupleView`, `ViewArray`), and leaf cores
    // rendered within already-`Layoutable` parents or directly by the render loop
    // (the status bar, table rows, list content, the alert button row, …). For
    // these a single render is size-exact; they don't fill, so reporting fixed is
    // correct. A NEW Renderable view that genuinely fills its width must conform
    // to `Layoutable` to advertise that — the equivalence harness
    // (`MeasureRenderEquivalenceTests`) is the guard that catches one that doesn't.
    return measureFixedByRendering(view, proposal: proposal, context: context)
}

/// Measures a composite view (`Body != Never`, not `Renderable`) by descending
/// into its body to find an inner `Layoutable`. This handles cases like
/// `TextField<Text>` whose body is `_TextFieldCore<Text>` which IS `Layoutable`.
///
/// Kept a **separate, non-inlined** function (called by ``measureChild``) so the
/// `body` stack local — as large as `V.Body` — does not inflate every
/// `measureChild` frame, only the frames that actually descend into a composite.
/// Under deep nesting, where each level contributes a frame, keeping the common
/// path's frame small is what buys the extra depth.
///
/// Descends under the SAME child identity `renderToBuffer` uses (it appends the
/// body type via `withChildIdentity`). Measuring under the parent identity
/// instead made the measure pass hydrate a composite view's `@State` from a
/// different slot than the render pass, so a state-dependent view could measure
/// a different size than it rendered. Hydration still keys off `context` (the
/// parent), exactly as render does; only the recursion descends with the child
/// identity.
///
/// The body is observed, at the view's own identity as a render observes it,
/// when its type is known to read an `@Observable`
/// (``RenderCache/readingTypes``). Unobserved, a result kept from this measure
/// — a hugging `List`'s width, a `ViewThatFits`'s choice drawn into an
/// `.equatable()` view's buffer, a size in the cross-frame table — went on
/// being served after a write to something only the measure read, and was
/// right only while some draw of the same reader happened to watch the same
/// reads. A type not known to read is measured as it always was: the
/// tracking's thread-local swap stays off the measure path of every body that
/// never reads, which is almost all of them, and a type that reads only while
/// measured and is never drawn is never learned.
@inline(never)
@MainActor
private func measureCompositeBody<V: View>(
    _ view: V, proposal: ProposedViewSize, context: RenderContext
) -> ViewSize {
    let childContext = context.withChildIdentity(type: V.Body.self)
    // The properties prepared exactly as the render path prepares them:
    // `@Environment` resolved into its boxes, `@State` bound. Resolving used
    // to be a `StateRegistration.withHydration` task local instead, which was
    // both slower and *wrong* here: hydration publishes an environment for
    // the fallback to find but never fills the boxes, so a measure-time
    // `@Environment` read that happened to consult its box got the default. A
    // view branching on `\.terminalWidth` would measure the subtree it would
    // have rendered at 80 columns, whatever the terminal actually was.
    let plan = propertyPlan(for: V.self)
    // What the body's walk hands the `@Environment`s inside a class property
    // lasts while the body's content is measured, and is put back after, as
    // the render path puts it back (`StateStorage.restoreEnvironments(to:)`).
    let restoreDepth = context.stateStorage?.environmentRestoreDepth ?? 0
    defer { context.stateStorage?.restoreEnvironments(to: restoreDepth) }
    // Kept from the last frame above a live timeline (`FrameBodyKeep`). Asked
    // only where something is kept here, and out of line, as the draw's is
    // (`renderCompositeWhileTimelinesLive`): its `V.Body?` is generic metadata
    // asked of the runtime.
    if let cache = context.renderCache, cache.plainMemo.frameBodies.holds(context.identity, isMeasuring: true),
        let size = measureFrameKeptBody(view, proposal: proposal, context: context, childContext: childContext)
    {
        return size
    }
    // Evaluated once a walk and kept (`BodyKeep`), and so always observed, since
    // the draw that takes it evaluates nothing to be observed under.
    if let cache = context.renderCache,
        cache.bodyKeep.keeps(V.self, unservable: context.environment.hasUncomparableEnvironmentValue),
        cache.bodyKeep.mayKeep(view, plan: plan)
    {
        return measureWithBodyKeep(
            view, plan: plan, proposal: proposal, context: context, childContext: childContext, cache: cache)
    }
    // As the render path evaluates it, `update()` inside the scope where there
    // is one: see `evaluateCompositeBody`.
    guard let cache = context.renderCache, cache.readingTypes.contains(V.self) else {
        let started = context.renderCache?.bodyKeep.startTiming()
        let body = plan.map { preparedBody(of: view, plan: $0, context: context, isMeasuring: true) } ?? view.body
        context.renderCache?.bodyKeep.noteEvaluation(of: V.self, since: started)
        BodyChangeReport.noteBodyEvaluated(view, context: context)
        return measureChild(body, proposal: proposal, context: childContext)
    }
    let sentinel = cache.leases.isActive ? cache.leases.sentinel(at: context.identity) : nil
    let started = cache.bodyKeep.startTiming()
    let body = withObservationTracking(
        {
            sentinel?.touch()
            guard let plan else { return view.body }
            return preparedBody(of: view, plan: plan, context: context, isMeasuring: true)
        },
        onChange: observedChange(of: context, kind: .bodyMeasure, reader: V.self, sentinel: sentinel))
    cache.bodyKeep.noteEvaluation(of: V.self, since: started)
    BodyChangeReport.noteBodyEvaluated(view, context: context)
    return measureChild(body, proposal: proposal, context: childContext)
}

/// Evaluates or reuses a body kept for this pass (`BodyKeep`), and across
/// frames (`FrameBodyKeep`) when a live timeline was drawn below. Out of line
/// so unkept composites in `measureCompositeBody` never allocate stack slots
/// for `(V.Body, V)`.
@inline(never)
@MainActor
private func measureWithBodyKeep<V: View>(
    _ view: V, plan: SlotPlan?, proposal: ProposedViewSize, context: RenderContext,
    childContext: RenderContext, cache: RenderCache
) -> ViewSize {
    if let taken = cache.bodyKeep.take(view, context: context, cache: cache) {
        if let plan {
            var prepared = taken.preparedView
            prepareProperties(
                of: &prepared, plan: plan, identity: context.identity, storage: context.stateStorage,
                environment: context.environment, isMeasuring: true)
        }
        return measureChild(taken.body, proposal: proposal, context: childContext)
    }
    let mark = cache.leases.beginComputation()
    // A live timeline was drawn below this view last frame, and its body
    // was not kept across frames (`FrameBodyKeep`): what is evaluated
    // here is kept there, not for this pass alone. The draw would take
    // this pass's keep, and so never reach its own keep across frames,
    // and the body ran at every entry of the timeline (VIEWR-3).
    let framesWant = cache.plainMemo.frameBodies.wantsMeasured(context.identity)
    let unsafeBefore = framesWant ? context.environment.volatileReadTracker?.cacheUnsafeCount ?? 0 : 0
    let sentinel = cache.scopeSentinel(forReader: V.self, at: context.identity)
    let (body, preparedView) = withObservationTracking(
        {
            sentinel?.touch()
            guard let plan else { return (view.body, view) }
            return preparedBodyWithView(of: view, plan: plan, context: context, isMeasuring: true)
        },
        onChange: observedChange(of: context, kind: .bodyMeasure, reader: V.self, sentinel: sentinel))
    let lease = cache.leases.endComputation(mark)
    BodyChangeReport.noteBodyEvaluated(view, context: context)
    let keptAcrossFrames =
        framesWant
        && keepMeasuredFrameBody(
            body, of: view, preparedView: preparedView, lease: lease, unsafeBefore: unsafeBefore, context: context)
    if !keptAcrossFrames {
        cache.bodyKeep.keep(
            body, of: view, preparedView: preparedView, lease: lease, context: context, cache: cache)
    }
    return measureChild(body, proposal: proposal, context: childContext)
}

/// Measures a fixed-size view by rendering it ONCE in measuring mode and
/// reporting the result as a fixed size.
///
/// This is the measure used by a `Layoutable` view that never grows to fill — a
/// `Button`, `Toggle`, `Stepper`, a `Menu`, and the like — whose width can't be
/// derived structurally (it's assembled procedurally in `renderToBuffer`). It is
/// also exactly what `measureChild`'s fallback now does for the Renderable long
/// tail that isn't `Layoutable`: render once, report fixed. (Historically that
/// fallback rendered *twice* — a second render at `naturalWidth + 8` to probe
/// width-flexibility — but that probe was retired once the flexible views became
/// `Layoutable`; see `measureChild`.)
///
/// The single render goes through the same clamped `renderToBuffer(_:context:)`
/// the real layout pass uses, and sets `isMeasuring` / `hasExplicitWidth` so the
/// view reports its natural (minimum) size — identical to what render produces.
/// A view that needs to advertise width/height *flexibility* must not use this
/// alone (it always reports fixed): see how `_ToggleCore` combines it with a
/// structural label probe.
///
/// - Parameters:
///   - view: The fixed-size view.
///   - proposal: The proposed size from the parent.
///   - context: The rendering context.
/// - Returns: The view's size, always reported as fixed.
@MainActor
package func measureFixedByRendering<V: View>(_ view: V, proposal: ProposedViewSize, context: RenderContext) -> ViewSize {
    let buffer = renderToBuffer(view, context: fixedMeasureContext(proposal: proposal, context: context))
    return ViewSize.fixed(buffer.width, buffer.height)
}

/// The context ``measureFixedByRendering(_:proposal:context:)`` draws in:
/// measuring, with no explicit width, and the proposal, where there is one, as
/// the space.
///
/// For a view that draws to measure and then asks a second question of what
/// it drew, which has to be asked under the same context for the two answers
/// to be about one drawing.
@MainActor
package func fixedMeasureContext(proposal: ProposedViewSize, context: RenderContext) -> RenderContext {
    var measureContext = context
    measureContext.isMeasuring = true
    // Clear hasExplicitWidth so the view reports its natural (minimum) size
    // rather than expanding to fill the full available width.
    measureContext.hasExplicitWidth = false
    if let width = proposal.width {
        measureContext.availableWidth = width
    }
    if let height = proposal.height {
        measureContext.availableHeight = height
    }
    return measureContext
}

/// Renders a child view with a specific size allocation.
///
/// - Parameters:
///   - view: The child view.
///   - width: The allocated width.
///   - height: The allocated height.
///   - context: The rendering context.
/// - Returns: The rendered buffer.
@MainActor
package func renderChild<V: View>(_ view: V, width: Int, height: Int, context: RenderContext) -> FrameBuffer {
    var renderContext = context
    renderContext.availableWidth = width
    renderContext.availableHeight = height
    // Safety net: a child must never exceed the space allocated to it,
    // otherwise it would overwrite a sibling or overflow the stack.
    return renderToBuffer(view, context: renderContext).clamped(toWidth: width, height: height)
}

// MARK: - Child Info Resolution

/// Resolves child infos from a view's content.
///
/// If the content conforms to `ChildInfoProvider` (e.g. TupleViews),
/// it returns individual child infos. Otherwise it returns the content
/// as a single-element array.
///
/// - Parameters:
///   - content: The content view.
///   - context: The rendering context.
/// - Returns: An array of `ChildInfo`.
@MainActor
package func resolveChildInfos<V: View>(from content: V, context: RenderContext) -> [ChildInfo] {
    if let provider = content as? ChildInfoProvider {
        return provider.childInfos(context: context)
    }
    return [makeChildInfo(for: content, context: context)]
}

// MARK: - Two-Pass Layout Resolution

/// Resolves child views from a view's content for two-pass layout.
///
/// If the content conforms to `ChildViewProvider` (e.g. TupleViews),
/// it returns individual child views. Otherwise it wraps the content
/// in a single-element array.
///
/// - Parameters:
///   - content: The content view.
///   - context: The rendering context.
/// - Returns: An array of `ChildView`.
@MainActor
package func resolveChildViews<V: View>(from content: V, context: RenderContext) -> [ChildView] {
    guard let provider = content as? ChildViewProvider, !provider.staysWhole(in: context) else {
        // A view of the app's own whose body is several views is those views,
        // at the identity it would have drawn at — the container's own, as a
        // container's whole content (`compositeMembers(of:context:)`).
        if V._handsOverChildren, let members = compositeMembers(of: content, context: context) {
            return members
        }
        return [ChildView(content)]
    }
    return resolveChildViews(from: content, as: provider, context: context)
}

// SwiftUI's fresh start: lane MODALS's probe.
/// Records which arm of the `if`/`else` at `context.identity` a container
/// taking it apart is drawing — `label`, its `ChildViewProvider/identityBranchLabel`
/// — and, where that flipped since it was last drawn, drops the arm it left,
/// the arm's own identity included: what `ConditionalView.renderToBuffer`
/// does, which a stack or a list taking the conditional apart never calls.
///
/// The prune at the pass's end took the arm left wherever nothing retains it;
/// under a container that keeps its subtree's — a lazy stack, a `List`, a
/// `Table` — its views came back with their `@State`, where SwiftUI's start
/// afresh. Not on a measure, and not inside
/// `keepsStateWhileHidden()`, as for a conditional drawn whole. One access to
/// the conditional's record a render, as that path pays.
@MainActor
package func noteConditionalArm(_ label: String, in context: RenderContext) {
    guard let storage = context.stateStorage else { return }
    // An arm left earlier in this walk loses its state before it draws again,
    // as for a conditional drawn whole.
    if storage.hasLeftBranches { storage.settleLeftBranch(beforeDrawing: context.identity.branch(label)) }
    guard !context.isMeasuring else { return }
    // The labels `identityBranchLabel` and `ConditionalView.renderToBuffer` use.
    let isTrueBranch = label == "true"
    guard storage.recordConditionalBranch(context.identity, isTrueBranch: isTrueBranch) else { return }
    let left = context.identity.branch(isTrueBranch ? "false" : "true")
    if context.environment.keepsHiddenState { storage.noteHiddenBranch(left) } else { storage.dropLeftBranch(left) }
}

/// ``resolveChildViews(from:context:)`` for content the caller has already
/// cast: `provider` is `content`, as a `ChildViewProvider`.
///
/// For a caller that needed the cast for a decision of its own first, so the
/// conformance is looked up once rather than twice — an optional deciding
/// whether its present view flattens at all is one, on every walk.
///
/// - Parameters:
///   - content: The content view.
///   - provider: `content`, as a provider.
///   - context: The rendering context.
/// - Returns: An array of `ChildView`.
@MainActor
package func resolveChildViews<V: View>(
    from content: V, as provider: ChildViewProvider, context: RenderContext
) -> [ChildView] {
    // An `if`/`else` handed over WHOLE: a container's only content, which
    // `buildBlock` passes through bare, so no tuple splice ran to apply the
    // branch step (`ChildViewProvider/identityBranchLabel`). Without it both
    // branches resolved against the container's context — and a branch that
    // is one plain view came back transparent, rendering at the container's
    // own identity whichever branch it was: `VStack { if a { Row("1") } else
    // { Row("2") } }` handed the second row the first one's `@State`.
    //
    // Written INTO each child, not merely used to build them: a `ChildView`
    // does not remember the context it was built in, it derives its identity
    // from the context the container later measures and renders it in, which
    // is the container's. Keyed `ForEach` rows take the step as well, unlike
    // in the tuple splice, which leaves keyed rows unstepped for speed — here
    // there is no sibling slot to namespace them by, and without the step two
    // branches looping over the same ids alias exactly as plain views do. They
    // are marked as holding it, too (`ChildView.resolvingIdentity(inBranch:)`):
    // when this conditional is a `Group`'s or an `if`'s whole content, a tuple
    // splice further out must keep the step rather than flatten it away.
    // Ahead of the memo and never through it: its key knows nothing of
    // branches, and no conditional opts into memoising.
    if let branch = provider.identityBranchLabel {
        noteConditionalArm(branch, in: context)
        let branchContext = context.withBranchIdentity(branch)
        let branchIdentity = branchContext.identity
        return provider.childViews(context: branchContext).map {
            $0.resolvingIdentity(inBranch: branchIdentity)
        }
    }
    // Once per PASS, not once per walk. A stack resolves its children in
    // `sizeThatFits` and again in `renderToBuffer`, and a stack inside a
    // `ScrollView` is measured for the enclosing stack's natural-size ask,
    // for each scrollbar probe, and for the render's own layout — five
    // resolutions of the same content value in one frame, each building a
    // `_MemoizedRow` per element: 26% of a `fanout` frame. Keyed the way the
    // measure memo is (identity, type, the content's value hash), and scratch
    // for the pass like it, so a content value that changed is resolved
    // afresh and nothing outlives the walk that could have made it stale.
    // A content value that cannot be hashed (see `measureKey`) is resolved as
    // content not worth memoising is: afresh, and kept nowhere.
    guard provider.childViewsAreWorthMemoising, let cache = context.renderCache else {
        return provider.childViews(context: context)
    }
    guard let valueHash = viewValueHash(content, plans: cache.valueHashPlans) else {
        cache.noteChildViewsMemoBypass()
        return provider.childViews(context: context)
    }
    // A walk that keeps sections whole resolves the same content differently
    // (`RenderContext.sectionWholeness`): a `List` and the stack drawing one
    // of its rows can resolve one content value at one identity in a pass.
    let identityHash: Int
    switch context.sectionWholeness {
    case .apart: identityHash = context.identity.structuralHash
    case .loopRows: identityHash = context.identity.structuralHash ^ RenderCache.ChildViewsKey.loopedSectionsWholeSalt
    case .pinned: identityHash = context.identity.structuralHash ^ RenderCache.ChildViewsKey.pinnedSectionsWholeSalt
    case .all: identityHash = context.identity.structuralHash ^ RenderCache.ChildViewsKey.sectionsWholeSalt
    }
    let key = RenderCache.ChildViewsKey(
        identityHash: identityHash, viewType: ObjectIdentifier(V.self), valueHash: valueHash)
    if let remembered = cache.lookupChildViews(key: key) { return remembered }
    // Identities resolved once here, for the same reason the array is: every
    // later use of this entry is under `context.identity` (it is in the key).
    let children = provider.childViews(context: context).map {
        $0.resolvingIdentity(under: context.identity)
    }
    cache.storeChildViews(key: key, children: children, resolvedFrom: content)
    return children
}
