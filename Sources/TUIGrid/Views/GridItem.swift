//  🖥️ TUI — A Terminal UI framework for Swift
//  GridItem.swift
//
//  The description of one grid track, and the arithmetic that turns a list of
//  them into concrete cell widths.
//
//  Split from the grids themselves because the resolution is the part worth
//  testing directly: everything interesting about a grid — whether `.adaptive`
//  fits four columns or five, what happens to the remainder when flexible
//  tracks cannot divide it evenly — is decided here, before a single view is
//  measured.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

// MARK: - GridItem

/// A description of one row or column in a ``LazyVGrid`` or ``LazyHGrid``.
///
/// Mirrors SwiftUI's `GridItem`, in cells rather than points.
///
/// ```swift
/// // Three equal columns.
/// LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3)) { … }
///
/// // As many 12-cell columns as fit.
/// LazyVGrid(columns: [GridItem(.adaptive(minimum: 12))]) { … }
/// ```
public struct GridItem: Sendable, Equatable {
    /// How a track claims space along the grid's repeating axis.
    public enum Size: Sendable, Equatable {
        /// Exactly this many cells, whatever is available.
        case fixed(Int)

        /// Between `minimum` and `maximum` cells: an equal share of what the
        /// fixed tracks and the tracks before it leave, held to that range.
        ///
        /// - Note: `minimum` defaults to one cell rather than SwiftUI's ten
        ///   points — a cell is already the smallest unit that can hold
        ///   anything.
        case flexible(minimum: Int = 1, maximum: Int = .max)

        /// One track *definition* that repeats as many times as fits, each at
        /// least `minimum` cells wide.
        ///
        /// This is the one that makes a grid reflow with the terminal: the
        /// track count is an output, not an input.
        case adaptive(minimum: Int, maximum: Int = .max)
    }

    // Hunt 11-20, SCROLL-10: a size set after init skipped the hold.
    /// How this track claims space.
    ///
    /// Held on every write, as `init` holds it: a value set after `init`
    /// skipped the hold, and `.fixed(.max)` beside another track overflowed
    /// the track sums.
    public var size: Size {
        didSet { size = size.held }
    }

    /// Cells between this track and the next, or `nil` for the grid's
    /// default: one between a ``LazyVGrid``'s columns — the gap an
    /// ``HStackLayout`` leaves, because two items with no cell between them
    /// read as one item — and none between a ``LazyHGrid``'s rows, as a
    /// ``VStackLayout`` leaves none.
    ///
    /// Trailing spacing, so the last track's value is never used. Held on
    /// every write, as ``size`` is.
    public var spacing: Int? {
        didSet { spacing = spacing?.heldToStatedLength }
    }

    /// Where a subview sits inside this track's cell, or `nil` to use the
    /// grid's own alignment.
    public var alignment: Alignment?

    /// Creates a grid track.
    ///
    /// - Parameters:
    ///   - size: How the track claims space (default: `.flexible()`).
    ///   - spacing: Cells before the next track (default: the grid's).
    ///   - alignment: Where content sits in the cell (default: the grid's).
    public init(
        _ size: Size = .flexible(),
        spacing: Int? = nil,
        alignment: Alignment? = nil
    ) {
        self.size = size.held
        self.spacing = spacing?.heldToStatedLength
        self.alignment = alignment
    }
}

extension GridItem.Size {
    /// This size with its lengths held to ``Swift/Int/statedLengthLimit``:
    /// track resolution sums them with their gaps, and `.fixed(.max)`
    /// overflowed the sum.
    var held: Self {
        switch self {
        case .fixed(let width): .fixed(width.heldToStatedLength)
        case .flexible(let minimum, let maximum):
            .flexible(minimum: minimum.heldToStatedLength, maximum: maximum.heldToStatedLength)
        case .adaptive(let minimum, let maximum):
            .adaptive(minimum: minimum.heldToStatedLength, maximum: maximum.heldToStatedLength)
        }
    }
}

// MARK: - Track Resolution

/// One concrete track: a width in cells, and how its contents sit in it.
struct GridTrack: Equatable {
    var extent: Int
    var alignment: Alignment?
    /// Cells between this track and the next. Unused on the last one.
    var spacing: Int
}

extension GridItem {
    /// The default gap between tracks: one cell between the columns of a grid
    /// that wraps downward, as between an ``HStackLayout``'s children, and
    /// none between the rows of one that wraps rightward, as between a
    /// ``VStackLayout``'s.
    ///
    /// - Parameter axis: The way the grid wraps: `.vertical` for a
    ///   ``LazyVGrid`` of columns, `.horizontal` for a ``LazyHGrid`` of rows.
    static func defaultSpacing(wrapping axis: Axis) -> Int {
        axis == .vertical ? 1 : 0
    }

    // Probe: Tools/SwiftUIProbes/Grid narrower than its columns/h76.out, case D.
    /// Turns track *descriptions* into concrete tracks that fit `available`.
    ///
    /// SwiftUI's rule, measured:
    ///
    /// 1. Every gap between two items, and every `.fixed` track, comes off
    ///    the top.
    /// 2. The other items take what is left **in order**, each offered an
    ///    equal share of what is left for it and the items after it. A
    ///    `.flexible` track takes its offer held to its range; an `.adaptive`
    ///    item repeats as many times as its minimum fits into its offer, and
    ///    its repeats share that offer.
    ///
    /// So `[.flexible(minimum: 200), .flexible()]` at 300 is 200 and 100, at
    /// 500 is 250 and 250, and `[.flexible(minimum: 20), .flexible()]` with a
    /// gap of 1 at 61 is 30 and 30 — a minimum is a floor on a share, not a
    /// head start on it. What a track's maximum leaves is not handed on:
    /// `[.flexible(), .flexible(maximum: 20)]` at 300 is 150 and 20.
    ///
    /// Whole cells: a share is rounded up, so the cell a division leaves goes
    /// to the first items (31 over three tracks is 11, 10 and 10, as the cells
    /// were handed round before), and an adaptive item's repeats are the same
    /// width but for its first ones, which take a cell more each to use its
    /// whole share.
    ///
    /// - Parameters:
    ///   - items: The track descriptions.
    ///   - available: Cells along the repeating axis.
    ///   - axis: The way the grid wraps, which decides a `nil` spacing
    ///     (``defaultSpacing(wrapping:)``): a grid of columns by default.
    /// - Returns: The concrete tracks, in order. Empty if nothing fits.
    static func resolve(_ items: [GridItem], available: Int, wrapping axis: Axis = .vertical) -> [GridTrack] {
        let defaultSpacing = defaultSpacing(wrapping: axis)
        let available = available.heldToStatedLength
        guard !items.isEmpty, available > 0 else { return [] }

        // Pass 1: the gap after each item but the last, adaptive items'
        // included (charging only the others theirs left the gap between two
        // adaptive groups unpaid), and the fixed tracks.
        var remaining = available
        var sharing = 0
        for (index, item) in items.enumerated() {
            if index < items.count - 1 { remaining -= (item.spacing ?? defaultSpacing).heldToStatedLength }
            if case .fixed(let width) = item.size { remaining -= max(0, width.heldToStatedLength) } else { sharing += 1 }
        }

        // Pass 2: in order, each other item takes its share of the rest.
        var tracks: [GridTrack] = []
        for item in items {
            let gap = (item.spacing ?? defaultSpacing).heldToStatedLength
            switch item.size {
            case .fixed(let width):
                tracks.append(GridTrack(extent: max(0, width.heldToStatedLength), alignment: item.alignment, spacing: gap))
            case .flexible(let minimum, let maximum):
                let least = max(1, minimum.heldToStatedLength)
                let extent = min(max(share(of: remaining, among: sharing), least), max(least, maximum.heldToStatedLength))
                tracks.append(GridTrack(extent: extent, alignment: item.alignment, spacing: gap))
                remaining -= extent
                sharing -= 1
            case .adaptive(let minimum, let maximum):
                let offer = share(of: remaining, among: sharing)
                let unit = max(1, minimum.heldToStatedLength)
                // At least one track even when nothing fits: a grid that
                // renders one clipped column is far easier to understand than
                // one that silently renders nothing. A negative gap as wide as
                // the track leaves each repeat no width at all, and nothing to
                // divide by: one track, then.
                let divisor = unit + gap
                let rawCount = divisor > 0 ? max(1, (offer + gap) / divisor) : 1
                let count = min(rawCount, 16_384)
                // What the repeats share once their own gaps are paid: the
                // offer, even below the minimum (SwiftUI draws a 1-wide repeat
                // offered 1), and at least a cell each.
                let totalGap = (count - 1).multipliedReportingOverflow(by: gap)
                let shared = totalGap.overflow ? count : max(count, offer - totalGap.partialValue)
                let (each, over) = shared.quotientAndRemainder(dividingBy: count)
                let ceiling = max(unit, maximum.heldToStatedLength)
                for repeatIndex in 0..<count {
                    let extent = each + (repeatIndex < over ? 1 : 0)
                    tracks.append(
                        GridTrack(extent: min(extent, ceiling), alignment: item.alignment, spacing: gap))
                }
                remaining -= offer
                sharing -= 1
            }
        }
        return tracks
    }

    /// `remaining` over `count`, rounded up: the share the first of `count`
    /// items is offered. Toward zero for a negative `remaining`, which is
    /// rounding up there too.
    private static func share(of remaining: Int, among count: Int) -> Int {
        let (quotient, remainder) = remaining.quotientAndRemainder(dividingBy: count)
        return quotient + (remainder > 0 ? 1 : 0)
    }
}
