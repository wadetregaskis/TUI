//  🖥️ TUI — A Terminal UI framework for Swift
//  SplitPaneCollapse.swift
//
//  A split view's panes that take no room: which can collapse, and what the
//  sizes are as one collapses and as it opens again.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIFoundation

/// How a pane that can collapse says whether it is collapsed, and is told.
struct SplitPaneCollapse {
    /// Whether the pane is collapsed, as the app has it now.
    let isCollapsed: () -> Bool

    /// Collapses the pane (`true`) or opens it, through the app's binding.
    let set: (Bool) -> Void

    /// Collapses the pane or opens it, and says whether it did: an app's
    /// binding may keep the value it had (`.constant(true)`).
    func ask(_ collapses: Bool) -> Bool {
        set(collapses)
        return isCollapsed() == collapses
    }

    /// How the pane `view` collapses: as the outermost
    /// ``View/splitViewPaneCollapsed(_:)`` on it says, or `nil` for a pane that
    /// has none, and doesn't. Found through every modifier outside it, a frame
    /// or a padding too, as it says nothing of the pane's geometry.
    @MainActor
    static func of(_ view: any View) -> Self? {
        var current = view
        while true {
            if let pane = current as? any SplitPaneCollapsing {
                let binding = pane.isCollapsed
                return Self(isCollapsed: { binding.wrappedValue }, set: { binding.wrappedValue = $0 })
            }
            if let wrapper = current as? any SingleContentWrapper {
                current = wrapper.wrappedContent
            } else if let content = contentDrawnUnchanged(by: current) {
                current = content
            } else {
                return nil
            }
        }
    }

    /// Which of a split's panes take no room, given how each collapses: the
    /// collapsed ones, and none where that is every pane, which would leave
    /// nothing showing.
    static func hidden(_ panes: [Self?]) -> [Bool] {
        let collapsed = panes.map { $0?.isCollapsed() ?? false }
        return collapsed.allSatisfy(\.self) ? collapsed.map { _ in false } : collapsed
    }
}

// MARK: - Sizes of collapsed panes

extension SplitPaneSizes {
    /// The size a collapsed pane had before, and the panes' total then, which
    /// it is scaled from where the split has changed size since.
    struct Kept: Equatable {
        var size: Int
        var total: Int
        /// The pane that has the room, or `nil` for the nearest: the first
        /// asked for it back.
        var taker: Int?
    }

    /// The sizes, and what each collapsed pane had, at one moment: what a move
    /// of a divider starts from.
    struct Moment {
        var layout: Int
        var sizes: [Int]
        var collapsed: [Int: Kept]
        /// The sizes the reader had chosen then, or `nil` for a fresh start.
        var chosen: [Int]?
        var bounds: [SplitPaneBounds]
        var panes: [SplitPaneCollapse?]
        /// The cells of each pane that the divider before it and the one after
        /// it are drawn in: a box's edge that is the divider.
        var dividerCells: [(before: Int, after: Int)]
    }

    /// Where a run of key presses that move one divider one way began. The size
    /// a pane had before it was walked down to its minimum and collapsed is the
    /// one it had here, not the last cell it was left with.
    struct KeyRun {
        var divider: Int
        var forwards: Bool
        var start: Moment
    }

    /// The split as it stands.
    var moment: Moment {
        let count = sizes.count
        return Moment(
            layout: layout, sizes: sizes, collapsed: collapsed,
            chosen: chosen[Arrangement(layout: layout, count: count)],
            bounds: bounds.count == count ? bounds : Array(repeating: .free, count: count),
            panes: panes.count == count ? panes : Array(repeating: nil, count: count),
            dividerCells: dividerCells.count == count ? dividerCells : Array(repeating: (0, 0), count: count))
    }

    /// Notes what this frame found of each pane, for the dividers to move by.
    func note(bounds: [SplitPaneBounds], collapses: [SplitPaneCollapse?], joins: [SplitDividerJoin]) {
        self.bounds = bounds
        panes = collapses
        dividerCells = bounds.indices.map { index in
            (
                before: index > 0 && joins[index - 1].usesPaneAfter ? 1 : 0,
                after: index < joins.count && joins[index].usesPaneBefore ? 1 : 0
            )
        }
    }

    /// Lets go of the sizes, for the next render to work out a fresh start.
    func startAfresh() {
        sizes = []
        resolved = []
        collapsed = [:]
    }

    /// Takes up `hidden`, which panes take no room, in `reference`: a pane
    /// that opens has the size it kept, a pane that collapses keeps the one it
    /// has.
    func settle(
        _ reference: (sizes: [Int], total: Int), hidden: [Bool], bounds: [SplitPaneBounds]
    ) -> (sizes: [Int], total: Int) {
        guard hidden.indices.contains(where: { hidden[$0] != (collapsed[$0] != nil) }) else { return reference }
        var sizes = reference.sizes
        for index in sizes.indices where !hidden[index] {
            guard let kept = collapsed.removeValue(forKey: index) else { continue }
            sizes = Self.opening(index, to: kept, in: sizes, bounds: bounds)
        }
        let closing = sizes.indices.filter { hidden[$0] && collapsed[$0] == nil }
        if !closing.isEmpty {
            let open = Self.expanded(sizes, collapsed: collapsed, bounds: bounds)
            for index in closing { collapsed[index] = Self.kept(index, of: open, bounds: bounds) }
            for index in closing {
                guard let taker = Self.nearest(to: index, in: sizes, where: { !hidden[$0] }) else { continue }
                sizes[taker] += sizes[index]
                sizes[index] = 0
                Self.note(taker, takingFrom: index, in: &collapsed)
            }
        }
        return (sizes, sizes.reduce(0, +))
    }

    /// Notes in `collapsed` that pane `taker` has the room of pane `index`,
    /// and with it the room of any pane whose taker that one was.
    static func note(_ taker: Int, takingFrom index: Int, in collapsed: inout [Int: Kept]) {
        for pane in collapsed.keys where pane == index || collapsed[pane]?.taker == index {
            collapsed[pane]?.taker = taker
        }
    }

    /// What pane `index` of `sizes`, every pane open, keeps as it collapses:
    /// its size. A pane with one cell left keeps the size it starts at
    /// instead, or an even share: it was as good as gone already, and to show
    /// it again would show nothing.
    static func kept(_ index: Int, of sizes: [Int], bounds: [SplitPaneBounds]) -> Kept {
        let total = sizes.reduce(0, +)
        let size = sizes[index] > 1 ? sizes[index] : bounds[index].ideal ?? total / sizes.count
        return Kept(size: max(1, size), total: total)
    }

    /// `sizes` with every collapsed pane open: the sizes kept for when they
    /// are, in this launch and the next.
    static func expanded(_ sizes: [Int], collapsed: [Int: Kept], bounds: [SplitPaneBounds]) -> [Int] {
        guard !collapsed.isEmpty else { return sizes }
        return collapsed.sorted { $0.key < $1.key }.reduce(sizes) { open, pane in
            opening(pane.key, to: pane.value, in: open, bounds: bounds)
        }
    }

    /// `sizes` with pane `index`, which takes no room in them, at the size it
    /// `kept`, scaled to their total and inside its bounds. The pane that took
    /// its room gives it, and then those nearest, each down to its minimum, and
    /// then, for this pane's own minimum, down to a cell. It has a cell whatever
    /// they can give.
    static func opening(_ index: Int, to kept: Kept, in sizes: [Int], bounds: [SplitPaneBounds]) -> [Int] {
        let total = sizes.reduce(0, +)
        let scaled = kept.total == total ? kept.size : kept.size * total / max(1, kept.total)
        let wanted = bounds[index].clamp(max(1, scaled))
        var sizes = sizes
        func distance(_ pane: Int) -> Int { pane == kept.taker ? 0 : abs(pane - index) }
        let givers = sizes.indices.filter { sizes[$0] > 0 && $0 != index }.sorted {
            (distance($0), $1) < (distance($1), $0)
        }
        for (goal, floor) in [(wanted, { bounds[$0].minimum }), (bounds[index].minimum, { _ in 1 })]
            as [(Int, (Int) -> Int)]
        {
            for giver in givers where sizes[index] < goal {
                let given = min(goal - sizes[index], max(0, sizes[giver] - floor(giver)))
                sizes[giver] -= given
                sizes[index] += given
            }
        }
        sizes[index] = max(1, sizes[index])
        return sizes
    }

    /// The pane nearest `index` of those `showing`, the one after it before the
    /// one before it.
    private static func nearest(to index: Int, in sizes: [Int], where showing: (Int) -> Bool) -> Int? {
        sizes.indices.filter { $0 != index && showing($0) }.min {
            (abs($0 - index), $1) < (abs($1 - index), $0)
        }
    }
}
