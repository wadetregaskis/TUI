//  🖥️ TUI — A Terminal UI framework for Swift
//  UserResizable.swift
//
//  Created by Wade Tregaskis
//  License: MIT

// MARK: - Axes

/// Which directions a view may be resized in by the person using the app.
public struct ResizableAxes: OptionSet, Sendable, Equatable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    /// Width, dragged from the view's right edge.
    public static let horizontal = Self(rawValue: 1 << 0)

    /// Height, dragged from the view's bottom edge.
    public static let vertical = Self(rawValue: 1 << 1)

    /// Both.
    public static let all: Self = [.horizontal, .vertical]
}

// MARK: - Bounds

// Not public. Could be public if a modifier or a custom resizable view needs to take bounds as a value.
/// How large a user may make a view on one axis.
///
/// Built from any Swift range over `Int`, which is what makes "no maximum" and
/// "no minimum" spellable without an extra vocabulary: `20...80` is both ends,
/// `20...` is a floor with no ceiling, `...80` a ceiling with no floor.
package struct ResizeBounds: Sendable, Equatable {
    /// The smallest the view may be. Never below 1 — a zero-cell view cannot be
    /// grabbed to make it larger again, which would be a one-way door.
    package let minimum: Int

    /// The largest the view may be, or `nil` for no limit beyond what the
    /// layout offers.
    package let maximum: Int?

    /// Anything from one cell up.
    package static let unbounded = Self(minimum: 1, maximum: nil)

    init(minimum: Int, maximum: Int?) {
        let floor = max(1, minimum)
        self.minimum = floor
        // A maximum below the minimum is a caller's mistake, not a range to
        // honour; the minimum wins, because a view too small to grab is the
        // worse failure.
        self.maximum = maximum.map { max(floor, $0) }
    }

    /// Reads a range's ends, whichever kind of range it is.
    ///
    /// `relative(to:)` is the standard library's own way of asking a partial
    /// range for concrete bounds, so `20...`, `...80`, `20...80` and `20..<81`
    /// all arrive here already normalised — no per-range-type overloads, and no
    /// sentinel values invented to mean "open".
    package init<R: RangeExpression>(_ range: R) where R.Bound == Int {
        let concrete = range.relative(to: 0..<Int.max)
        self.init(
            minimum: concrete.lowerBound,
            // A half-open range's upper bound is exclusive, and an open-ended
            // one lands on `Int.max` — which is not a maximum, it is the
            // absence of one.
            maximum: concrete.upperBound == Int.max ? nil : concrete.upperBound - 1
        )
    }

    /// Whether these bounds leave nothing to move: one size, and it is both
    /// ends. Such an axis is not marked and takes no drag — see
    /// ``View/userResizable(_:)``.
    package var isFixed: Bool { maximum == minimum }

    /// `value`, brought inside these bounds.
    package func clamping(_ value: Int) -> Int {
        if let maximum { return min(maximum, max(minimum, value)) }
        return max(minimum, value)
    }
}

// MARK: - Modifier

extension View {

    /// Lets the person using the app resize this view, by dragging its bottom
    /// or right edge or with the arrow keys once it is focused.
    ///
    /// ## Naming an axis is what makes it resizable
    ///
    /// One rule covers every spelling: an axis the call names can be resized,
    /// and one it does not name cannot. `axes` names axes; the `width:` and
    /// `height:` overloads name an axis *and* bound it.
    ///
    /// ```swift
    /// content.userResizable()                            // both, unbounded
    /// content.userResizable(.horizontal)                 // width only
    /// content.userResizable(width: 20...80)              // width only, bounded
    /// content.userResizable(width: 20..., height: 5...30)// both; width has no ceiling
    /// ```
    ///
    /// Nothing contradictory is spellable — there is no overload that takes an
    /// axis set *and* a range, because `.userResizable(.vertical, width: 20...80)`
    /// has no honest meaning.
    ///
    /// Bounds that pin an axis to one size (`width: 30...30`) take the resizing
    /// back without taking the bound: the view is 30 wide, and its right edge is
    /// not marked and takes no drag, because there is nothing there to move.
    /// That is how an app turns one axis off *without* changing the view's
    /// identity — which is what a different spelling of this modifier does, and
    /// what starts the size over (see below).
    ///
    /// ## What a resize is, and is not
    ///
    /// It is **intent, not law.** The layout still clamps: a terminal narrower
    /// than the size the user chose wins, and does so without destroying that
    /// size — widen the terminal again and the view returns to it. Bounds
    /// narrow what the user may ask for; they do not force the layout to
    /// provide it.
    ///
    /// The size lives as long as the view's **structural identity** does. A
    /// relayout that changes the identity — a view moving between branches of a
    /// conditional, say — starts it over at the layout's size. There is no way
    /// to pin it to a name yet: this modifier takes no `focusID`, and the id it
    /// registers for keyboard focus is derived from the same identity path (or
    /// claimed from a surrounding ``View/focused(_:equals:)``), so it cannot
    /// outlive it either. To keep the size yourself, use
    /// ``View/userResizable(width:height:size:onEditingChanged:)``.
    ///
    /// ## Reaching it
    ///
    /// The view takes a place in the Tab order, after everything inside it: the handle
    /// is on the bottom and trailing edges, which is where reading order reaches it.
    /// Arrow keys that move focus follow the same order. Focused, ←/→ and ↑/↓ resize by
    /// one cell (Shift, or Page Up / Page Down vertically, by five), Home and End go to the smallest and largest
    /// allowed, and Escape returns the view to the size the layout wanted.
    ///
    /// With a mouse, the whole of the bottom edge and the right edge is a drag
    /// target. A terminal cannot change the pointer's shape to say "you may drag
    /// here", so each live edge carries a short handle in the middle of its
    /// border — and, when BOTH axes are live, the corner between them is marked
    /// too, because dragging it moves both at once. A single-axis view marks only
    /// its own edge. The handles are drawn in whichever Box Drawing weight stands
    /// out from the border they sit on: doubled lines over a single-line or heavy
    /// border, heavy lines over a double one.
    ///
    /// - Parameter axes: Which directions may be resized. Defaults to both.
    nonisolated public func userResizable(_ axes: ResizableAxes = .all) -> some View {
        _UserResizableCore(
            content: self, axes: axes,
            widthBounds: .unbounded, heightBounds: .unbounded)
    }

    /// Lets the user resize this view's WIDTH, within `width`.
    ///
    /// See ``View/userResizable(_:)``. Naming the axis is what makes it
    /// resizable, so this view's height stays the layout's business.
    ///
    /// - Parameters:
    ///   - width: The allowed width range.
    ///   - initial: Optional starting width before the user resizes the view
    ///     (and the width Escape returns to), clamped to `width`.
    nonisolated public func userResizable<W: RangeExpression>(
        width: W, initial: Int? = nil
    ) -> some View where W.Bound == Int {
        _UserResizableCore(
            content: self, axes: .horizontal,
            widthBounds: ResizeBounds(width), heightBounds: .unbounded,
            initialWidth: initial, initialHeight: nil)
    }

    /// Lets the user resize this view's HEIGHT, within `height`.
    ///
    /// See ``View/userResizable(_:)``.
    ///
    /// - Parameters:
    ///   - height: The allowed height range.
    ///   - initial: Optional starting height before the user resizes the view
    ///     (and the height Escape returns to), clamped to `height`.
    nonisolated public func userResizable<H: RangeExpression>(
        height: H, initial: Int? = nil
    ) -> some View where H.Bound == Int {
        _UserResizableCore(
            content: self, axes: .vertical,
            widthBounds: .unbounded, heightBounds: ResizeBounds(height),
            initialWidth: nil, initialHeight: initial)
    }

    /// Lets the user resize this view in both directions, each within its own
    /// range.
    ///
    /// See ``View/userResizable(_:)``. Either range may be open at one end, so
    /// "resizable both ways, but only the width has a ceiling" is
    /// `width: 20...80, height: 5...`.
    nonisolated public func userResizable<W: RangeExpression, H: RangeExpression>(
        width: W, height: H, initialWidth: Int? = nil, initialHeight: Int? = nil
    ) -> some View where W.Bound == Int, H.Bound == Int {
        _UserResizableCore(
            content: self, axes: .all,
            widthBounds: ResizeBounds(width), heightBounds: ResizeBounds(height),
            initialWidth: initialWidth, initialHeight: initialHeight)
    }

    /// Lets the person using the app resize this view, keeping the size they
    /// choose in `size`, where your app can read it and set it.
    ///
    /// ```swift
    /// @State private var size = ProposedViewSize.unspecified
    ///
    /// Board()
    ///     .border()
    ///     .userResizable(width: 20..., height: 10..., size: $size) { editing in
    ///         if editing { game.pause() } else { game.resume() }
    ///     }
    /// ```
    ///
    /// `size` holds what was chosen for the width and for the height, in cells.
    /// Either is `nil` until someone changes it, and the layout sizes that axis
    /// as if this modifier weren't there, within its range. Set `size` to
    /// ``ProposedViewSize/unspecified`` to put the view back to the layout's own
    /// size, or to a size to make it that. Unlike the size the other
    /// ``View/userResizable(_:)`` modifiers keep, this one is your app's: it
    /// lasts as long as you keep it.
    ///
    /// It's the room the view is offered, and never more than the window. Where
    /// there's less, the view is as large as there's room for. A view that takes
    /// less, such as a board that grows by whole squares, is drawn at the size it
    /// takes, and its edge moves when there's room for the next.
    ///
    /// `onEditingChanged` hears `true` as someone begins to resize the view, and
    /// `false` once they've finished, whether they use the pointer or the keys:
    ///
    /// - The pointer begins as it presses an edge, and finishes as it lets go.
    /// - The keys begin with the first that resizes. They finish with
    ///   Return, or as the focus moves on.
    /// - Escape finishes either, and puts back the size it began from. With no
    ///   change under way it does nothing here, and goes to whatever is around
    ///   the view.
    ///
    /// - Parameters:
    ///   - width: The allowed width range. One that allows a single width,
    ///     such as `30...30`, leaves only the height to change.
    ///   - height: The allowed height range, likewise.
    ///   - size: The size chosen, or `nil` for an axis nobody has changed.
    ///   - onEditingChanged: Called with `true` as resizing begins, and `false`
    ///     as it ends.
    nonisolated public func userResizable<W: RangeExpression, H: RangeExpression>(
        width: W, height: H, size: Binding<ProposedViewSize>, onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) -> some View where W.Bound == Int, H.Bound == Int {
        _UserResizableCore(
            content: self, axes: .all,
            widthBounds: ResizeBounds(width), heightBounds: ResizeBounds(height),
            size: size, onEditingChanged: onEditingChanged)
    }
}
