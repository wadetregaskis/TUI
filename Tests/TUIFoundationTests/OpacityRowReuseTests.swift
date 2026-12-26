//  🖥️ TUI — A Terminal UI framework for Swift
//  OpacityRowReuseTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUIStyling
@testable import TUITestSupport
@testable import TUIView

/// ``OpacityRowReuse``: the screen root's resolution answers an unchanged row with
/// what it made of it last time, and draws exactly what a fresh one draws.
@MainActor
@Suite("Opacity row reuse")
struct OpacityRowReuseTests {

    private func palette() -> any Palette {
        makeRenderContext(width: 24, height: 4).environment.palette
    }

    /// Three rows: a faded label, a row no claim covers, and a translucent field.
    private func frame(label: String = "faded", field: String = "field") -> FrameBuffer {
        var buffer = FrameBuffer(lines: [
            ANSIRenderer.colorize(label, foreground: .rgb(40, 200, 40)),
            "plain",
            ANSIRenderer.colorize(field, foreground: .rgb(200, 40, 40), background: .rgb(20, 20, 200)),
        ])
        buffer.opacityRegions = [
            OpacityRegion(offsetX: 0, offsetY: 0, width: 5, height: 1, opacity: 0.5),
            OpacityRegion(offsetX: 0, offsetY: 2, width: 5, height: 1, opacity: 1, fieldOpacity: 0.3),
        ]
        return buffer
    }

    private let inputs = OpacityRowReuse.Inputs(
        surface: .rgb(0, 0, 0), defaultForeground: .rgb(255, 255, 255), statingTheSurface: true,
        fillingStatedTerminalField: false)

    @Test("A frame resolved through the reuse draws what a fresh resolution draws, frame after frame")
    func reusedFramesMatchFreshOnes() {
        let palette = palette()
        let reuse = OpacityRowReuse()
        let frames = [
            frame(), frame(), frame(label: "fadeD"), frame(label: "fadeD"), frame(field: "fiel!"), frame(),
        ]
        for (index, buffer) in frames.enumerated() {
            let fresh = buffer.resolvingOpacity(surface: .rgb(0, 0, 0), palette: palette, images: nil)
            let reused = buffer.resolvingOpacity(
                surface: .rgb(0, 0, 0), palette: palette, images: nil, reusing: reuse)
            #expect(reused.lines == fresh.lines, "frame \(index)")
            #expect(reused.opacityRegions.isEmpty)
        }
        // And against another surface, which every kept row was resolved without.
        let buffer = frame()
        #expect(
            buffer.resolvingOpacity(surface: .rgb(90, 0, 0), palette: palette, images: nil, reusing: reuse).lines
                == buffer.resolvingOpacity(surface: .rgb(90, 0, 0), palette: palette, images: nil).lines)
    }

    /// The rebuilds the reuse asks for, by row, over one resolution of `buffer`.
    ///
    /// - Parameters:
    ///   - images: The store a picture's row asks, if any.
    ///   - asking: Whether each rebuild asks the store about a picture's copies.
    private func rebuilds(
        of buffer: FrameBuffer, _ reuse: OpacityRowReuse, under inputs: OpacityRowReuse.Inputs? = nil,
        images: TerminalImageStore? = nil, asking: Bool = false
    ) -> [Int] {
        var asked: [Int] = []
        var lines = buffer.lines
        reuse.rebuild(&lines, claims: buffer.opacityRegions, under: inputs ?? self.inputs, images: images) { row, line, _ in
            asked.append(row)
            if asking { _ = images?.isBackdrop(1) }
            return line + "!"
        }
        return asked
    }

    @Test("Only a row whose line or claims changed is rebuilt again")
    func onlyChangedRowsAreRebuilt() {
        let reuse = OpacityRowReuse()
        #expect(rebuilds(of: frame(), reuse) == [0, 2])
        #expect(rebuilds(of: frame(), reuse).isEmpty)
        #expect(rebuilds(of: frame(label: "fadeD"), reuse) == [0])
        var moved = frame(label: "fadeD")
        moved.opacityRegions[1].fieldOpacity = 0.4
        #expect(rebuilds(of: moved, reuse) == [2])
        // Other inputs: every row.
        var other = inputs
        other.surface = .rgb(1, 2, 3)
        #expect(rebuilds(of: moved, reuse, under: other) == [0, 2])
        reuse.removeAll()
        #expect(rebuilds(of: moved, reuse, under: other) == [0, 2])
    }

    @Test("A kept row answers with what its rebuild made of it, a line left alone included")
    func keptAnswersAreTheRebuilds() {
        let reuse = OpacityRowReuse()
        let buffer = frame()
        var first = buffer.lines
        reuse.rebuild(&first, claims: buffer.opacityRegions, under: inputs, images: nil) { row, line, _ in
            row == 0 ? line + "!" : nil
        }
        var second = buffer.lines
        reuse.rebuild(&second, claims: buffer.opacityRegions, under: inputs, images: nil) { _, _, _ in "never" }
        #expect(second == first)
        #expect(second[0] == buffer.lines[0] + "!")
        #expect(second[2] == buffer.lines[2])
    }

    /// `frame()` with its first row in a fade that repeats, as drawn at `step` of it, and a
    /// run two frames long on the row, inside the fade.
    private func breathingFrame(
        step: Int, label: String = "faded", dimmest: Double = 0.2, blink: String = "F"
    ) -> FrameBuffer {
        var buffer = frame(label: label)
        let cycle = OpacityCycle(phases: [1, 0.6, dimmest, 0.6], clock: .cursor)
        buffer.opacityRegions[0].cycle = cycle
        buffer.opacityRegions[0].opacity = cycle.phase(atStep: step)
        buffer.animatedCells = [
            AnimatedCellRun(offsetX: 0, offsetY: 0, width: 1, frames: ["f", blink], clock: .cursor)
        ]
        return buffer
    }

    @Test("A repeating fade replays the frames a fresh resolution builds, whatever changed since the last")
    func reusedCyclesMatchFreshOnes() {
        let palette = palette()
        let reuse = OpacityRowReuse()
        let frames = [
            breathingFrame(step: 0), breathingFrame(step: 1), breathingFrame(step: 2, label: "fadeD"),
            breathingFrame(step: 3, label: "fadeD", dimmest: 0.4), breathingFrame(step: 3, dimmest: 0.4, blink: "G"),
            frame(), breathingFrame(step: 1),
        ]
        for (index, buffer) in frames.enumerated() {
            let fresh = buffer.resolvingOpacity(surface: .rgb(0, 0, 0), palette: palette, images: nil)
            let reused = buffer.resolvingOpacity(surface: .rgb(0, 0, 0), palette: palette, images: nil, reusing: reuse)
            #expect(reused.animatedCells == fresh.animatedCells, "frame \(index)")
            #expect(reused.animatedCells.isEmpty == buffer.animatedCells.isEmpty, "frame \(index)")
            #expect(reused.lines == fresh.lines, "frame \(index)")
        }
        let last = breathingFrame(step: 1)
        #expect(
            last.resolvingOpacity(surface: .rgb(90, 0, 0), palette: palette, images: nil, reusing: reuse).animatedCells
                == last.resolvingOpacity(surface: .rgb(90, 0, 0), palette: palette, images: nil).animatedCells)
    }

    @Test("A repeating fade's frames are built again only for a change they show, not for the instant drawn")
    func onlyChangedCyclesAreBuilt() {
        let reuse = OpacityRowReuse()
        /// Whether the fade's frames are built, for the frame `buffer`.
        func builds(_ buffer: FrameBuffer) -> Bool {
            var isBuilt = false
            reuse.beginCyclingRuns()
            _ = reuse.cyclingRuns(
                on: 0, line: buffer.lines[0], covering: [buffer.opacityRegions[0]], folding: buffer.animatedCells
            ) {
                isBuilt = true
                return []
            }
            return isBuilt
        }
        #expect(builds(breathingFrame(step: 0)))
        #expect(!builds(breathingFrame(step: 1)))
        #expect(!builds(breathingFrame(step: 2)))
        #expect(builds(breathingFrame(step: 2, label: "fadeD")))
        #expect(builds(breathingFrame(step: 2, label: "fadeD", dimmest: 0.4)))
        #expect(builds(breathingFrame(step: 2, label: "fadeD", dimmest: 0.4, blink: "G")))
        // A resolution that doesn't ask forgets the row.
        reuse.beginCyclingRuns()
        #expect(builds(breathingFrame(step: 2, label: "fadeD", dimmest: 0.4, blink: "G")))
        // Beside a cycle of another length a frame may hold this one at the instant drawn, so that counts.
        func besideAnother(step: Int) -> [OpacityRegion] {
            var regions = [breathingFrame(step: step).opacityRegions[0], breathingFrame(step: step).opacityRegions[0]]
            regions[1].cycle = OpacityCycle(phases: [1, 0.5, 0.2], clock: .cursor)
            return regions
        }
        var built = 0
        for step in [0, 0, 1] {
            reuse.beginCyclingRuns()
            _ = reuse.cyclingRuns(on: 0, line: "x", covering: besideAnother(step: step), folding: []) {
                built += 1
                return []
            }
        }
        #expect(built == 2)
    }

    /// `frame()` with its last row drawing a picture.
    private func pictureFrame() -> FrameBuffer {
        let buffer = frame()
        return buffer.replacingLines([
            buffer.lines[0], buffer.lines[1], String(Character(Unicode.Scalar.terminalImagePlaceholder)) + "pic",
        ])
    }

    @Test("A row drawing a picture is rebuilt on every frame where there is no store to ask")
    func pictureRowsWithoutAStoreAreNeverKept() {
        let reuse = OpacityRowReuse()
        #expect(rebuilds(of: pictureFrame(), reuse) == [0, 2])
        #expect(rebuilds(of: pictureFrame(), reuse) == [2])
    }

    @Test("A row drawing a picture is rebuilt on every frame where its rebuild asks the store about copies")
    func pictureRowsAskingTheStoreAreNeverKept() {
        let reuse = OpacityRowReuse()
        let store = TerminalImageStore()
        #expect(rebuilds(of: pictureFrame(), reuse, images: store, asking: true) == [0, 2])
        #expect(rebuilds(of: pictureFrame(), reuse, images: store, asking: true) == [2])
    }

    @Test("A picture's rows resolve through the reuse as afresh, with a clear hole or a fade, frame after frame")
    func pictureRowsMatchFreshOnes() throws {
        let palette = palette()
        let store = TerminalImageStore()
        let rows = try #require(
            store.placeholderRows(
                token: "picture", signature: TestPicture(name: "sprite"), columns: 6, rows: 2,
                pixels: { ([UInt8](repeating: 0x80, count: 12 * 4 * 4), .rgba, 12, 4) }))
        _ = store.takePending()
        // A canvas's clear cells handed back (row 0, columns 2..<4), and a fade over
        // the picture itself (row 1), which asks the store for a copy.
        var buffer = FrameBuffer(lines: rows, width: 6, uniformWidth: true, lineWidths: [6, 6])
        buffer.opacityRegions = [
            OpacityRegion(offsetX: 2, offsetY: 0, width: 2, height: 1, opacity: 0),
            OpacityRegion(offsetX: 0, offsetY: 1, width: 6, height: 1, opacity: 0.5),
        ]
        let reuse = OpacityRowReuse()
        for frame in 0..<3 {
            let reused = buffer.resolvingOpacity(surface: .rgb(0, 0, 0), palette: palette, images: store, reusing: reuse)
            let fresh = buffer.resolvingOpacity(surface: .rgb(0, 0, 0), palette: palette, images: store)
            #expect(reused.lines == fresh.lines, "frame \(frame)")
        }
        // The hole's row was kept, and the faded row was not.
        let rootInputs = OpacityRowReuse.Inputs(
            surface: Color.rgb(0, 0, 0).resolve(with: palette), defaultForeground: palette.foreground.resolve(with: palette),
            statingTheSurface: true, fillingStatedTerminalField: false)
        var asked: [Int] = []
        var lines = buffer.lines
        reuse.rebuild(&lines, claims: buffer.opacityRegions, under: rootInputs, images: store) { row, _, _ in
            asked.append(row)
            return nil
        }
        #expect(asked == [1])
    }

    @Test("A row drawing a picture is kept where its rebuild asked the store nothing")
    func pictureRowsAskingNothingAreKept() {
        let reuse = OpacityRowReuse()
        let store = TerminalImageStore()
        #expect(rebuilds(of: pictureFrame(), reuse, images: store) == [0, 2])
        #expect(rebuilds(of: pictureFrame(), reuse, images: store).isEmpty)
    }

    @Test("A row's cells left to the page are worked out afresh for a new line or width, and kept for the same")
    func columnsLeftToPage() {
        let reuse = OpacityRowReuse()
        let painted = "\u{1B}[48;2;9;9;9mab\u{1B}[0m  "
        let bare = "ab  "
        #expect(reuse.columnsLeavingFieldToPage(row: 1, line: painted, width: 5) == [false, false, true, true, true])
        #expect(reuse.columnsLeavingFieldToPage(row: 1, line: painted, width: 5) == [false, false, true, true, true])
        #expect(reuse.columnsLeavingFieldToPage(row: 1, line: bare, width: 5) == [true, true, true, true, true])
        #expect(reuse.columnsLeavingFieldToPage(row: 1, line: bare, width: 3) == [true, true, true])
        #expect(reuse.columnsLeavingFieldToPage(row: 0, line: painted, width: 3) == [false, false, true])
        reuse.removeAll()
        #expect(reuse.columnsLeavingFieldToPage(row: 1, line: painted, width: 3) == [false, false, true])
    }

    @Test("In-tree translucent overlay and ZStack reuse matches a fresh render across changing rows, ragged included")
    func inTreeTranslucentPanelsMatchFreshRenders() {
        func baseView(tick: Int) -> some View {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(0..<6, id: \.self) { row in
                    Text(row == 2 ? "live row \(tick)    " : "static row \(row)  ")
                        .background(row.isMultiple(of: 2) ? Color.rgb(30, 40, 70) : Color.rgb(50, 30, 50))
                }
            }
        }
        let uniformPanel = VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<5, id: \.self) { row in
                Text("panel row \(row)")
                    .background(Color.rgb(200, 120, 40).opacity(0.6))
            }
        }
        let raggedPanel = VStack(alignment: .leading, spacing: 0) {
            Text("top").background(Color.rgb(180, 90, 40).opacity(0.5))
            Text("much wider row").background(Color.rgb(40, 120, 180).opacity(0.5))
            Text("mid").background(Color.rgb(90, 180, 90).opacity(0.5))
            Text("tail").background(Color.rgb(180, 90, 180).opacity(0.5))
        }

        let reuseCache = RenderCache()
        for tick in 0..<5 {
            var reusedContext = makeRenderContext(width: 24, height: 8)
            var reusedEnv = reusedContext.environment
            reusedEnv.renderCache = reuseCache
            reusedContext = reusedContext.withEnvironment(reusedEnv)

            var freshContext = makeRenderContext(width: 24, height: 8)
            var freshEnv = freshContext.environment
            freshEnv.renderCache = RenderCache()
            freshContext = freshContext.withEnvironment(freshEnv)

            reuseCache.plainMemo.layerComposites.beginPass()

            let overlayReused = renderToBuffer(baseView(tick: tick).overlay { uniformPanel }, context: reusedContext)
            let overlayFresh = renderToBuffer(baseView(tick: tick).overlay { uniformPanel }, context: freshContext)
            #expect(overlayReused.lines == overlayFresh.lines, "uniform overlay tick \(tick)")

            let raggedReused = renderToBuffer(baseView(tick: tick).overlay { raggedPanel }, context: reusedContext)
            let raggedFresh = renderToBuffer(baseView(tick: tick).overlay { raggedPanel }, context: freshContext)
            #expect(raggedReused.lines == raggedFresh.lines, "ragged overlay tick \(tick)")

            let zReused = renderToBuffer(ZStack { baseView(tick: tick); raggedPanel }, context: reusedContext)
            let zFresh = renderToBuffer(ZStack { baseView(tick: tick); raggedPanel }, context: freshContext)
            #expect(zReused.lines == zFresh.lines, "zstack tick \(tick)")
        }
        #expect(reuseCache.plainMemo.layerComposites.rowReuseSlotCount > 0)
    }

    @Test("LayerCompositeKeep.beginPass prunes unused row-reuse slots even when no timeline composite is kept")
    func layerCompositeKeepPrunesRowReusesWithoutTimelineTable() {
        let keep = LayerCompositeKeep()
        #expect(keep.counts.kept == 0)
        #expect(keep.rowReuseSlotCount == 0)

        keep.beginPass()
        let first = keep.rowReuse(at: 42, index: 0, make: { OpacityRowReuse() })
        #expect(first != nil)
        #expect(keep.counts.kept == 0)
        #expect(keep.rowReuseSlotCount == 1)

        // One idle pass keeps the previous pass's slot (`cutoff = pass - 1`).
        keep.beginPass()
        #expect(keep.rowReuseSlotCount == 1)

        // A second pass without touching slot 42 prunes it even though `table` is empty.
        keep.beginPass()
        #expect(keep.rowReuseSlotCount == 0)

        // Slots beyond the per-slot cap are declined.
        for index in 0..<LayerCompositeKeep.maxRowReusesPerSlot {
            #expect(keep.rowReuse(at: 7, index: index, make: { OpacityRowReuse() }) != nil)
        }
        #expect(keep.rowReuse(at: 7, index: LayerCompositeKeep.maxRowReusesPerSlot, make: { OpacityRowReuse() }) == nil)
    }
}

/// A picture the tests put in a store, known by its name.
private struct TestPicture: ImageStoreSignature {
    let name: String
    var storeBucket: String { name }
}
