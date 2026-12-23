//  🖥️ TUI — A Terminal UI framework for Swift
//  OverlayPlacementTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore

@MainActor
@Suite("Overlay placement")
struct OverlayPlacementTests {
    /// A `height`-row popup whose rows are labelled `item0…` so the test can tell
    /// which rows survived clamping.
    private func popup(width: Int, height: Int) -> FrameBuffer {
        FrameBuffer(lines: (0..<height).map {
            "item\($0)".padding(toLength: width, withPad: " ", startingAt: 0)
        })
    }

    @Test("A popover with room below stays below its anchor")
    func staysBelow() {
        let layer = OverlayLayer(
            offsetX: 2, offsetY: 5, content: popup(width: 8, height: 4),
            level: .popover, anchorHeight: 1)
        let placed = layer.placed(maxWidth: 40, maxHeight: 24)
        #expect(placed.y == 5, "stays below at its anchor offset: \(placed.y)")
        #expect(placed.x == 2)
    }

    @Test("A popover with no room below flips above its anchor")
    func flipsAbove() {
        // Anchor's popup at y=21, height 4, screen 24 → 21+4 overflows, so flip
        // above: 21 − anchorHeight(1) − height(4) = 16.
        let layer = OverlayLayer(
            offsetX: 0, offsetY: 21, content: popup(width: 8, height: 4),
            level: .popover, anchorHeight: 1)
        let placed = layer.placed(maxWidth: 40, maxHeight: 24)
        #expect(placed.y == 16, "flips above the anchor: \(placed.y)")
    }

    @Test("A popover taller than the screen is clamped but keeps its top rows (text shown)")
    func clampedKeepsText() {
        // The case the user flagged: even when it can't be made fully visible, the
        // menu item text must still render — i.e. the top rows survive.
        let layer = OverlayLayer(
            offsetX: 0, offsetY: 2, content: popup(width: 8, height: 40),
            level: .popover, anchorHeight: 1)
        let placed = layer.placed(maxWidth: 40, maxHeight: 10)
        #expect(placed.content.height == 10, "clamped to the screen height: \(placed.content.height)")
        #expect(placed.y == 0, "kept on screen")
        #expect(
            placed.content.lines.first?.contains("item0") == true,
            "the top row's text survives the clamp: \(placed.content.lines.first ?? "")")
    }

    @Test("A popover overflowing the right edge is nudged back on screen")
    func nudgedFromRight() {
        let layer = OverlayLayer(
            offsetX: 36, offsetY: 2, content: popup(width: 8, height: 3),
            level: .popover, anchorHeight: 1)
        let placed = layer.placed(maxWidth: 40, maxHeight: 24)
        #expect(placed.x == 32, "nudged left so it fits (40 − 8): \(placed.x)")
    }

    @Test("A centred overlay with no offset is centred")
    func centredNoOffset() {
        let layer = OverlayLayer(
            offsetX: 0, offsetY: 0, content: popup(width: 10, height: 4),
            level: .modal, centered: true)
        let placed = layer.placed(maxWidth: 40, maxHeight: 20)
        #expect(placed.x == 15)  // (40 − 10) / 2
        #expect(placed.y == 8)  // (20 − 4) / 2
    }

    @Test("A centred overlay's offset shifts it, and it clamps fully on screen")
    func centredOffsetDragsAndClamps() {
        let content = popup(width: 10, height: 4)
        // A modest drag shifts the dialog by that many cells from centre.
        let dragged = OverlayLayer(
            offsetX: 4, offsetY: -2, content: content, level: .modal, centered: true)
        let placed = dragged.placed(maxWidth: 40, maxHeight: 20)
        #expect(placed.x == 19)  // 15 + 4
        #expect(placed.y == 6)  // 8 − 2

        // A large drag can never push it off screen: it clamps to the edges.
        let farRight = OverlayLayer(
            offsetX: 999, offsetY: 999, content: content, level: .modal, centered: true)
        let clamped = farRight.placed(maxWidth: 40, maxHeight: 20)
        #expect(clamped.x == 30)  // 40 − 10, right edge flush
        #expect(clamped.y == 16)  // 20 − 4, bottom edge flush

        let farUpLeft = OverlayLayer(
            offsetX: -999, offsetY: -999, content: content, level: .modal, centered: true)
        let pinned = farUpLeft.placed(maxWidth: 40, maxHeight: 20)
        #expect(pinned.x == 0)
        #expect(pinned.y == 0)
    }

    #if !os(WASI)  // Exit tests need a child process, which WASI cannot start.
        /// A docked sheet's delta (`OverlayLayer.bottomEdgeDelta`) was `Int32.max`,
        /// and the centre was added to it before the clamp: on wasm32, where `Int`
        /// is 32 bits, every docked sheet shorter than its area trapped. The delta
        /// is `Int.max` now, so this machine's `Int` meets the same arithmetic; in
        /// a child process, because a trap would end the whole run.
        @Test("A centred overlay's offset never overflows, however far it reaches, and lands on the edge")
        func centredOffsetNeverOverflows() async {
            await #expect(processExitsWith: .success) {
                await MainActor.run {
                    let content = FrameBuffer(lines: Array(repeating: String(repeating: "x", count: 10), count: 4))
                    for (delta, edge) in [(Int.max, (x: 30, y: 16)), (Int.min, (x: 0, y: 0))] {
                        let layer = OverlayLayer(
                            offsetX: delta, offsetY: delta, content: content, level: .modal, centered: true)
                        let placed = layer.placed(maxWidth: 40, maxHeight: 20)
                        precondition(placed.x == edge.x && placed.y == edge.y, "\(delta) placed at \(placed.x),\(placed.y)")
                    }
                    let docked = OverlayLayer.dockedAtBottom(content: content, level: .modal, dimsBackground: true)
                    precondition(docked.placed(maxWidth: 40, maxHeight: 20).y == 16, "not on the bottom edge")
                }
            }
        }
    #endif

    /// The cut at the screen edge moves the CELLS, and everything riding on the
    /// buffer has to move with them. A dragged card's spinner left three
    /// columns behind replays over the cells beside the preview while the
    /// visible spinner freezes, and the fade lands on the wrong band or is
    /// dropped for naming a row the cut removed.
    @Test("A pointer-anchored overlay's payload moves with the cells it cut")
    func pointerAnchoredCutMovesThePayload() {
        var card = FrameBuffer(lines: ["ABCDEFGH", "abcdefgh"])
        // 'g' of row 1.
        card.animatedCells = [
            AnimatedCellRun(offsetX: 6, offsetY: 1, width: 1, frames: ["|", "/"], clock: .content)
        ]
        // "fg" of row 1.
        card.opacityRegions = [
            OpacityRegion(offsetX: 5, offsetY: 1, width: 2, height: 1, opacity: 0.5)
        ]
        // "efgh" of row 1.
        card.hitTestRegions = [
            HitTestRegion(
                offsetX: 4, offsetY: 1, width: 4, height: 1,
                handlerID: HitTestRegion.HandlerID(7))
        ]
        let pinned = OverlayLayer(offsetX: -3, offsetY: -1, content: card, clampsToScreen: false)
        let placed = pinned.placed(maxWidth: 20, maxHeight: 5)

        // Three columns and one row cut: "abcdefgh" becomes "defgh".
        #expect(placed.content.lines.map(\.stripped) == ["defgh"])
        #expect(placed.content.animatedCells.first?.offsetX == 3, "the run followed 'g'")
        #expect(placed.content.animatedCells.first?.offsetY == 0)
        #expect(placed.content.opacityRegions.first?.offsetX == 2, "the fade followed \"fg\"")
        #expect(placed.content.opacityRegions.first?.offsetY == 0)
        #expect(placed.content.hitTestRegions.first?.offsetX == 1)
        #expect(placed.content.hitTestRegions.first?.offsetY == 0)
    }

    /// A run whose ROW a container's clip cut away must not survive the cut.
    ///
    /// `clipped(toWidth:height:)` re-bases the layer to the CONTAINER's origin,
    /// and every container outside it then adds a positive shift — so a run left
    /// at a negative offset does not stay negative until the screen's filter sees
    /// it. At a page row of 3 a run left at -2 arrives at absolute row 1, passes
    /// the `offsetY >= 0` filter, and replays onto a row belonging to something
    /// else, having drawn nothing of itself. `placed(maxWidth:maxHeight:)` is the
    /// caller that may rely on the negative offset, because its own placement is
    /// 0 on the axis it cut; this one may not.
    @Test("A container's top clip takes the runs on the rows it cut")
    func aTopClipTakesTheRunsOnTheRowsItCut() throws {
        var content = FrameBuffer(lines: ["aaaa", "bbbb", "cccc"])
        content.animatedCells = [
            // On the first row, which the clip cuts away entirely.
            AnimatedCellRun(offsetX: 0, offsetY: 0, width: 1, frames: ["|", "/"], clock: .content),
            // On the last row, which survives — and must come out re-based.
            AnimatedCellRun(offsetX: 1, offsetY: 2, width: 1, frames: ["-", "="], clock: .content),
        ]
        let layer = OverlayLayer(offsetX: 0, offsetY: -2, content: content, isOpaque: false)

        let clipped = try #require(layer.clipped(toWidth: 4, height: 4))

        #expect(clipped.content.lines.map(\.stripped) == ["cccc"], "two rows cut")
        #expect(clipped.content.animatedCells.count == 1, "the cut rows' run went with them")
        let run = try #require(clipped.content.animatedCells.first)
        #expect(run.offsetY == 0, "the surviving run followed its row up")
        #expect(run.offsetX == 1)
        #expect(run.frames.map(\.stripped) == ["-", "="])
    }

    /// The same, on the other axis: a leading column cut cuts its runs.
    @Test("A container's leading clip cuts the runs that straddle it")
    func aLeadingClipCutsTheRunsThatStraddleIt() throws {
        var content = FrameBuffer(lines: ["abcdef"])
        content.animatedCells = [
            // Wholly left of the cut: gone with the cells it named.
            AnimatedCellRun(offsetX: 0, offsetY: 0, width: 2, frames: ["ab", "AB"], clock: .content),
            // Straddling it: cut to the three cells that survive.
            AnimatedCellRun(offsetX: 1, offsetY: 0, width: 4, frames: ["bcde", "BCDE"], clock: .content),
        ]
        let layer = OverlayLayer(offsetX: -2, offsetY: 0, content: content, isOpaque: false)

        let clipped = try #require(layer.clipped(toWidth: 6, height: 1))

        #expect(clipped.content.lines.map(\.stripped) == ["cdef"])
        #expect(clipped.content.animatedCells.count == 1, "the run left of the cut went with it")
        let run = try #require(clipped.content.animatedCells.first)
        #expect(run.offsetX == 0, "re-based: 'c' is now column 0")
        #expect(run.width == 3)
        #expect(run.frames.map(\.stripped) == ["cde", "CDE"])
    }

    /// Its lines, its width and what rides on it are the box's, wherever the
    /// box is: rows of different widths above, in and below it, styled ones
    /// and wide glyphs cut in half among them.
    @Test("A crop is its own rows' cells and no others", arguments: 0..<6, 1...4)
    func aCropIsItsOwnRowsCells(row: Int, height: Int) throws {
        let lines = [
            "plain and long enough", "\u{1B}[41mred ground\u{1B}[0m then", "日本語の行です", "ab",
            "\u{1B}[1mbold\u{1B}[0m \u{1B}[32mgreen words\u{1B}[0m", "last row of them all",
        ]
        var content = FrameBuffer(lines: lines)
        content.opacityRegions = [OpacityRegion(offsetX: 1, offsetY: 0, width: 9, height: lines.count, opacity: 0.5)]
        let layer = OverlayLayer(offsetX: 0, offsetY: 0, content: content, isOpaque: false)
        for column in 0..<8 {
            for width in 1...7 {
                let part = layer.cropped(x: column, y: row, width: width, height: height)
                let kept = lines[row..<min(row + height, lines.count)].map {
                    $0.ansiAwareCuttingLeadingColumns(column).ansiAwarePrefix(visibleCount: width)
                }
                let widest = kept.map(\.strippedLength).max() ?? 0
                guard let part else {
                    #expect(widest == 0, "column \(column)")
                    continue
                }
                #expect(part.content.lines.map(\.stripped) == kept.map(\.stripped), "column \(column), \(width) wide")
                #expect(part.content.width == widest)
                #expect((part.offsetX, part.offsetY) == (column, row))
                for region in part.content.opacityRegions {
                    #expect(region.offsetX >= 0 && region.offsetX + region.width <= widest)
                    #expect(region.offsetY == 0 && region.height == kept.count)
                }
            }
        }
    }
}
