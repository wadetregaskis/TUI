//  🖥️ TUI — A Terminal UI framework for Swift
//  CompositeTwinTests.swift
//
//  `composited(with:at:)` and `composite(with:at:)` are documented as
//  "identical in result" — one copies, one writes in place for the case the
//  copying one is quadratic in. Two implementations of one operation, which in
//  this codebase means they drift; this is what holds them together.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUITestSupport

@Suite("The two compositing paths agree")
struct CompositeTwinTests {

    private func run(_ label: String) -> AnimatedCellRun {
        AnimatedCellRun(
            offsetX: 0, offsetY: 0, width: 1, frames: [label, label + "'"], clock: .cursor)
    }

    private func region() -> HitTestRegion {
        HitTestRegion(
            offsetX: 0, offsetY: 0, width: 1, height: 1,
            handlerID: HitTestRegion.HandlerID(1), focusID: nil)
    }

    /// An overlay that draws nothing and carries everything — the case the two
    /// paths disagreed about.
    private func emptyCarrier() -> FrameBuffer {
        var carrier = FrameBuffer(lines: [])
        carrier.animatedCells = [run("a")]
        carrier.hitTestRegions = [region()]
        carrier.overlays = [
            OverlayLayer(offsetX: 0, offsetY: 0, content: FrameBuffer(lines: ["x"]))
        ]
        return carrier
    }

    @Test("A zero-size overlay's animated runs survive both paths")
    func zeroSizeOverlayKeepsItsRuns() {
        // The copying path tested for runs in its guard — "the overlay may
        // still carry its own nested layers / hit-test regions that need to be
        // lifted" — and then lifted everything except them. A dropped run is a
        // FROZEN animation, not a missing one: the loop keeps the clock alive
        // only from the runs that reach the final buffer.
        let base = FrameBuffer(lines: ["base"])
        let copied = base.composited(with: emptyCarrier(), at: (x: 2, y: 1))
        var inPlace = base
        inPlace.composite(with: emptyCarrier(), at: (x: 2, y: 1))

        #expect(copied.animatedCells.count == 1, "the copying path dropped the run")
        #expect(inPlace.animatedCells.count == 1, "the in-place path dropped the run")
        #expect(copied.animatedCells == inPlace.animatedCells, "the two paths placed it differently")
    }

    /// The copying path's guard named three payloads and its body lifted
    /// four; for a line-empty overlay whose ONLY payload is an opacity region
    /// — a faded subtree clamped to no rows — it returned `self` while the
    /// in-place twin lifted the region.
    @Test("A zero-size overlay's opacity regions survive both paths")
    func zeroSizeOverlayKeepsItsOpacityRegions() {
        var carrier = FrameBuffer(lines: [])
        carrier.opacityRegions = [OpacityRegion(offsetX: 0, offsetY: 0, width: 1, height: 1, opacity: 0.5)]
        let base = FrameBuffer(lines: ["base"])
        let copied = base.composited(with: carrier, at: (x: 2, y: 1))
        var inPlace = base
        inPlace.composite(with: carrier, at: (x: 2, y: 1))
        #expect(copied.opacityRegions == inPlace.opacityRegions)
        #expect(copied.opacityRegions == [OpacityRegion(offsetX: 2, offsetY: 1, width: 1, height: 1, opacity: 0.5)])
    }

    @Test("A zero-size overlay's regions and nested layers survive both paths")
    func zeroSizeOverlayKeepsTheRest() {
        let base = FrameBuffer(lines: ["base"])
        let copied = base.composited(with: emptyCarrier(), at: (x: 2, y: 1))
        var inPlace = base
        inPlace.composite(with: emptyCarrier(), at: (x: 2, y: 1))
        #expect(copied.hitTestRegions == inPlace.hitTestRegions)
        #expect(copied.overlays == inPlace.overlays)
    }

    @Test("An ordinary overlay lands identically through both paths")
    func drawnOverlayAgrees() {
        // The control: the paths must already agree about the common case, or
        // the assertions above would be comparing two kinds of wrong.
        var carrier = FrameBuffer(lines: ["ov"])
        carrier.animatedCells = [run("b")]
        carrier.hitTestRegions = [region()]

        let base = FrameBuffer(lines: ["base line", "second"])
        let copied = base.composited(with: carrier, at: (x: 1, y: 1))
        var inPlace = base
        inPlace.composite(with: carrier, at: (x: 1, y: 1))

        #expect(copied.lines == inPlace.lines)
        #expect(copied.animatedCells == inPlace.animatedCells)
        #expect(copied.hitTestRegions == inPlace.hitTestRegions)
    }

    /// A painted overlay — a floating surface, a pinned header — states every
    /// field it needs, so its line goes in as it is and the base's field under
    /// it is not asked for. Its runs' grounds must say the same: a run replays
    /// its frames on its ground, so a ground painted with the base's field draws
    /// a field the line does not show, and the next full frame takes it back —
    /// a flicker at the animation's rate. The in-place twin painted it (hunt
    /// 11-20, CORE1-9); the copying twin, which matches the line, did not.
    @Test("A painted overlay's runs keep their own ground through both paths")
    func paintedOverlayRunsAgree() {
        // The base states a blue field; the overlay a cell that states none,
        // as a surface on a palette whose page is the terminal's own does.
        let base = FrameBuffer(lines: ["\u{1B}[44m0123456789\u{1B}[0m"])
        var header = FrameBuffer(lines: ["\u{1B}[49mab\u{1B}[0m"])
        header.animatedCells = [run("a")]

        let copied = base.composited(with: header, at: (x: 3, y: 0), overlayIsPainted: true)
        var inPlace = base
        inPlace.composite(with: header, at: (x: 3, y: 0), overlayIsPainted: true, terminalForeground: { nil })

        #expect(copied.lines == inPlace.lines)
        #expect(copied.animatedCells == inPlace.animatedCells, "the twins grounded the painted run differently")
        let grounds = inPlace.animatedCells.compactMap(\.ground)
        #expect(!grounds.contains { $0.contains("44") }, "the run's ground took the field its line does not show")
    }

    @Test("Negative composite offsets clip overlay runs and align their ground across both paths")
    func negativeOffsetClipsRunsAndAlignsGround() throws {
        let base = FrameBuffer(lines: ["\u{1B}[41ma\u{1B}[44mb\u{1B}[0m"])

        var offTop = FrameBuffer(lines: ["xy"])
        offTop.animatedCells = [run("a")]
        let copiedTop = base.composited(with: offTop, at: (x: 0, y: -1))
        var inPlaceTop = base
        inPlaceTop.composite(with: offTop, at: (x: 0, y: -1))
        #expect(copiedTop.animatedCells.isEmpty)
        #expect(inPlaceTop.animatedCells.isEmpty)

        var offTopCarrier = emptyCarrier()
        offTopCarrier.animatedCells = [
            AnimatedCellRun(offsetX: 0, offsetY: 0, width: 2, frames: ["uv", "UV"], clock: .cursor)
        ]
        #expect(base.composited(with: offTopCarrier, at: (x: 0, y: -1)).animatedCells.isEmpty)
        var clippedCarrier = base
        clippedCarrier.composite(with: offTopCarrier, at: (x: -1, y: 0))
        try #require(clippedCarrier.animatedCells.count == 1)
        #expect(clippedCarrier.animatedCells[0].offsetX == 0)
        #expect(clippedCarrier.animatedCells[0].width == 1)
        #expect(clippedCarrier.animatedCells[0].frames == ["v", "V"])

        var shifted = FrameBuffer(lines: ["  "])
        shifted.animatedCells = [
            AnimatedCellRun(offsetX: 0, offsetY: 0, width: 2, frames: ["uv", "UV"], clock: .cursor)
        ]
        let copiedShifted = base.composited(with: shifted, at: (x: -1, y: 0))
        var inPlaceShifted = base
        inPlaceShifted.composite(with: shifted, at: (x: -1, y: 0))
        #expect(copiedShifted.animatedCells == inPlaceShifted.animatedCells)
        let kept = try #require(copiedShifted.animatedCells.first)
        #expect(kept.offsetX == 0)
        #expect(kept.width == 1)
        #expect(kept.frames == ["v", "V"])
        #expect(kept.ground?.contains("\u{1B}[41m") == true, "ground: \(String(describing: kept.ground))")
        #expect(kept.ground?.contains("\u{1B}[44m") != true, "ground: \(String(describing: kept.ground))")

        var staticTail = FrameBuffer(lines: ["  "])
        staticTail.animatedCells = [
            AnimatedCellRun(offsetX: 0, offsetY: 0, width: 2, frames: ["uS", "US"], clock: .cursor)
        ]
        #expect(base.composited(with: staticTail, at: (x: -1, y: 0)).animatedCells.isEmpty)
        var inPlaceStatic = base
        inPlaceStatic.composite(with: staticTail, at: (x: -1, y: 0))
        #expect(inPlaceStatic.animatedCells.isEmpty)
    }
}

@Suite("Compositing punches what the overlay covers")
struct CompositePunchTests {

    private func spinner(atX x: Int, y: Int = 0) -> AnimatedCellRun {
        AnimatedCellRun(offsetX: x, offsetY: y, width: 3, frames: ["abc", "def"], clock: .cursor)
    }

    @Test("A run wholly under the overlay's footprint is dropped, through both paths")
    func coveredRunsAreDropped() {
        // A run replays its cells over whatever is on screen: left in the
        // buffer, a spinner under a freshly-opened popover repaints itself
        // THROUGH the popup within one tick. The modal presenter cleared base
        // runs by hand for exactly this; the compositors now cover every
        // overlap — menus, popovers, toasts, ZStack siblings.
        var base = FrameBuffer(lines: ["0123456789"])
        base.animatedCells = [spinner(atX: 2)]
        let popup = FrameBuffer(lines: ["XXXXX"])

        let copied = base.composited(with: popup, at: (x: 1, y: 0))
        #expect(copied.animatedCells.isEmpty, "the copying path replayed a covered run")

        var inPlace = base
        inPlace.composite(with: popup, at: (x: 1, y: 0))
        #expect(inPlace.animatedCells.isEmpty, "the in-place path replayed a covered run")
    }

    @Test("A partly covered run keeps the part still on screen, through both paths")
    func partlyCoveredRunsAreCut() {
        // Dropping it whole was the first design, on the grounds that half a
        // frozen spinner beats half a spinner drawn over a menu. What that
        // costs is a dialog centred over a page: it lands in the MIDDLE of the
        // rows either side of it, so every run on those rows was partly
        // covered and every one of them went — which is what left the dimmed
        // page behind a sheet moving only when something else caused a render.
        var base = FrameBuffer(lines: ["0123456789"])
        base.animatedCells = [spinner(atX: 2)]  // columns 2…4
        let popup = FrameBuffer(lines: ["XXXX"])  // columns 3…6

        let copied = base.composited(with: popup, at: (x: 3, y: 0))
        #expect(copied.animatedCells.count == 1)
        let kept = copied.animatedCells.first
        #expect(kept?.offsetX == 2)
        #expect(kept?.width == 1)
        #expect(kept?.frames == ["a", "d"], "the cut took the wrong cells")

        var inPlace = base
        inPlace.composite(with: popup, at: (x: 3, y: 0))
        #expect(inPlace.animatedCells == copied.animatedCells, "the twins disagree about the cut")
    }

    @Test("A cut leaving nothing that moves is dropped rather than kept still")
    func staticRemaindersAreDropped() {
        // A still run is not a cheap animation, it is an open clock: the loop
        // keeps waking for a picture that cannot change.
        var base = FrameBuffer(lines: ["0123456789"])
        base.animatedCells = [
            AnimatedCellRun(offsetX: 2, offsetY: 0, width: 3, frames: ["abc", "abd"], clock: .cursor)
        ]
        let popup = FrameBuffer(lines: ["X"])
        // Covers only column 4 — the one cell the two frames disagree about.
        #expect(base.composited(with: popup, at: (x: 4, y: 0)).animatedCells.isEmpty)
    }

    @Test("A run beside the footprint survives, and rows are respected")
    func uncoveredRunsSurvive() {
        var base = FrameBuffer(lines: ["0123456789", "0123456789"])
        base.animatedCells = [spinner(atX: 0), spinner(atX: 0, y: 1)]
        let popup = FrameBuffer(lines: ["XX"])

        // Covers columns 4-5 of row 0: neither run overlaps it, so both are
        // kept as they were rather than re-derived.
        let beside = base.composited(with: popup, at: (x: 4, y: 0))
        #expect(beside.animatedCells == base.animatedCells)

        // Covers columns 0-1 of row 1 only: the row-0 run is untouched, and
        // the row-1 run keeps its last cell.
        let below = base.composited(with: popup, at: (x: 0, y: 1))
        #expect(below.animatedCells.count == 2)
        #expect(below.animatedCells.first == base.animatedCells[0])
        #expect(below.animatedCells.last?.offsetY == 1)
        #expect(below.animatedCells.last?.offsetX == 2)
        #expect(below.animatedCells.last?.width == 1)
    }

    @Test("A pending opacity region is punched identically through both paths")
    func regionPunchTwinsAgree() {
        var base = FrameBuffer(lines: ["0123456789"])
        base.opacityRegions = [
            OpacityRegion(offsetX: 0, offsetY: 0, width: 10, height: 1, opacity: 0.5)
        ]
        let popup = FrameBuffer(lines: ["XXXX"])

        let copied = base.composited(with: popup, at: (x: 3, y: 0))
        var inPlace = base
        inPlace.composite(with: popup, at: (x: 3, y: 0))
        #expect(copied.opacityRegions == inPlace.opacityRegions)
        #expect(copied.opacityRegions.count == 2)
    }
}
