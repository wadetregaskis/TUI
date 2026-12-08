//  🖥️ TUI — A Terminal UI framework for Swift
//  ScrollRowWindow.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

// MARK: - Which rows are on screen

// `@usableFromInline` since module split step C2.
/// The rows visible at a scroll offset, and what is hidden either side of them.
///
/// One rule, asked three ways. `_ListCore` needs the rows themselves and its
/// rows are any height; a multi-line `Table` needs the range and its heights
/// come from wrapping; a single-line `Table` needs a count and every row is one
/// line. All three were written out separately, and the project's own note on
/// `List` and `Table` is that they "implement the same rules twice and drift".
///
/// They had not drifted here — each of the four suspected divergences was chased
/// down and proved equivalent, which is why this extraction can be inert — but
/// three copies of a rule that nothing forces to agree is the state the drift
/// comes out of, not the drift itself.
///
/// The rule: put the top row's hidden lines outside the viewport, take a line for
/// an "above" indicator if one will be drawn, fill, and — if rows remain past
/// that window — take another for the "below" indicator and fill again.
///
/// `@usableFromInline`, with its fields and an explicit initializer, so that
/// ``resolve(scrollOffset:count:contentHeight:topClip:drawsTextIndicators:alwaysDrawsIndicators:height:)``
/// can be `@inlinable`: a `Table` in TUITables calls it, and an `@inlinable`
/// member of a type that is only `package` gets no body another module can
/// inline (CONTRIBUTING.md, "Crossing a module boundary"). `Sendable` is
/// stated, since the compiler infers it only for a type that is not usable
/// from inline code.
@usableFromInline
package struct ScrollRowWindow: Sendable {
    /// The rows on screen.
    @usableFromInline package let range: Range<Int>
    /// Whether anything is hidden above the window. A line-granularity top clip
    /// counts: the first row is partially hidden, which is content above even
    /// though no whole row is.
    ///
    /// NOT gated on whether indicators are drawn — a scrollbar wants to know
    /// this too. What the gate decides is the RESERVATION, which is already
    /// applied to ``range``.
    @usableFromInline package let showsAbove: Bool
    /// Whether anything is hidden below it.
    @usableFromInline package let showsBelow: Bool
    /// Lines of the top row hidden above the viewport, after any absorb.
    @usableFromInline package let topClip: Int
    // One off-by-one this rule produced: commit f55a9f92.
    /// Whether a line was taken out of the content area for an "N more above"
    /// indicator — and therefore whether one must be DRAWN.
    ///
    /// Not the same question as ``showsAbove``, and the two used to be conflated:
    /// a view is `false` here when it draws a scrollbar (which spends a column)
    /// or hides its indicators (which spend nothing) while content is still
    /// hidden above, and `true` with nothing hidden at all when
    /// ``EnvironmentValues/alwaysShowsVerticalTextIndicators`` asked for the
    /// affordance rather than for a hint. Reserved and drawn are ONE answer, so
    /// they cannot disagree — which is the shape of every off-by-one this rule
    /// has produced (a blank line at the bottom of a table, among others).
    @usableFromInline package let reservesAbove: Bool
    /// The same for the "N more below" line.
    @usableFromInline package let reservesBelow: Bool

    /// The memberwise initializer, written out: a synthesized one is internal,
    /// and ``resolve(scrollOffset:count:contentHeight:topClip:drawsTextIndicators:alwaysDrawsIndicators:height:)``,
    /// inlined into a `Table` in TUITables, makes the value there.
    @inlinable
    package init(
        range: Range<Int>, showsAbove: Bool, showsBelow: Bool, topClip: Int,
        reservesAbove: Bool, reservesBelow: Bool
    ) {
        self.range = range
        self.showsAbove = showsAbove
        self.showsBelow = showsBelow
        self.topClip = topClip
        self.reservesAbove = reservesAbove
        self.reservesBelow = reservesBelow
    }

    // `@inlinable` since module split step C2 put a `Table`'s call sites in TUITables.
    /// Resolves the window.
    ///
    /// - Parameters:
    ///   - scrollOffset: The first row the viewport wants. Clamped into the row
    ///     range here; every caller's handler already holds it there
    ///     (``ItemListHandler/itemCount``'s `didSet` clamps it to `count - 1`),
    ///     so the clamp is a belt on a path that has braces — but it is what
    ///     makes ``range`` safe to build unconditionally.
    ///   - count: How many rows there are.
    ///   - contentHeight: The lines the rows and their indicators share.
    ///   - topClip: Lines of the top row already scrolled past.
    ///   - drawsTextIndicators: Whether "N more above/below" lines are what this
    ///     view marks hidden rows with. `false` for a scrollbar (which spends a
    ///     column, not a line) and for hidden indicators (which spend nothing) —
    ///     in both cases the whole content area is viewport, nothing is
    ///     reserved, and there is no clip worth absorbing.
    ///
    ///     `ItemListHandler.drawsScrollIndicators` is exactly this question, on
    ///     all three callers — including "does the view overflow", since a view
    ///     whose rows all fit has nothing hidden to announce.
    ///   - alwaysDrawsIndicators: Whether both lines are drawn whatever is
    ///     hidden — ``EnvironmentValues/alwaysShowsVerticalTextIndicators``.
    ///     Then the reservation is constant, which is the point: the rows get
    ///     the same budget at every offset, so the content area does not resize
    ///     as the view scrolls. Meaningless without `drawsTextIndicators`, and
    ///     ignored there.
    ///   - height: A row's height in lines. Called at most once per row that
    ///     enters the window, plus once for the row that straddles its end —
    ///     never for a row beyond it. That bound is load-bearing rather than
    ///     tidy: `_ListCore` answers it by MATERIALISING the row, which renders
    ///     it, so a loop that peeked one row further would render one row more
    ///     per frame than the old code did.
    ///
    /// `@inline(__always)` because this replaced three PRIVATE methods, which the
    /// optimiser was free to inline into their one call site each. Left out of
    /// line it cost `kitchensink` +1.3% (`+0.4% … +3.0%`) and `megalist` +0.7%,
    /// with the same closure-per-row shape as the value memo's; inlined, every
    /// list and table shape measures indistinguishable.
    ///
    /// `@inlinable` too, since two of the three call sites, a `Table`'s, are
    /// in TUITables: `@inline(__always)` alone does not
    /// cross a module boundary, so each table frame called this out of line and
    /// its `height` closure indirectly for every row entering the window (a
    /// release `Stress` showed both call sites in `_TableCore`). Everything the
    /// body names is `@usableFromInline` for it: this type, its initializer
    /// and ``ScrollWindowOrigin``.
    @inlinable
    @inline(__always)
    package static func resolve(
        scrollOffset: Int,
        count: Int,
        contentHeight: Int,
        topClip: Int = 0,
        drawsTextIndicators: Bool,
        alwaysDrawsIndicators: Bool = false,
        height: (Int) -> Int
    ) -> Self {
        let always = drawsTextIndicators && alwaysDrawsIndicators
        guard count > 0 else {
            return Self(
                range: 0..<0, showsAbove: false, showsBelow: false, topClip: 0,
                reservesAbove: always, reservesBelow: always)
        }
        let clamped = min(max(0, scrollOffset), count - 1)
        // Absorb a top clip an indicator would cost more to announce than it
        // hides — the shared rule, so the two cannot drift from it again. A view
        // drawing no indicator line spends none, so it has nothing to absorb.
        let (offset, resolvedClip) =
            drawsTextIndicators
            ? ScrollWindowOrigin.absorbing(
                offset: clamped, topClip: topClip, firstRowHeight: height(0))
            : (clamped, topClip)
        let showsAbove = offset > 0 || resolvedClip > 0

        func fill(budget: Int) -> Int {
            // The clipped lines of the top row don't occupy the viewport.
            var used = -resolvedClip
            var end = offset
            while end < count {
                // Budget first, height second. The height of a row that cannot
                // fit is not needed, and asking for it is what would make
                // `_ListCore` render one row more than it draws.
                if used >= budget && end > offset { break }
                let rowHeight = height(end)
                if used + rowHeight > budget && end > offset {
                    // The row that straddles the remaining budget enters the
                    // window under EITHER granularity, and the renderer clips
                    // its tail: the viewport fills exactly. What granularity
                    // decides is the size of a scroll STEP and where the TOP may
                    // rest — held to whole rows at the bottom too, the viewport
                    // underfilled whenever the visible rows didn't sum to the
                    // budget, and the blank lines that left read as the view
                    // truncating itself.
                    //
                    // The clip is what makes that safe: without it the
                    // over-emitted row met the container's blind bottom clamp,
                    // which ate whatever came last — the "▼ N more below" line,
                    // or the tail of the bottom row on the scrollbar path.
                    end += 1
                    break
                }
                used += rowHeight
                end += 1
            }
            // Always at least one row: a viewport too short for its first row
            // shows that row clipped rather than nothing at all.
            return max(offset + 1, end)
        }

        // A bar marks the hidden rows itself and hidden indicators mark nothing,
        // so in both cases the whole content area is viewport.
        let reservesAbove = drawsTextIndicators && (always || showsAbove)
        let aboveReserve = reservesAbove ? 1 : 0
        // The budget is floored at one line, which is `_ListCore`'s spelling and
        // not the two `Table` paths'. It is the only place the three copies did
        // NOT agree, and the disagreement sits in a region none of them can
        // reach: an indicator line is only reserved when text indicators are
        // drawn, and `ResolvedScrollIndicators.fitting(contentHeight:)` withholds
        // those below three lines — so `contentHeight - aboveReserve` is at least
        // 2 wherever `aboveReserve` is 1. Below that the two spellings differ (an
        // unfloored budget of 0 admits one row, a floored 1 admits as many
        // single-line rows as fit), and the floored one is chosen because a
        // budget that can go negative is the sharper edge to leave lying around.
        // Under `always` the below line is reserved before the first fill rather
        // than discovered by a second one: it is there whether or not this fill
        // leaves anything past the window, so there is nothing to discover.
        var end = fill(budget: max(1, contentHeight - aboveReserve - (always ? 1 : 0)))
        if !always, end < count, drawsTextIndicators {
            end = fill(budget: max(1, contentHeight - aboveReserve - 1))
        }
        return Self(
            range: offset..<min(count, end),
            showsAbove: showsAbove,
            showsBelow: end < count,
            topClip: resolvedClip,
            reservesAbove: reservesAbove,
            reservesBelow: drawsTextIndicators && (always || end < count))
    }
}
