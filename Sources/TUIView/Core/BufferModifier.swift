//  🖥️ TUI — A Terminal UI framework for Swift
//  BufferModifier.swift
//
//  Created by LAYERED.work
//  License: MIT

import TUICore

/// A modifier that transforms a view's rendered output.
///
/// `BufferModifier` works on the `FrameBuffer` level: it takes a rendered
/// buffer and returns a transformed buffer. This allows modifiers like
/// `.padding()` and `.frame()` to manipulate layout after rendering.
///
/// # Example
///
/// ```swift
/// struct MyModifier: BufferModifier {
///     func modify(buffer: FrameBuffer, context: RenderContext) -> FrameBuffer {
///         // transform the buffer
///         return buffer
///     }
/// }
/// ```
@MainActor
public protocol BufferModifier {
    /// Transforms a rendered buffer.
    ///
    /// - Parameters:
    ///   - buffer: The rendered content of the wrapped view.
    ///   - context: The rendering context.
    /// - Returns: The modified buffer.
    func modify(buffer: FrameBuffer, context: RenderContext) -> FrameBuffer

    /// Transforms a rendered buffer, told which ``ModifiedView`` type encloses
    /// this modifier.
    ///
    /// Implement this INSTEAD of ``modify(buffer:context:)`` only when the
    /// modifier keys per-view state — an animation store entry, say — because
    /// `owner` is the discriminator such a key needs and the modifier's own
    /// type cannot supply it: `BackgroundModifier<Color>` is the same type
    /// whether it is the inner or the outer `.background` around one view,
    /// whereas `ModifiedView<Content, Modifier>` is generic over its content
    /// and so differs. Exactly why ``_animated(_:owner:context:isMeasuring:)``
    /// takes an owner too, and a witness rather than an existential cast for
    /// the same reason.
    ///
    /// The default ignores `owner` and calls ``modify(buffer:context:)``, which
    /// is the method to write for everything else.
    ///
    /// - Parameters:
    ///   - buffer: The rendered content of the wrapped view.
    ///   - context: The rendering context.
    ///   - owner: The enclosing ``ModifiedView``'s own type.
    /// - Returns: The modified buffer.
    func _modify(buffer: FrameBuffer, context: RenderContext, owner: Any.Type) -> FrameBuffer

    /// Static witness: whether this modifier type nominates something
    /// continuous about itself — that is, whether it conforms to ``Animatable``.
    ///
    /// The same shape and the same measured reason as ``View/_isAnimatable``,
    /// and it exists separately because a *conditional* conformance cannot
    /// supply that witness: `ModifiedView` is `Animatable` only when its
    /// modifier is, so Swift picks the unconstrained default for it and the
    /// answer would always be `false`. `ModifiedView` forwards to this instead,
    /// which stays a constant the specialiser can fold.
    ///
    /// Not to be implemented by hand: conform to ``Animatable`` instead.
    static var _isAnimatable: Bool { get }

    /// Static witness: whether an explicit alignment guide inside this
    /// modifier's content is still a guide of the modified view.
    ///
    /// `true` only for a modifier that lays its content out at an offset a
    /// guide can be translated by — padding, which is measured to pass a guide
    /// through in SwiftUI. Every other modifier answers `false`, and a guide
    /// inside it stops there: a guide is a position in its view's own
    /// dimensions, and reporting it through a modifier that moves or resizes
    /// the content without translating it would report a position from the
    /// wrong coordinate space. A conforming modifier's `ModifiedView` answers
    /// the context-carrying guide query itself.
    static var _translatesAlignmentGuides: Bool { get }

    /// Static witness: whether this modifier lays its content out exactly
    /// where the modified view is laid out — its own size, origin and
    /// identity — rewriting only what its content drew (an `.id`, a
    /// background, a shadow), so a guide inside it is the modified view's,
    /// unmoved, as SwiftUI's is through every single-child modifier.
    ///
    /// `false` by default: a modifier of the app's own that draws cells
    /// beside its content moves the content off its origin, and a guide that
    /// passed it unmoved would report the wrong position. See
    /// ``SingleContentWrapper/_keepsContentGeometry``.
    static var _keepsContentGeometry: Bool { get }

    // Probe: Tools/SwiftUIProbes/Layout priority/priority.out.
    /// Static witness: whether this modifier lays its content out anew —
    /// changes the size it is offered or reports — so that a priority written
    /// inside it (``View/layoutPriority(_:)``) is not the modified view's.
    /// `false` by default, and the modifier's `ModifiedView` passes its
    /// content's priority on; `true` for padding. SwiftUI's own split,
    /// measured: a priority survives `.foregroundStyle`, `.font`, `.opacity`,
    /// `.background`, `.id` and `.tag`, and is lost under `.padding` and
    /// `.frame`.
    static var _changesLayout: Bool { get }

    /// Static witness: this modifier at the value the animation store says to
    /// draw it at, or `nil` when nothing is moving. See
    /// ``View/_animated(_:context:isMeasuring:)`` for why it is a witness
    /// rather than an existential cast.
    ///
    /// `owner` is passed in rather than taken as `Self` so the store key stays
    /// the `ModifiedView`'s own generic type — which distinguishes two of the
    /// same modifier nested around one view, where the modifier type alone
    /// would not.
    @MainActor
    static func _animated(
        _ modifier: Self, owner: Any.Type, context: RenderContext, isMeasuring: Bool
    ) -> Self?

    /// The explicit identity key this modifier binds to its content, or `nil`
    /// — the key `View.id(_:)` plants, and nothing else.
    ///
    /// Surfaced because that key is otherwise invisible from OUTSIDE the
    /// modified view: `.id(_:)` splices its step into the identity of the
    /// subtree BELOW it, so the tagged child keeps whatever identity its
    /// position gave it and a container looking for the tag has nowhere to
    /// read it. A scroll seek is the container that needs it —
    /// `ScrollViewProxy.scrollTo(_:anchor:)` addresses `.id(_:)` tags in
    /// SwiftUI's own `ScrollViewReader` example.
    ///
    /// A requirement on the MODIFIER, forwarded by ``ModifiedView``, for the
    /// reason ``BufferModifier/_isAnimatable`` is one: a *conditional*
    /// conformance cannot supply a witness for `ModifiedView`, so the answer
    /// has to come from the modifier itself.
    ///
    /// Not to be implemented by hand outside `View.id(_:)`.
    var _explicitIDKey: String? { get }

    /// The id value `View.id(_:)` bound, of which ``_explicitIDKey`` is the
    /// string — see `ExplicitIDProviding/explicitID`. Not to be implemented
    /// by hand outside `View.id(_:)`.
    var _explicitID: AnyHashable? { get }

    /// Adjusts the rendering context before the wrapped content is rendered.
    ///
    /// Override this method in modifiers that consume space (like padding)
    /// to reduce `availableWidth` or `availableHeight` so that flexible
    /// child views size themselves correctly.
    ///
    /// The default implementation returns the context unchanged.
    ///
    /// - Parameter context: The current rendering context.
    /// - Returns: The adjusted context for content rendering.
    func adjustContext(_ context: RenderContext) -> RenderContext

    /// The cells, per axis, that ``adjustContext(_:)`` offers the content
    /// past the modified view's own extent: a negative padding's, which lays
    /// its content out larger than the frame it reports and draws it past
    /// that frame. The measure takes them off the size it reports, and adds
    /// them to the proposal it hands the content.
    ///
    /// `(0, 0)` by default, a constant the specialiser folds: every other
    /// modifier offers its content at most what it was offered. Not to be
    /// implemented by hand outside padding.
    var _contentOverhang: (width: Int, height: Int) { get }

    /// The rows this modifier takes off its content's vertical budget, when
    /// that is ALL its measure does with the budget — or `nil`, the default,
    /// for a modifier that says nothing of it.
    ///
    /// Where it is a number, ``ModifiedView``'s measure passes on its content's
    /// ``ViewSize/isNaturalSize``: a content answer no budget shaped, under an
    /// inset that came off whole, is an answer no budget shaped either, and the
    /// per-pass measure memo may then serve it at another budget. `nil` costs
    /// only that: the modified view is measured again at each budget, which is
    /// always correct.
    ///
    /// A promise about ``adjustContext(_:)``: that it reads
    /// `context.availableHeight` (and the proposal's height) only to take this
    /// many rows off it, and reads nothing else that a budget decides. Not to
    /// be implemented by hand outside the framework.
    var _naturalHeightInset: Int? { get }
}

extension BufferModifier {
    /// Passes the context through unchanged.
    ///
    /// The default, and the right answer for any modifier that only rewrites
    /// the buffer its content produced. Override it when the modifier changes
    /// the space the content is being offered — padding and borders reduce
    /// `availableWidth`/`availableHeight` here so a flexible child fills the
    /// interior rather than the whole box and then overflows it.
    ///
    /// - Parameter context: The context this modifier was reached with.
    /// - Returns: The context its content should render under.
    public func adjustContext(_ context: RenderContext) -> RenderContext {
        context
    }

    /// A modifier that keys no per-view state has no use for its owner.
    @inlinable
    public func _modify(
        buffer: FrameBuffer, context: RenderContext, owner: Any.Type
    ) -> FrameBuffer {
        modify(buffer: buffer, context: context)
    }

    /// A modifier offers its content nothing past its own extent unless it is
    /// a negative padding.
    @inlinable
    public var _contentOverhang: (width: Int, height: Int) { (0, 0) }

    /// A modifier says nothing of what its measure does with the vertical
    /// budget unless it promises (``_naturalHeightInset``).
    @inlinable
    public var _naturalHeightInset: Int? { nil }

    /// A modifier binds no identity key unless it is `View.id(_:)`'s.
    @inlinable
    public var _explicitIDKey: String? { nil }

    /// Nor an id value.
    @inlinable
    public var _explicitID: AnyHashable? { nil }

    /// A modifier says nothing continuous about itself unless it is
    /// ``Animatable``.
    @inlinable
    public static var _isAnimatable: Bool { false }

    /// A guide inside a modifier's content stops at the modifier unless the
    /// modifier translates it.
    @inlinable
    public static var _translatesAlignmentGuides: Bool { false }

    /// A modifier is not taken to keep its content where it is unless it
    /// says so.
    @inlinable
    public static var _keepsContentGeometry: Bool { false }

    /// A modifier draws its content where it lays out, at the size it was
    /// given, unless it says otherwise.
    @inlinable
    public static var _changesLayout: Bool { false }

    /// A modifier with nothing continuous about it never needs substituting.
    @inlinable
    public static func _animated(
        _ modifier: Self, owner: Any.Type, context: RenderContext, isMeasuring: Bool
    ) -> Self? {
        nil
    }
}

extension BufferModifier where Self: Animatable {
    /// An ``Animatable`` modifier's data is substituted before its view
    /// renders, exactly as an animatable view's is.
    @inlinable
    public static var _isAnimatable: Bool { true }

    /// This modifier at the value the store says to draw it at.
    @MainActor
    public static func _animated(
        _ modifier: Self, owner: Any.Type, context: RenderContext, isMeasuring: Bool
    ) -> Self? {
        animatedValue(of: modifier, owner: owner, context: context, isMeasuring: isMeasuring)
    }
}
