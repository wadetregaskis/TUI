//  🖥️ TUI — A Terminal UI framework for Swift
//  OverlayRowReuseTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

import TUIChrome
@testable import TUICore
@testable import TUIFoundation
@testable import TUIStyling
@testable import TUITestSupport

/// ``OverlayRowReuse``: the overlay compositing's page resolution and veils answer
/// an unchanged row with what they made of it last time, and draw exactly what a
/// fresh compositing draws, whatever the layers over them do.
@MainActor
@Suite("Overlay row reuse")
struct OverlayRowReuseTests {

    private let width = 24
    private let height = 6

    /// A page of `height` rows, a faded label on its first and a translucent field
    /// on its third, with `layers` pending over it.
    private func page(label: String = "faded", row4: String = "row four", layers: [OverlayLayer]) -> FrameBuffer {
        var lines = (0..<height).map { "row \($0)" }
        lines[0] = ANSIRenderer.colorize(label, foreground: .rgb(40, 200, 40))
        lines[2] = ANSIRenderer.colorize("field", foreground: .rgb(200, 40, 40), background: .rgb(20, 20, 200))
        lines[4] = ANSIRenderer.colorize(row4, foreground: .rgb(200, 200, 40))
        var buffer = FrameBuffer(lines: lines)
        buffer.opacityRegions = [
            OpacityRegion(offsetX: 0, offsetY: 0, width: 5, height: 1, opacity: 0.5),
            OpacityRegion(offsetX: 0, offsetY: 2, width: 5, height: 1, opacity: 1, fieldOpacity: 0.3),
        ]
        buffer.overlays = layers
        return buffer
    }

    /// A modal (a sheet) at `x`, `y` from the centre, dimming what is below it.
    private func sheet(x: Int = 0, y: Int = 0, text: String = "sheet") -> OverlayLayer {
        OverlayLayer(
            offsetX: x, offsetY: y, content: FrameBuffer(lines: [text, "body"]), level: .modal, centered: true,
            dimsBackground: true)
    }

    /// An alert, dimming the sheet and the page below it.
    private func alert(text: String = "alert") -> OverlayLayer {
        OverlayLayer(
            offsetX: 0, offsetY: 0, content: FrameBuffer(lines: [text]), level: .alert, centered: true,
            dimsBackground: true)
    }

    private func composited(_ buffer: FrameBuffer, _ palette: any Palette, _ rows: OverlayRowReuse?) -> [String] {
        buffer.compositingOverlays(maxWidth: width, maxHeight: height, palette: palette, images: nil, reusing: rows)
            .lines
    }

    @Test("Frames composited through the reuse match fresh ones, as the page and its layers change")
    func reusedFramesMatchFreshOnes() {
        let palette = makeRenderContext(width: width, height: height).environment.palette
        let other: any Palette = SystemPalette(.amber)
        let rows = OverlayRowReuse()
        let frames: [(FrameBuffer, any Palette)] = [
            (page(layers: [sheet()]), palette),
            (page(layers: [sheet()]), palette),
            // The page changes under the sheet, one row and then another.
            (page(label: "fadeD", layers: [sheet()]), palette),
            (page(label: "fadeD", row4: "row 4!", layers: [sheet()]), palette),
            // The sheet moves, and its content changes.
            (page(label: "fadeD", layers: [sheet(x: 2, y: 1)]), palette),
            (page(label: "fadeD", layers: [sheet(x: 2, y: 1, text: "sheeT")]), palette),
            // An alert over the sheet: a second veil, over the first and the sheet.
            (page(label: "fadeD", layers: [sheet(), alert()]), palette),
            (page(label: "fadeD", layers: [sheet(), alert()]), palette),
            (page(label: "fadeD", layers: [sheet(), alert(text: "alerT")]), palette),
            // Back to the sheet alone, then to another palette: another scrim.
            (page(label: "fadeD", layers: [sheet()]), palette),
            (page(label: "fadeD", layers: [sheet()]), other),
            (page(label: "fadeD", layers: [sheet()]), other),
            // And nothing over the page at all.
            (page(layers: []), palette),
            (page(layers: [sheet()]), palette),
        ]
        for (index, (buffer, palette)) in frames.enumerated() {
            #expect(composited(buffer, palette, rows) == composited(buffer, palette, nil), "frame \(index)")
        }
    }

    @Test("A veil through the reuse draws what a fresh one draws, as its scrim alone changes")
    func reusedVeilsFollowTheScrim() {
        let palette = makeRenderContext(width: width, height: height).environment.palette
        let buffer = page(layers: []).resolvingOpacity(surface: .rgb(0, 0, 0), palette: palette)
        let reuse = OpacityRowReuse()
        let scrims: [Color] = [.rgb(10, 10, 10), .rgb(10, 10, 10), .rgb(90, 20, 20), .rgb(90, 20, 20), .rgb(10, 10, 10)]
        for (index, scrim) in scrims.enumerated() {
            let fresh = buffer.veiledAsBackdrop(by: scrim, surface: .rgb(0, 0, 0), palette: palette, images: nil)
            let reused = buffer.veiledAsBackdrop(
                by: scrim, surface: .rgb(0, 0, 0), palette: palette, images: nil, reusing: reuse)
            #expect(reused.lines == fresh.lines, "frame \(index)")
        }
    }

    @Test("A veil rewrites only the rows that changed since it last drew them")
    func veilRewritesOnlyChangedRows() {
        let reuse = OpacityRowReuse()
        let inputs = OpacityRowReuse.Inputs(
            surface: .rgb(0, 0, 0), defaultForeground: .rgb(255, 255, 255), statingTheSurface: false,
            fillingStatedTerminalField: false, scrim: .rgb(10, 10, 10))
        func rewrites(_ lines: [String], under inputs: OpacityRowReuse.Inputs) -> [String] {
            var asked: [String] = []
            var rewritten = lines
            reuse.rewritingEvery(&rewritten, under: inputs) { line in
                asked.append(line)
                return line + "!"
            }
            #expect(rewritten == lines.map { $0 + "!" })
            return asked
        }
        #expect(rewrites(["a", "b", "c"], under: inputs) == ["a", "b", "c"])
        #expect(rewrites(["a", "b", "c"], under: inputs).isEmpty)
        #expect(rewrites(["a", "B", "c"], under: inputs) == ["B"])
        // Another scrim: every row.
        var other = inputs
        other.scrim = .rgb(200, 200, 200)
        #expect(rewrites(["a", "B", "c"], under: other) == ["a", "B", "c"])
        // A row drawing a picture is never kept.
        let picture = String(Character(Unicode.Scalar.terminalImagePlaceholder)) + "pic"
        #expect(rewrites(["a", picture], under: other) == [picture])
        #expect(rewrites(["a", picture], under: other) == [picture])
    }

    @Test("Each veil of a frame keeps its own rows")
    func veilsAreKeptApart() {
        let rows = OverlayRowReuse()
        let first = rows.veil(0)
        #expect(rows.veil(1) !== first)
        #expect(rows.veil(0) === first)
        #expect(rows.resolution !== rows.veil(0))
        let firstSplice = rows.splice(0)
        #expect(rows.splice(1) !== firstSplice)
        #expect(rows.splice(0) === firstSplice)
        #expect(rows.splice(OverlayRowReuse.keptSplices) == nil)
    }

    /// A layer that does not dim the page (a popover) at `x`, `y`, `rows` tall.
    private func popover(x: Int, y: Int = 1, text: String = "pop", rows: Int = 2) -> OverlayLayer {
        OverlayLayer(
            offsetX: x, offsetY: y, content: FrameBuffer(lines: [text] + Array(repeating: "body", count: rows - 1)),
            level: .popover)
    }

    /// Every input of a splice's row, each changed alone: the column (the popover
    /// moved across, its rows and lines the same), the width the rows are padded
    /// to (a page row grew, the popover's rows untouched), the layer's line (its
    /// text changed, as wide and wider: the first keeps the cut, the second must
    /// not), the page's line under it, and the layer reaching a row it did not. Each frame must be the one a fresh compositing draws: take any of
    /// them out of the splice's key and a kept row is served stale.
    @Test("A layer's splice through the reuse draws what a fresh one draws, as each of its inputs changes")
    func reusedSplicesFollowEveryInput() {
        let palette = makeRenderContext(width: width, height: height).environment.palette
        let rows = OverlayRowReuse()
        let frames: [FrameBuffer] = [
            page(layers: [popover(x: 1)]),
            page(layers: [popover(x: 1)]),
            // Across alone: the same rows, the same lines, another column.
            page(layers: [popover(x: 3)]),
            // A row of the page grows past the others: every row is padded wider.
            page(row4: "row four, and longer", layers: [popover(x: 3)]),
            page(row4: "row four, and longer", layers: [popover(x: 3)]),
            // The layer's text, as wide and then wider, and the page's line under it.
            page(row4: "row four, and longer", layers: [popover(x: 3, text: "poP")]),
            page(row4: "row four, and longer", layers: [popover(x: 3, text: "popover")]),
            page(row4: "row four, and longer", layers: [popover(x: 3, text: "poP")]),
            page(label: "fadeD", row4: "row four, and longer", layers: [popover(x: 3, y: 0, text: "poP")]),
            // Taller: it reaches a row it did not.
            page(label: "fadeD", layers: [popover(x: 3, y: 0, text: "poP", rows: 4)]),
            // Two layers, then the second alone in the first's place.
            page(layers: [popover(x: 1), sheet()]),
            page(layers: [sheet()]),
            page(layers: [sheet(x: 1)]),
        ]
        for (index, buffer) in frames.enumerated() {
            #expect(composited(buffer, palette, rows) == composited(buffer, palette, nil), "frame \(index)")
        }
    }

    @Test("A splice cuts only the rows whose line or layer width changed, never a picture's, and keeps no layer line")
    func spliceCutsOnlyChangedRows() {
        let reuse = OpacityRowReuse()
        let inputs = OpacityRowReuse.Inputs(
            surface: .rgb(0, 0, 0), defaultForeground: .rgb(255, 255, 255), statingTheSurface: true,
            fillingStatedTerminalField: false, splice: OpacityRowReuse.Splice(column: 1, width: 8))
        // The pieces name what they were cut from, so a row joined from stale ones
        // shows it.
        func cut(_ line: String, _ width: Int?) -> OverlayRowPieces {
            OverlayRowPieces(head: line + "<", tail: width.map { ">\($0)" })
        }
        func cuts(_ lines: [String], layer: [String?]) -> [String] {
            var asked: [String] = []
            var composed = lines
            reuse.splicing(
                &composed, layer: { layer[$0] }, under: inputs,
                with: { line, width in
                    asked.append(line)
                    return cut(line, width)
                })
            let fresh = lines.indices.map {
                cut(lines[$0], layer[$0]?.strippedLength).joined(around: layer[$0] ?? "")
            }
            #expect(composed == fresh)
            return asked
        }
        #expect(cuts(["a", "b", "c"], layer: [nil, "x", nil]) == ["a", "b", "c"])
        #expect(cuts(["a", "b", "c"], layer: [nil, "x", nil]).isEmpty)
        // The layer draws something else as wide: every cut is kept, the new line
        // joined into it.
        #expect(cuts(["a", "b", "c"], layer: [nil, "y", nil]).isEmpty)
        // Wider on one row, and on a row it was not on.
        #expect(cuts(["a", "b", "c"], layer: [nil, "yy", "y"]) == ["b", "c"])
        // The row's own line.
        #expect(cuts(["a", "B", "c"], layer: [nil, "yy", "y"]) == ["B"])
        // A row drawing a picture is cut every time; one under a picture of the
        // layer's is not, as nothing of the layer's line is kept.
        let picture = String(Character(Unicode.Scalar.terminalImagePlaceholder)) + "p"
        #expect(cuts(["a", picture, "c"], layer: [nil, "yy", "y"]) == [picture])
        #expect(cuts(["a", picture, "c"], layer: [nil, "yy", "y"]) == [picture])
        #expect(cuts(["a", picture, "c"], layer: [nil, "yy", "y" + picture]) == [picture, "c"])
        #expect(cuts(["a", picture, "c"], layer: [nil, "yy", "y" + picture]) == [picture])
    }

    @Test("A floating layer's resolution reuses unchanged rows over a destination and drops pictures and cycles")
    func floatingLayerResolutionReusesUnchangedRows() {
        let reuse = OpacityRowReuse()
        let claims = [OpacityRegion(offsetX: 0, offsetY: 0, width: 6, height: 3, opacity: 0.5)]
        let inputs = OpacityRowReuse.Inputs(
            surface: .rgb(0, 0, 0), defaultForeground: .rgb(255, 255, 255), statingTheSurface: true,
            fillingStatedTerminalField: true, destinationShift: 2)
        func resolve(_ lines: [String], behind: [String], under inputs: OpacityRowReuse.Inputs, claims: [OpacityRegion]) -> [Int] {
            var asked: [Int] = []
            var out = lines
            reuse.rebuildOverDestination(
                &out, behind: { behind[$0] }, claims: claims, under: inputs, images: nil,
                with: { row, line, _ in
                    asked.append(row)
                    return line + "|" + behind[row]
                })
            #expect(out == lines.indices.map { lines[$0] + "|" + behind[$0] })
            return asked
        }
        #expect(resolve(["a", "b", "c"], behind: ["x", "y", "z"], under: inputs, claims: claims) == [0, 1, 2])
        #expect(resolve(["a", "b", "c"], behind: ["x", "y", "z"], under: inputs, claims: claims).isEmpty)
        // Changing one destination row rebuilds only that row.
        #expect(resolve(["a", "b", "c"], behind: ["x", "Y", "z"], under: inputs, claims: claims) == [1])
        // Changing the horizontal shift invalidates all rows.
        var shifted = inputs
        shifted.destinationShift = 3
        #expect(resolve(["a", "b", "c"], behind: ["x", "Y", "z"], under: shifted, claims: claims) == [0, 1, 2])
        // A picture in the destination behind a row prevents caching that row.
        let picture = String(Character(Unicode.Scalar.terminalImagePlaceholder)) + "p"
        #expect(resolve(["a", "b", "c"], behind: ["x", picture, "z"], under: shifted, claims: claims) == [1])
        #expect(resolve(["a", "b", "c"], behind: ["x", picture, "z"], under: shifted, claims: claims) == [1])
        // A cycling fade is never cached.
        var cycling = OpacityRegion(offsetX: 0, offsetY: 2, width: 6, height: 1, opacity: 0.5)
        cycling.cycle = OpacityCycle(phases: [0.5, 1.0], clock: .content)
        let cycleClaims = [OpacityRegion(offsetX: 0, offsetY: 0, width: 6, height: 2, opacity: 0.5), cycling]
        #expect(resolve(["a", "b", "c"], behind: ["x", "y", "z"], under: shifted, claims: cycleClaims) == [0, 1, 2])
        #expect(resolve(["a", "b", "c"], behind: ["x", "y", "z"], under: shifted, claims: cycleClaims) == [2])
    }

    @Test("Floating translucent overlay compositing through OverlayRowReuse matches fresh frames")
    func floatingTranslucentOverlayMatchesFresh() {
        let palette = makeRenderContext(width: 24, height: 40).environment.palette
        let rows = OverlayRowReuse()
        #expect(rows.layerResolution(0) !== rows.splice(0))
        #expect(rows.layerResolution(OverlayRowReuse.keptSplices) == nil)

        func frame(row10: String, overlayRow: String, isOpaque: Bool) -> FrameBuffer {
            var bg = (0..<40).map { "bg-\($0)     " }
            bg[10] = row10
            var fg = (0..<30).map { "fg-\($0) " }
            fg[5] = overlayRow
            var panel = FrameBuffer(lines: fg)
            panel.opacityRegions = [OpacityRegion(offsetX: 0, offsetY: 0, width: 6, height: 30, opacity: 0.5)]
            var page = FrameBuffer(lines: bg)
            page.overlays = [OverlayLayer(offsetX: 2, offsetY: 4, content: panel, level: .popover, isOpaque: isOpaque)]
            return page
        }
        let cases: [(String, String, Bool)] = [
            ("bg-10     ", "fg-5 ", false),
            ("bg-10     ", "fg-5 ", false),
            ("BG-10!    ", "fg-5 ", false),
            ("BG-10!    ", "FG-5!", false),
            ("BG-10!    ", "FG-5!", true),
            ("bg-10?    ", "FG-5!", true),
        ]
        for (index, (r10, ov, isOpaque)) in cases.enumerated() {
            let buffer = frame(row10: r10, overlayRow: ov, isOpaque: isOpaque)
            #expect(
                buffer.compositingOverlays(maxWidth: 24, maxHeight: 40, palette: palette, images: nil, reusing: rows).lines
                    == buffer.compositingOverlays(maxWidth: 24, maxHeight: 40, palette: palette, images: nil, reusing: nil).lines,
                "case \(index)")
        }
    }
}
