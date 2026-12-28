//  🖥️ TUI — A Terminal UI framework for Swift
//  LayerCompositeKeep.swift
//
//  The composites of an `.overlay`'s or a `.background`'s two layers, kept
//  from one frame to the next while a `TimelineView` is live, so that an entry
//  of a timeline drawn in one does not composite the view it is drawn with
//  again when neither layer changed.
//
//  No buffer above a live timeline can be kept (its render asks for the wake of
//  its next entry, which no memo replays), so the layer modifier the timeline
//  is drawn in is walked at every entry. Its base is served from its own memo
//  and its layer, the timeline, draws its content; and then the two were
//  composited again: under a `Color.clear` the board's every cell was settled
//  against the clear layer's claim and resolved, 75% of each frame of Stress's
//  `timeline-beside`, for the picture the last entry made.
//
//  A composite is a function of what it composites: the two buffers, where the
//  layer lands, and what the environment says about spending claims (the
//  palette, linear light, the image store). The process-wide inputs it reads
//  besides (the colour depth, the terminal's reported colours, the graphics
//  protocols) clear the render cache when they move, and this with it. So a
//  composite is kept with all of its inputs, and served only when every one
//  compares equal: no clear ever has to find it, and none could make it stale.
//
//  Not kept: a composite that asked for a wake (a run of one layer that shows
//  through the other turns), which a serve would not ask again; and one that
//  may have touched the image store (a claim that frosts, a picture under a
//  claim, with a store to draw its faded copy into), whose registrations a
//  serve would not make.
//
//  A `ZStack`'s layers are one composite too, of all of them at once on a blank
//  canvas, and are kept the same way: a launcher tile's preview, a picture with
//  its loop's `TimelineView` beside it in a `ZStack`, was composited again at
//  every entry of the loop and at every entry of the other tiles' loops, 7% of
//  a frame of Stress's `timeline-tiles`, though only one picture had moved.
//
//  An `.offset` view's drawing moved past its slot is kept the same way: cut
//  into the parts of each line it paints, which is a read of every line's
//  bytes, it was cut again at every walk for the picture it had cut the walk
//  before. A launcher's card, its preview `.offset` into its border, is drawn
//  at every walk of every frame, by the screen's walk, the walk after the
//  previews' clock moved and the focus walk, and its preview moves at most
//  once among them.
//
//  Two composites a place, the last two made there: a windowed stack's row the
//  focus walk looks at (`StackFocusReach.swift`) is drawn twice in a walk, once
//  for the walk and once on screen, and the walk's drawing has no geometry
//  markers (it has no mouse to answer), so its layers are not the screen's.
//  Kept one a place, each drawing put the other's out, and neither was ever
//  served: a launcher's row of cards, the one under the focused card, was
//  composited twice at every entry of its previews' clock.
//
//  Only while a timeline asked for a wake this pass or the last, and only while
//  `FrameBodyKeep` is on: `TUI_KEEP_TIMELINE_ANCESTORS=0` turns this off with
//  it. A page with no live timeline composites as it did, beyond one load.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUICore
import TUIStyling

/// The layer composites kept across frames while a timeline is live.
/// Main-actor only, as the cache's tables are.
package final class LayerCompositeKeep {
    /// What it has done: what the tests read.
    package struct Counts: Equatable {
        /// Composites made while a timeline was live, kept or not.
        package var composited = 0
        /// Composites kept.
        package var kept = 0
        /// Composites served.
        package var served = 0
    }

    package var counts = Counts()

    /// Which way the layer goes: over the base or under it; or, for a stack's
    /// layers, each over the one before on a blank canvas of this size, a layer
    /// past its edges drawn past them where `splitsOverhang`
    /// (`FrameBuffer.layered`).
    package enum Direction: Equatable {
        case over
        case under
        case stacked(width: Int, height: Int, splitsOverhang: Bool)
        /// One picture, an `.offset` view's drawing, moved past its slot by
        /// where it lands (`FrameBuffer.drawnDisplaced`).
        case displaced
    }

    /// One picture a composite is made of, and where it lands.
    package struct Placed {
        package let buffer: FrameBuffer
        package let x: Int
        package let y: Int

        package init(_ buffer: FrameBuffer, x: Int, y: Int) {
            self.buffer = buffer
            self.x = x
            self.y = y
        }
    }

    /// Everything a composite is made from.
    package struct Inputs {
        package let direction: Direction
        /// The pictures composited, each where it lands: the base at the
        /// origin, then the layer inside the base's frame; or a stack's layers
        /// in the order they are drawn.
        package let placed: [Placed]
        package let palette: any Palette
        package let linearLight: Bool
        /// The image store, compared by identity.
        package let images: AnyObject?

        package init(
            _ direction: Direction, layer: FrameBuffer, at offset: (x: Int, y: Int), base: FrameBuffer,
            palette: any Palette, linearLight: Bool, images: AnyObject?
        ) {
            self.direction = direction
            self.placed = [Placed(base, x: 0, y: 0), Placed(layer, x: offset.x, y: offset.y)]
            self.palette = palette
            self.linearLight = linearLight
            self.images = images
        }

        /// A stack's layers, drawn in order on a canvas `direction` sizes.
        package init(
            _ direction: Direction, placed: [Placed], palette: any Palette, linearLight: Bool, images: AnyObject?
        ) {
            self.direction = direction
            self.placed = placed
            self.palette = palette
            self.linearLight = linearLight
            self.images = images
        }

        /// Whether these make the composite `other` makes.
        func makesTheSameComposite(as other: Self) -> Bool {
            guard direction == other.direction, placed.count == other.placed.count, linearLight == other.linearLight,
                images === other.images
            else { return false }
            for (mine, theirs) in zip(placed, other.placed) {
                guard mine.x == theirs.x, mine.y == theirs.y, LayerCompositeKeep.same(mine.buffer, theirs.buffer)
                else { return false }
            }
            return palette.isSamePalette(as: other.palette)
        }
    }

    /// One composite and what it was made from.
    private struct Kept {
        let inputs: Inputs
        let result: FrameBuffer
        /// The pass it was last kept or served in: one neither in a pass is gone.
        var pass: Int
    }

    /// The composites kept at one place: the last made there, and the one
    /// before it where its inputs were not the last's.
    private struct Place {
        var latest: Kept
        var earlier: Kept?
    }

    /// Per-slot row-reuse stores for in-tree translucent composites, typed as
    /// `AnyObject` because `TUIFoundation`'s `OpacityRowReuse` lives above `TUIView`.
    private struct RowReusePlace {
        var pass: Int
        var stores: [AnyObject]
    }

    private var table: [Int: Place] = [:]
    private var rowReuses: [Int: RowReusePlace] = [:]

    /// Cap on sub-layer row-reuse stores retained per composite slot: each keeps every row of its layer, and
    /// a composite can draw hundreds of small layers, whose rows one past these makes afresh.
    package static let maxRowReusesPerSlot = 8

    private var pass = 0

    /// How many composites are kept, for a census of the caches.
    package var count: Int { table.values.reduce(0) { $0 + ($1.earlier == nil ? 1 : 2) } }

    /// How many composite slots hold row-reuse stores, for testing pruning.
    package var rowReuseSlotCount: Int { rowReuses.count }

    package init() {}

    /// Starts a pass: what the pass before neither kept nor served is no
    /// longer drawn, or no longer drawn beside a live timeline.
    func beginPass() {
        pass &+= 1
        let cutoff = pass - 1
        if !table.isEmpty {
            var changed: [(slot: Int, place: Place?)] = []
            for (slot, place) in table where place.latest.pass < cutoff || (place.earlier?.pass ?? cutoff) < cutoff {
                // What is left of the place: the one of its two still drawn, as its latest.
                let left = [place.latest, place.earlier].compactMap { $0 }.filter { $0.pass >= cutoff }
                changed.append((slot, left.first.map { Place(latest: $0, earlier: left.dropFirst().first) }))
            }
            for (slot, place) in changed {
                table[slot] = place
            }
        }
        if !rowReuses.isEmpty {
            let staleSlots = rowReuses.compactMap { slot, place in place.pass < cutoff ? slot : nil }
            for slot in staleSlots {
                rowReuses.removeValue(forKey: slot)
            }
        }
    }

    /// Drops everything kept.
    func dropAll() {
        table.removeAll()
        rowReuses.removeAll()
    }

    /// Returns the `index`th row-reuse store for `slot` (creating it with `make`
    /// if needed), or `nil` past ``maxRowReusesPerSlot``. `index` counts a composite's layers up from 0.
    package func rowReuse(at slot: Int, index: Int, make: () -> AnyObject) -> AnyObject? {
        guard index < Self.maxRowReusesPerSlot else { return nil }
        var place = rowReuses[slot] ?? RowReusePlace(pass: pass, stores: [])
        place.pass = pass
        while place.stores.count <= index {
            place.stores.append(make())
        }
        rowReuses[slot] = place
        return place.stores[index]
    }

    /// The composite kept at `slot` of exactly these inputs, or `nil`.
    package func served(at slot: Int, _ inputs: Inputs) -> FrameBuffer? {
        guard var place = table[slot] else { return nil }
        if place.latest.inputs.makesTheSameComposite(as: inputs) {
            place.latest.pass = pass
        } else if let earlier = place.earlier, earlier.inputs.makesTheSameComposite(as: inputs) {
            place.earlier = place.latest
            place.latest = earlier
            place.latest.pass = pass
        } else {
            return nil
        }
        table[slot] = place
        if rowReuses[slot] != nil { rowReuses[slot]?.pass = pass }
        counts.served &+= 1
        return place.latest.result
    }

    /// Keeps `result`, the composite of `inputs`, at `slot`: the place's latest,
    /// with the one it puts out kept beside it as the earlier.
    package func keep(_ result: FrameBuffer, at slot: Int, _ inputs: Inputs) {
        counts.kept &+= 1
        let kept = Kept(inputs: inputs, result: result, pass: pass)
        table[slot] = Place(latest: kept, earlier: table[slot]?.latest)
    }

    /// Whether two buffers are one input to a composite: equal as buffers are
    /// (their lines, layers, hit regions, runs and claims), and equal in the
    /// hints a composite takes a path by too, which `==` leaves out.
    fileprivate static func same(_ lhs: FrameBuffer, _ rhs: FrameBuffer) -> Bool {
        lhs.width == rhs.width && lhs.linesAreUniformWidth == rhs.linesAreUniformWidth
            && lhs.overlaysAreFreeOfOverflow == rhs.overlaysAreFreeOfOverflow && lhs.lineWidths == rhs.lineWidths
            && lhs == rhs
    }
}
