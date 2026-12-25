//  🖥️ TUI — A Terminal UI framework for Swift
//  ChildInfo.swift
//
//  Created by LAYERED.work
//  License: MIT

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
