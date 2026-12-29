//  🖥️ TUI — A Terminal UI framework for Swift
//  _LazyGridLayout.swift
//
//  Built on ``Layout`` rather than hand-rolled buffer arithmetic: track
//  placement is precisely what a layout does, so lazy grids need no compositing
//  code of their own and inherit alignment guides, `LayoutValueKey`, and the
//  measure cache for free.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation
import TUIView

/// Flows subviews across a fixed set of tracks, wrapping onto a new line
/// whenever they run out.
///
/// Backs both grids: ``LazyVGrid`` repeats *columns* and wraps downward,
/// ``LazyHGrid`` repeats *rows* and wraps rightward. The two are mirror images,
/// so `axis` names which way the tracks repeat and the arithmetic below is
/// written once in terms of "across" (along the tracks) and "along" (the
/// direction it wraps).
struct _LazyGridLayout: Layout, Sendable, Equatable {
    /// The direction subviews accumulate in: `.vertical` wraps downward
    /// (``LazyVGrid``), `.horizontal` rightward (``LazyHGrid``).
    let axis: Axis

    /// A lazy grid keeps the default guide merge.
    static var _definesExplicitAlignment: Bool { false }

    /// The track descriptions — columns when vertical, rows when horizontal.
    let items: [GridItem]

    /// Where a subview sits in its cell, unless its track says otherwise.
    let alignment: Alignment

    /// Cells between lines: rows when vertical, columns when horizontal.
    let spacing: Int

    // MARK: Geometry

    /// The size to offer a subview in a track of this extent.
    private func proposal(forTrack extent: Int) -> ProposedViewSize {
        axis == .vertical
            ? ProposedViewSize(width: extent, height: nil)
            : ProposedViewSize(width: nil, height: extent)
    }

    /// How thick each line is: row heights when vertical, column widths when
    /// horizontal — the largest subview on that line.
    private func lineBreadths(_ subviews: Subviews, tracks: [GridTrack]) -> [Int] {
        guard !tracks.isEmpty else { return [] }
        var breadths: [Int] = []
        var start = 0
        while start < subviews.count {
            var breadth = 0
            for column in 0..<tracks.count where start + column < subviews.count {
                let size = subviews[start + column].sizeThatFits(
                    proposal(forTrack: tracks[column].extent))
                breadth = max(breadth, axis == .vertical ? size.height : size.width)
            }
            breadths.append(breadth)
            start += tracks.count
        }
        return breadths
    }

    /// The tracks' total extent, gaps included (holding negative gaps to the
    /// extent placed before them so the grid is never narrower than nothing).
    private func acrossExtent(_ tracks: [GridTrack]) -> Int {
        Self.trackStarts(tracks.map(\.extent), gaps: tracks.map(\.spacing)).end
    }

    /// The extent available for the tracks to divide.
    ///
    /// A `nil` proposal (an unconstrained context — a `ScrollView`'s scrolling
    /// axis, or a stack probing a child's ideal size) resolves against the
    /// grid's own IDEAL demand instead.
    func across(of proposal: ProposedViewSize, subviewCount: Int) -> Int {
        let proposed = axis == .vertical ? proposal.width : proposal.height
        guard let proposed, proposed > 0 else { return idealAcross(for: subviewCount) }
        return proposed.heldToStatedLength
    }

    /// What the tracks ask for when nothing constrains them.
    ///
    /// Unconstrained means "how much would you LIKE", not "how little can you
    /// survive on" — and for `.adaptive` those differ enormously, because its
    /// track count is an output. Counting an adaptive item as ONE track made a
    /// 12-item grid report itself as twelve rows TALL; a stack believes that
    /// measure, budgets twelve rows, and every sibling after it falls off the
    /// screen. (Live-only: a bare render context proposes a width, so the
    /// fallback never ran and the headless tests all passed.)
    ///
    /// So the ideal is one repeat per subview: everything on a single line.
    /// A stack's unconstrained probe then sees one row rather than twelve, and
    /// the constrained measure that actually drives layout is unaffected.
    private func idealAcross(for subviewCount: Int) -> Int {
        var extents: [Int] = []
        var gaps: [Int] = []
        for item in items {
            let gap = item.spacing ?? GridItem.defaultSpacing(wrapping: axis)
            switch item.size {
            case .fixed(let extent):
                extents.append(max(0, extent))
                gaps.append(gap)
            case .flexible(let minimum, _):
                extents.append(max(1, minimum))
                gaps.append(gap)
            case .adaptive(let minimum, _):
                for _ in 0..<max(1, min(subviewCount, 16_384)) {
                    extents.append(max(1, minimum.heldToStatedLength))
                    gaps.append(gap.heldToStatedLength)
                }
            }
        }
        guard !extents.isEmpty else { return 0 }
        // Gaps go BETWEEN tracks, so there is one fewer than there are tracks;
        // each negative gap pulls no further back than the origin.
        return Self.trackStarts(extents, gaps: gaps).end
    }

    // MARK: Layout

    func sizeThatFits(
        proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) -> ViewSize {
        let tracks = GridItem.resolve(
            items, available: across(of: proposal, subviewCount: subviews.count), wrapping: axis)
        guard !tracks.isEmpty, !subviews.isEmpty else { return ViewSize(width: 0, height: 0) }

        let breadths = lineBreadths(subviews, tracks: tracks)
        // Each line where `placeSubviews` puts it: a negative spacing pulls a
        // line back over the ones before it, no further than the first, so the
        // grid is never reported shorter than nothing (it was, by the overlap).
        let along = Self.lineStarts(breadths, spacing: spacing).end
        // A partly-filled last line still claims the full track extent: a grid
        // that narrowed itself to its final row's content would jitter as items
        // are added, and would not line up with the rows above it.
        let across = acrossExtent(tracks)

        // A grid with any `.flexible` or `.adaptive` track FILLS the extent it
        // is offered — that is what those track kinds mean. Saying so is what
        // makes a stack offer the whole width rather than sizing the grid to
        // the ideal it reported from an unconstrained probe (and then clipping
        // the rows that ideal did not account for). Only an all-`.fixed` grid
        // is genuinely rigid.
        let fillsAcross = items.contains {
            switch $0.size {
            case .fixed: false
            case .flexible, .adaptive: true
            }
        }

        return axis == .vertical
            ? ViewSize(width: across, height: along, isWidthFlexible: fillsAcross)
            : ViewSize(width: along, height: across, isHeightFlexible: fillsAcross)
    }

    func placeSubviews(
        in bounds: CellRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        // The tracks the measure resolved, from the same offer: not from the
        // bounds, which are the size the measure reported. Where a track's
        // maximum left some of the offer over, that is less than the offer,
        // and sharing it out again gave the tracks before the capped one
        // less than they were measured at: their cells wrapped, and the rows
        // ran past the height reported.
        let tracks = GridItem.resolve(
            items, available: across(of: proposal, subviewCount: subviews.count), wrapping: axis)
        // No columns: no cells, and SwiftUI draws and makes none of the views.
        guard !tracks.isEmpty else {
            MainActor.assumeIsolated { subviews.leaveUnplacedUndrawn() }
            return
        }

        let breadths = lineBreadths(subviews, tracks: tracks)
        let origin = axis == .vertical ? bounds.y : bounds.x
        let starts = Self.lineStarts(breadths, spacing: spacing).starts
        let trackOffsets = Self.trackStarts(tracks.map(\.extent), gaps: tracks.map(\.spacing)).starts
        let acrossOrigin = axis == .vertical ? bounds.x : bounds.y

        for (line, breadth) in breadths.enumerated() {
            let along = origin + starts[line]
            for (column, track) in tracks.enumerated() {
                let index = line * tracks.count + column
                guard index < subviews.count else { break }
                let across = acrossOrigin + trackOffsets[column]

                let cell =
                    axis == .vertical
                    ? CellRect(x: across, y: along, width: track.extent, height: breadth)
                    : CellRect(x: along, y: across, width: breadth, height: track.extent)
                subviews[index].place(
                    in: cell,
                    anchor: (track.alignment ?? alignment).unitPoint,
                    proposal: ProposedViewSize(width: cell.width, height: cell.height))
            }
        }
    }

    /// Where each line of `breadths` starts along the grid, and the furthest
    /// edge any line reaches: `spacing` between each two, a negative one held
    /// to the extent placed before it, as a stack holds one (`FrameBuffer.appliedGap`).
    private static func lineStarts(_ breadths: [Int], spacing: Int) -> (starts: [Int], end: Int) {
        trackStarts(breadths, gaps: Array(repeating: spacing, count: max(0, breadths.count - 1)))
    }

    /// Where each track of `extents` starts, with `gaps[i]` after track `i`,
    /// holding any negative gap to `-placed` and tracking the high-water `end`
    /// so an overlapped shorter track never under-reports an earlier wider one.
    private static func trackStarts(_ extents: [Int], gaps: [Int]) -> (starts: [Int], end: Int) {
        var starts: [Int] = []
        starts.reserveCapacity(extents.count)
        var placed = 0
        var end = 0
        for (index, extent) in extents.enumerated() {
            if index > 0 {
                let gap = index - 1 < gaps.count ? gaps[index - 1] : 0
                placed += gap < 0 ? max(gap, -placed) : gap
            }
            starts.append(placed)
            placed += extent
            end = max(end, placed)
        }
        return (starts, end)
    }
}

// MARK: - Windowed Lines

/// The focus goes along a vertical grid's rows, its content's order, as it does
/// where they are drawn as a lazy stack's. A horizontal one's content goes down
/// its columns, and the focus goes by where the views are, as SwiftUI's does
/// (`layoutfocus2d.out`, "LazyHGrid of two rows").
@MainActor extension _LazyGridLayout: ContentOrderedLayout {
    var visitsInContentOrder: Bool { axis == .vertical }
}

/// A vertical grid's rows are lines of as many views as it has columns, so in
/// scroll content one taller than its scroll view is drawn as a lazy stack of
/// its rows, as a ``LazyVStack`` draws its own: only the rows on screen are
/// drawn, and past the stack's threshold only they are built
/// (`LayoutLineWindowing.swift`).
/// Not a horizontal one: no scroll view windows a row of columns, so a
/// ``LazyHStack``'s columns are all built too.
extension _LazyGridLayout: LineWindowedLayout {
    func lineShape(proposal: ProposedViewSize, subviewCount: Int) -> LayoutLineShape? {
        guard axis == .vertical else { return nil }
        let width = across(of: proposal, subviewCount: subviewCount)
        let tracks = GridItem.resolve(items, available: width, wrapping: axis)
        guard width > 0, !tracks.isEmpty else { return nil }
        return LayoutLineShape(perLine: tracks.count, width: width, spacing: spacing)
    }
}
