//  🖥️ TUI — A Terminal UI framework for Swift
//  LayoutTypes.swift
//
//  Created by LAYERED.work
//  License: MIT

// MARK: - Layout Types

/// How much space a parent proposes to a child view.
///
/// SwiftUI's `ProposedViewSize`, in cells. The parent suggests dimensions,
/// and the child can accept, ignore, or partially use them.
///
/// - `nil` means "use your ideal size" (no constraint)
/// - A specific value means "try to fit in this space"
public struct ProposedViewSize: Equatable, Sendable {
    /// The proposed width in characters, or nil for ideal width.
    public var width: Int?

    /// The proposed height in lines, or nil for ideal height.
    public var height: Int?

    /// No constraints - view should use its ideal size.
    public static let unspecified = Self(width: nil, height: nil)

    /// A proposal of no space at all: the view's minimum size — mirrors
    /// SwiftUI's `ProposedViewSize.zero`.
    ///
    /// SwiftUI's `.infinity` has no counterpart: a cell count has no infinite
    /// value, and `Int.max` would overflow the arithmetic a layout does with it.
    public static let zero = Self(width: 0, height: 0)

    /// Creates a proposed size with specific dimensions.
    public init(width: Int?, height: Int?) {
        self.width = width
        self.height = height
    }

    // Not public. Could be public if the shorthand is missed.
    /// Creates a proposed size with fixed dimensions.
    package static func fixed(_ width: Int, _ height: Int) -> Self {
        Self(width: width, height: height)
    }

    /// The proposal as a size, with `size`'s width or height standing in
    /// for a dimension left unspecified — mirrors SwiftUI's
    /// `ProposedViewSize.replacingUnspecifiedDimensions(by:)`, the usual
    /// answer of a `Layout` that takes what it is offered.
    ///
    /// The default is SwiftUI's own 10 by 10, here in cells. The answer is a
    /// ``ViewSize`` rather than SwiftUI's `CGSize` because that is what a
    /// `Layout`'s `sizeThatFits` returns, so
    /// `return proposal.replacingUnspecifiedDimensions()` compiles as it does
    /// in SwiftUI; it is fixed on both axes, as a `CGSize` cannot flex.
    ///
    /// - Parameter size: The size whose dimensions replace unspecified ones.
    public func replacingUnspecifiedDimensions(by size: ViewSize = .fixed(10, 10)) -> ViewSize {
        .fixed(width ?? size.width, height ?? size.height)
    }

    /// Creates a proposal of `size` — mirrors SwiftUI's
    /// `ProposedViewSize(_ size: CGSize)`, for offering a subview the size
    /// another subview answered with.
    ///
    /// - Parameter size: The size to propose. Its flexibility is the answering
    ///   view's, and is no part of a proposal.
    public init(_ size: ViewSize) {
        self.init(width: size.width, height: size.height)
    }
}

// Measure/render equivalence invariant (for available extent `E`):
// - flexible axis ⟹ `rendered == E` (it fills) and `reported ≤ E` (a minimum);
// - fixed axis ⟹ `rendered == reported` (exact).
// For `Layoutable` views, `sizeThatFits` is the canonical source of this flag.
// `measureChild`'s fallback for `Renderable`-only views reports fixed (a single
// render); the old "+8" render probe was retired because it over-reported
// wrapping content as flexible.
/// The size a view needs, in terminal cells, and whether it can flex.
///
/// Views and custom `Layout` implementations return `ViewSize` from
/// `sizeThatFits` to communicate their space requirements.
///
/// ## Flexibility Contract
///
/// - **Flexible axis**: when offered more space than the view's ideal along
///   that axis, the view's rendered output fills the offered extent, and the
///   reported `width` or `height` is a **minimum** (for example, `Spacer`,
///   `.frame(maxWidth: .infinity)`, or `List`).
/// - **Fixed axis**: the view renders at a specific size and does not grow
///   past its ideal when offered more; the reported `width` or `height` is
///   **exact**.
///
/// - Important: Wrapping `Text` is **fixed**, not flexible. It reflows to fit
///   within narrower proposals up to its single-line width, but never expands
///   past its ideal width to fill unbounded space.
///
/// - Important: Views such as `ViewThatFits` choose different candidates at
///   different available widths, so their reported size depends on the
///   proposed width even though each candidate honours the contract at that
///   width.
///
/// Two sizes are equal when they describe the same box with the same
/// flexibility; `isNaturalSize` and `isAsTallAtAnyWidth` are not compared.
public struct ViewSize: Equatable, Sendable {
    /// The width this view needs — a *minimum* when ``isWidthFlexible``, else exact.
    public var width: Int

    /// The height this view needs — a *minimum* when ``isHeightFlexible``, else exact.
    public var height: Int

    /// Whether this view fills extra horizontal space past its ideal (see the
    /// flexibility contract on ``ViewSize``). `true` ⟹ ``width`` is a minimum.
    public var isWidthFlexible: Bool

    /// Whether this view fills extra vertical space past its ideal (see the
    /// flexibility contract on ``ViewSize``). `true` ⟹ ``height`` is a minimum.
    public var isHeightFlexible: Bool

    /// Whether this is the size the view *chose*, rather than one a budget
    /// imposed on it — the claim the per-pass measure memo needs to answer one
    /// query from another's measurement.
    ///
    /// A `sizeThatFits` may set this only when all three hold for the call that
    /// produced it, with the view value, its identity, the environment and
    /// `context.availableWidth` held fixed:
    ///
    /// 1. the answer is a function of `proposal.width ?? context.availableWidth`
    ///    — the same for a width that arrived as a proposal and one inherited
    ///    from the available extent (the value-preserving `??` idiom, not a
    ///    branch on `proposal.width == nil`);
    /// 2. no part of it read the vertical budget (`proposal.height`,
    ///    `context.availableHeight`, `context.hasExplicitHeight`), *except* a
    ///    top-level `min(natural, budget)` clamp that did not bite — a view that
    ///    clamps must test that at runtime and clear this when it did;
    /// 3. every child measurement it consumed reported this too. The flag is a
    ///    property of the *answer*, not of the type: the same view sets it under
    ///    one budget and clears it under another.
    ///
    /// The memo may then serve this size for any later query at the same
    /// identity, value, type, available width and effective width whose vertical
    /// budget is at least ``height`` — the one budget at which a clamp that did
    /// not bite here could not bite there either. Set inside the package only;
    /// a `Layout` written outside it reports `false` and is always re-measured,
    /// which is correct, just not saved.
    package private(set) var isNaturalSize: Bool = false

    /// Whether the view is as tall at any width it is given: a slider, a text
    /// field on one line. A row need not measure one again at the width its
    /// neighbours leave it.
    ///
    /// Only ever a saving: `false` says nothing, and a wrapper that makes a
    /// size of its own from its content's leaves it `false`.
    package private(set) var isAsTallAtAnyWidth: Bool = false

    /// Creates a view size with explicit flexibility flags.
    public init(width: Int, height: Int, isWidthFlexible: Bool = false, isHeightFlexible: Bool = false) {
        self.width = width
        self.height = height
        self.isWidthFlexible = isWidthFlexible
        self.isHeightFlexible = isHeightFlexible
    }

    /// This size, claiming (or disclaiming) ``isNaturalSize``.
    ///
    /// Written as a returned copy rather than a settable property so the claim
    /// is made where the size is returned, next to the reasoning that earns it.
    package func declaringNaturalSize(_ isNatural: Bool = true) -> Self {
        var copy = self
        copy.isNaturalSize = isNatural
        return copy
    }

    /// This size, claiming ``isAsTallAtAnyWidth``.
    package func declaringAsTallAtAnyWidth() -> Self {
        var copy = self
        copy.isAsTallAtAnyWidth = true
        return copy
    }

    // Not `==`: an explicit `==` is one more overload in every `a == b` an importer type-checks (Q-API-1, 2026-12-13).
    /// Two sizes are equal when they describe the same box with the same
    /// flexibility. ``isNaturalSize`` and ``isAsTallAtAnyWidth`` are
    /// deliberately *not* compared: they record what is known of the
    /// measurement, not what it says, and two measurements that agree on the
    /// box agree — whatever budget each ran under.
    @inlinable
    @_implements(Equatable, ==(_:_:))
    public static func _isEqual(_ lhs: Self, _ rhs: Self) -> Bool {
        lhs.width == rhs.width && lhs.height == rhs.height
            && lhs.isWidthFlexible == rhs.isWidthFlexible
            && lhs.isHeightFlexible == rhs.isHeightFlexible
    }

    /// No size at all, fixed on both axes: what a layout with nothing to arrange
    /// answers.
    public static let zero = Self(width: 0, height: 0)

    /// Creates a fixed-size view that doesn't expand.
    public static func fixed(_ width: Int, _ height: Int) -> Self {
        Self(width: width, height: height, isWidthFlexible: false, isHeightFlexible: false)
    }

    /// Creates a flexible view that expands to fill available space.
    public static func flexible(minWidth: Int = 0, minHeight: Int = 0) -> Self {
        Self(width: minWidth, height: minHeight, isWidthFlexible: true, isHeightFlexible: true)
    }

    /// Creates a view that is flexible only horizontally.
    public static func flexibleWidth(minWidth: Int = 0, height: Int) -> Self {
        Self(width: minWidth, height: height, isWidthFlexible: true, isHeightFlexible: false)
    }

    /// Creates a view that is flexible only vertically.
    public static func flexibleHeight(width: Int, minHeight: Int = 0) -> Self {
        Self(width: width, height: minHeight, isWidthFlexible: false, isHeightFlexible: true)
    }
}
