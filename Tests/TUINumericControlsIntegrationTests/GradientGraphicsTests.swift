//  🖥️ TUI — A Terminal UI framework for Swift
//  GradientGraphicsTests.swift
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
import TUIBitmaps
@testable import TUICore
@testable import TUIFoundation
@testable import TUINumericControls
@testable import TUIStyling
@testable import TUITestSupport

/// One Dark's pair, as the carried-colour tests use: the terminal's colours once it
/// has reported them.
private let reportedOneDark = TerminalColors(
    foreground: TerminalColors.RGB(red: 171, green: 178, blue: 191),
    background: TerminalColors.RGB(red: 40, green: 44, blue: 52))

// MARK: - The rasteriser

@Suite("Gradient raster")
struct GradientRasterTests {
    private let cell = TerminalCellPixels(width: 16, height: 34)

    @Test("The picture keeps the box's exact proportions at the largest reduction that leaves eight pixels a cell")
    func resolutionKeepsTheAspect() throws {
        let size = try #require(GradientRaster.resolution(columns: 40, rows: 1, cellPixels: cell))
        #expect(size.factor == 2, "34 shares only the 2 with a multiple of 16")
        #expect(size.width == 320 && size.height == 17)
        let across: Int = size.width * 34, down: Int = size.height * 640
        #expect(across == down, "the aspect is the box's, exactly")
        // A box the gcd would flatten to one pixel keeps its ramp.
        let tall = try #require(GradientRaster.resolution(columns: 17, rows: 8, cellPixels: cell))
        #expect(tall.width >= 17 * GradientRaster.minimumPixelsPerCell)
        #expect(tall.height >= 8 * GradientRaster.minimumPixelsPerCell)
        #expect(tall.width * (8 * 34) == tall.height * (17 * 16))
        #expect(GradientRaster.resolution(columns: 0, rows: 1, cellPixels: cell) == nil)
    }

    private func raster(_ paint: Paint, columns: Int = 10, rows: Int = 1) -> GradientRaster.Picture? {
        GradientRaster.picture(
            paint: paint, frame: GradientFrame(width: columns, height: rows),
            columns: columns, rows: rows, cellPixels: cell)
    }

    @Test("A horizontal ramp runs red to blue across identical rows")
    func horizontalRampIsRowsOfOneRow() throws {
        let paint = Paint.gradient(
            GradientPaint(
                Gradient(colors: [.rgb(255, 0, 0), .rgb(0, 0, 255)]),
                .linear(from: .leading, to: .trailing)))
        let picture = try #require(raster(paint))
        #expect(picture.width == 80 && picture.height == 17)
        let stride = picture.width * 3
        let first = Array(picture.bytes[0..<3])
        let last = Array(picture.bytes[(stride - 3)..<stride])
        #expect(first[0] > 200 && first[2] < 60, "starts red: \(first)")
        #expect(last[2] > 200 && last[0] < 60, "ends blue: \(last)")
        for row in 1..<picture.height {
            let rowStart: Int = row * stride
            let rowBytes: [UInt8] = Array(picture.bytes[rowStart..<(rowStart + stride)])
            #expect(rowBytes == Array(picture.bytes[0..<stride]))
        }
    }

    /// A radius is in cells, as the cells draw it; the picture measures in
    /// pixels, and read the radius as pixels — `endRadius: 6` was a dot six
    /// pixels across in a flat field of the last stop (Ghostty, 2026-10-28).
    @Test("A radial ramp's radii and an extent stated in cells are as far across the picture as across the cells", arguments: [false, true])
    func radialRadiiAreCells(statedExtent: Bool) throws {
        let gradient = Gradient(colors: [.rgb(255, 0, 0), .rgb(0, 0, 255)])
        let paint = Paint.gradient(
            GradientPaint(
                gradient, .radial(center: .center, startRadius: 0, endRadius: 6),
                extent: statedExtent ? CellSize(width: 12, height: 3) : nil))
        let picture = try #require(raster(paint, columns: 12, rows: 3))
        // The middle row, 3 cells right of the centre: half way out, so half
        // way along the ramp, where it was all blue.
        let row = picture.height / 2
        let column = picture.width / 2 + picture.width / 4
        let at = (row * picture.width + column) * 3
        let pixel = Array(picture.bytes[at..<(at + 3)])
        #expect(pixel[0] > 60 && pixel[2] > 60, "half way along the ramp: \(pixel)")
        let edge = (row * picture.width + picture.width - 1) * 3
        #expect(Array(picture.bytes[edge..<(edge + 3)])[0] < 30, "the edge, six cells out, is the last stop")
    }

    @Test("A vertical ramp varies down the rows and not along them")
    func verticalRampVariesByRow() throws {
        let paint = Paint.gradient(
            GradientPaint(
                Gradient(colors: [.rgb(255, 0, 0), .rgb(0, 0, 255)]),
                .linear(from: .top, to: .bottom)))
        let picture = try #require(raster(paint, columns: 4, rows: 4))
        let stride = picture.width * 3
        let lastCell: [UInt8] = Array(picture.bytes[(stride - 3)..<stride])
        #expect(Array(picture.bytes[0..<3]) == lastCell, "one colour along a row")
        let top = picture.bytes[0]
        let bottom = picture.bytes[(picture.height - 1) * stride]
        #expect(top > 200 && bottom < 60, "red at the top, blue at the bottom")
    }

    @Test("A flat colour, or a one-stop ramp, is not a picture")
    func flatPaintIsCells() {
        #expect(raster(.color(.red)) == nil)
        #expect(
            raster(.gradient(GradientPaint(Gradient(colors: [.red]), .linear(from: .leading, to: .trailing))))
                == nil)
    }

    /// A stop the terminal decides and has not reported has no RGB, and a blend with
    /// it snaps to it, so the ramp has entries with no pixels to send. They were sent
    /// black. The cells can spell them.
    @Test("A ramp with a colour that has no RGB is not a picture")
    func unmeasurableStopIsCells() throws {
        let page = Color(value: .terminalBackground)
        func ramp(_ from: Color, _ to: Color) -> Paint {
            .gradient(GradientPaint(Gradient(colors: [from, to]), .linear(from: .leading, to: .trailing)))
        }
        TerminalColors.withCurrent(.unknown) {
            #expect(raster(ramp(.rgb(250, 1, 2), page)) == nil, "the terminal's page")
            #expect(raster(ramp(.rgb(250, 1, 3), .default)) == nil, "the terminal's default")
        }
        // Reported, the page measures, and the picture ends on it rather than on black.
        try TerminalColors.withCurrent(reportedOneDark) {
            let picture = try #require(raster(ramp(.rgb(2, 250, 1), page)))
            let stride = picture.width * 3
            let last = Array(picture.bytes[(stride - 3)..<stride])
            let expected: [UInt8] = [40, 44, 52]
            #expect(zip(last, expected).allSatisfy { abs(Int($0) - Int($1)) <= 8 }, "\(last)")
        }
    }
}

// MARK: - The track raster

@Suite("Track raster")
struct TrackRasterTests {
    private let cell = TerminalCellPixels(width: 16, height: 34)

    @Test("Only a solid block on a solid background is a colour field")
    func colourFieldRule() {
        #expect(TrackConfiguration.block.isColourField)
        #expect(TrackConfiguration.blockFine.isColourField)
        #expect(!TrackConfiguration.shade.isColourField, "the shade IS the look")
        #expect(!TrackConfiguration.braille.isColourField)
        #expect(!TrackConfiguration.bar.isColourField)
        #expect(!TrackConfiguration.shadeRamp(gradient: nil).isColourField, "a dotted unfill is a texture")
    }

    @Test("The boundary lands on a pixel, and the picture's width never follows the value")
    func boundaryIsAPixel() throws {
        var widths: Set<Int> = []
        var lits: Set<Int> = []
        for step in 0...20 {
            let picture = try #require(
                TrackRaster.picture(
                    fraction: Double(step) / 20, width: 10, config: .block,
                    fillColor: .rgb(0, 255, 0), backgroundColor: .rgb(40, 40, 40),
                    fillScaling: .track, backgroundScaling: .track, cellPixels: cell))
            widths.insert(picture.width)
            // Count the lit pixels of the first row.
            var lit = 0
            for x in 0..<picture.width where picture.bytes[x * 3 + 1] == 255 { lit += 1 }
            lits.insert(lit)
        }
        #expect(widths == [80])
        #expect(lits.count == 21, "twenty-one values, twenty-one distinct boundaries: \(lits.sorted())")
        #expect(lits.contains(0) && lits.contains(80) && lits.contains(40))
    }

    @Test("The fill ramp spans the bar or the lit part, as the cells' does")
    func fillRampFollowsTheScaling() throws {
        let gradient = Gradient(colors: [.rgb(255, 0, 0), .rgb(0, 0, 255)])
        let config = TrackConfiguration(fullGlyph: "█", background: .solid, fillGradient: gradient)
        func lastLit(_ scaling: TrackGradientScaling) throws -> [UInt8] {
            let picture = try #require(
                TrackRaster.picture(
                    fraction: 0.5, width: 10, config: config,
                    fillColor: .white, backgroundColor: .black,
                    fillScaling: scaling, backgroundScaling: scaling, cellPixels: cell))
            let x = picture.width / 2 - 1
            return Array(picture.bytes[(x * 3)..<(x * 3 + 3)])
        }
        let acrossTrack = try lastLit(.track)
        let acrossFill = try lastLit(.region)
        #expect(acrossFill[2] > 200, "the fill's last pixel is the ramp's end")
        #expect(acrossTrack[0] > 100 && acrossTrack[2] > 100, "…and the ramp's middle when the bar is the scale")
    }

    /// A colour with no RGB was sent as black, and a fill gradient's entry with none
    /// as the flat fill colour.
    @Test("A track in a colour with no RGB is not a picture")
    func unmeasurableTrackIsCells() throws {
        let ink = Color(value: .terminalForeground)
        func picture(
            _ config: TrackConfiguration = .block, fill: Color, empty: Color
        ) -> GradientRaster.Picture? {
            TrackRaster.picture(
                fraction: 0.5, width: 10, config: config, fillColor: fill, backgroundColor: empty,
                fillScaling: .track, backgroundScaling: .track, cellPixels: cell)
        }
        TerminalColors.withCurrent(.unknown) {
            #expect(picture(fill: ink, empty: .rgb(40, 40, 40)) == nil, "the fill")
            #expect(picture(fill: .rgb(0, 255, 0), empty: Color(value: .terminalBackground)) == nil, "the unfill")
            let ramped = TrackConfiguration(
                fullGlyph: "█", background: .solid, fillGradient: Gradient(colors: [.rgb(255, 2, 1), ink]))
            #expect(picture(ramped, fill: .rgb(255, 255, 255), empty: .rgb(0, 0, 0)) == nil, "a fill gradient's stop")
        }
        try TerminalColors.withCurrent(reportedOneDark) {
            let drawn = try #require(picture(fill: ink, empty: .rgb(40, 40, 40)))
            let first = Array(drawn.bytes[0..<3])
            let expected: [UInt8] = [171, 178, 191]
            #expect(first == expected, "the reported foreground")
        }
    }
}

// MARK: - Through the views

@MainActor
@Suite("Gradients drawn as pictures")
struct GradientPictureTests {
    private static func snapshotContext() -> TUIContext {
        TUIContext(
            lifecycle: LifecycleManager(firesEffects: false),
            keyEventDispatcher: KeyEventDispatcher(),
            preferences: PreferenceStorage(),
            stateStorage: StateStorage())
    }

    private func rendered<V: View>(
        _ view: V, width: Int = 20, height: Int = 3, measuring: Bool = false, in shared: TUIContext? = nil,
        configure: (inout EnvironmentValues) -> Void = { _ in }
    ) -> (buffer: FrameBuffer, store: TerminalImageStore) {
        let tui = shared ?? Self.snapshotContext()
        var environment = EnvironmentValues()
        environment.focusManager = FocusManager()
        environment.applyRuntimeServices(from: tui)
        environment.imageCellPixels = TerminalCellPixels(width: 16, height: 34)
        configure(&environment)
        var context = RenderContext(
            availableWidth: width, availableHeight: height, environment: environment,
            tuiContext: tui, identity: ViewIdentity(path: "Root"))
        context.isMeasuring = measuring
        tui.stateStorage.beginRenderPass()
        defer { tui.stateStorage.endRenderPass() }
        let buffer = renderToBuffer(view, context: context)
        return (buffer, tui.terminalImageStore)
    }

    private func placeholders(_ buffer: FrameBuffer) -> Int {
        buffer.lines.reduce(0) { $0 + $1.unicodeScalars.filter { $0 == .terminalImagePlaceholder }.count }
    }

    private var ramp: LinearGradient {
        LinearGradient(colors: [.rgb(255, 0, 0), .rgb(0, 0, 255)], startPoint: .leading, endPoint: .trailing)
    }

    @Test("A gradient used as a view is a picture where the terminal draws them, and cells elsewhere")
    func gradientViewIsAPicture() {
        let cells = rendered(ramp)
        #expect(placeholders(cells.buffer) == 0)
        #expect(cells.store.imageCount == 0)
        let (buffer, store) = KittyGraphics.withSupport(true) { rendered(ramp) }
        #expect(placeholders(buffer) == 20 * 3, "every cell of the box")
        // 20 columns go as tiles of 8, 8 and 4 (TerminalImageStore.tileCells), each sent once.
        #expect(store.imageCount == 3)
        let pending = store.takePending()
        #expect(pending.components(separatedBy: "a=t,").count - 1 == 3, "one transmission a tile")
        #expect(pending.contains("s=64,v=51") || pending.contains("s=128,v=102"), "a tile's proportions: \(pending.prefix(80))")
    }

    /// **A translucent ramp is never a picture, whatever the terminal can draw.**
    ///
    /// `GradientRaster.picture` sends `rgbComponents` in an `.rgb` format and
    /// there is no alpha in it, so this path rendered a translucent ramp at full
    /// strength — silently — while the cell path trips the emitter's assertion for
    /// the same gradient. Which of those a developer met depended on their
    /// TERMINAL: quietly wrong on kitty and Ghostty, loudly unsupported on Apple
    /// Terminal. That is the worst way for a gap to be distributed.
    ///
    /// Transmitting real RGBA would not fix it even where the protocol allows it:
    /// the terminal composites against the cells' own background rather than
    /// against what TUI knows is behind them, which is the guess the whole
    /// opacity design exists to avoid.
    @Test("A translucent ramp declines the picture path and claims cells instead")
    func translucentRampIsNeverAPicture() {
        var faded = Color.rgb(255, 0, 0)
        faded.alpha = 128
        var clear = Color.rgb(0, 0, 255)
        clear.alpha = 128
        let veil = LinearGradient(
            colors: [faded, clear], startPoint: .leading, endPoint: .trailing)

        let (buffer, store) = KittyGraphics.withSupport(true) { rendered(veil) }
        #expect(placeholders(buffer) == 0, "no picture was transmitted")
        #expect(store.imageCount == 0, "and nothing reached the image store")
        #expect(
            buffer.opacityRegions.count == 1,
            "the alpha travels as a claim instead: \(buffer.opacityRegions)")
        #expect(
            (buffer.opacityRegions.first?.fieldOpacity ?? 0) > 0.49,
            "at the ramp's own alpha: \(buffer.opacityRegions)")
        // The opaque twin still takes the picture path, so this is a translucency
        // gate rather than the graphics support having been switched off.
        let opaque = KittyGraphics.withSupport(true) { rendered(ramp) }
        #expect(placeholders(opaque.buffer) == 20 * 3, "the opaque ramp is still a picture")
    }

    @Test("A ramp behind text stays cells: a placeholder cannot carry a character")
    func rampBehindTextStaysCells() {
        let (buffer, store) = KittyGraphics.withSupport(true) {
            rendered(Text("hello").background(ramp), height: 1)
        }
        #expect(placeholders(buffer) == 0)
        #expect(buffer.lines[0].stripped.contains("hello"))
        #expect(store.imageCount == 0)
    }

    @Test("The switch turns it off, and so does the images switch")
    func switchesAreHonoured() {
        for off in [{ (view: LinearGradient) in AnyView(view.gradientGraphics(false)) },
                    { (view: LinearGradient) in AnyView(view.terminalGraphics(false)) }] {
            let (buffer, store) = KittyGraphics.withSupport(true) { rendered(off(ramp)) }
            #expect(placeholders(buffer) == 0)
            #expect(store.imageCount == 0)
        }
    }

    @Test("A measure pass transmits nothing")
    func measurePassTransmitsNothing() {
        let (_, store) = KittyGraphics.withSupport(true) { rendered(ramp, measuring: true) }
        #expect(store.imageCount == 0)
        #expect(store.takePending().isEmpty)
    }

    @Test("A block progress bar is a picture, and a shaded one keeps its glyphs")
    func progressBarPictures() {
        let block = KittyGraphics.withSupport(true) {
            rendered(ProgressView(value: 0.5).trackStyle(.block), height: 1)
        }
        #expect(placeholders(block.buffer) == 20)
        #expect(block.store.imageCount == 3, "tiles of 8, 8 and 4 columns")
        let shade = KittyGraphics.withSupport(true) {
            rendered(ProgressView(value: 0.5).trackStyle(.shade), height: 1)
        }
        #expect(placeholders(shade.buffer) == 0)
        #expect(shade.buffer.lines[0].stripped.contains("▓"))
    }

    @Test("A slider's track is a picture between its arrows, and the arrows stay")
    func sliderTrackPicture() {
        var value = 0.5
        let slider = Slider(value: Binding(get: { value }, set: { value = $0 }), in: 0...1)
            .trackStyle(.block)
        let (buffer, store) = KittyGraphics.withSupport(true) { rendered(slider, width: 30, height: 1) }
        #expect(placeholders(buffer) > 0)
        #expect(buffer.lines[0].stripped.contains("◀") && buffer.lines[0].stripped.contains("▶"))
        #expect(store.imageCount >= 1, "the track, as one tile or several")
    }

    @Test("The indeterminate gradient sweep is a cycle of pictures, one per frame, named by the cells")
    func indeterminateSweepIsACycle() {
        let bar = ProgressView().indeterminateStyle(.gradient())
        let (buffer, store) = KittyGraphics.withSupport(true) { rendered(bar, height: 1) }
        let run = buffer.animatedCells.first
        #expect(run != nil)
        let frames = run?.frames ?? []
        #expect(frames.count == 72, "2.4 s in frames of 2 ticks")
        #expect(store.imageCount == frames.count, "every frame is its own picture")
        #expect(Set(frames).count == frames.count, "…named by a different id in every frame")
        #expect(frames.allSatisfy { $0.unicodeScalars.filter { $0 == .terminalImagePlaceholder }.count == 20 })
        let pending = store.takePending()
        #expect(pending.components(separatedBy: "a=t,").count - 1 == frames.count, "transmitted once each")
    }

    /// The picture cycle and the glyph cycle are two builders of one bar. Each
    /// preset's period, on the `.gradient` motion over a solid fill (the one bar
    /// that has pictures), must step at the same frame duration and hold the same
    /// number of frames on both paths, or a bar would change speed with the
    /// terminal it is drawn on.
    @Test(
        "An indeterminate bar's cycle of pictures steps at its glyph cycle's frame duration, at every preset's period",
        arguments: [IndeterminateStyle.sweep, .barberPole, .pulse, .knightRider, .gradient()])
    func pictureCycleSharesTheGlyphFrame(_ preset: IndeterminateStyle) throws {
        let bar = ProgressView().indeterminateStyle(
            .custom(IndeterminateConfiguration(motion: .gradient, period: preset.configuration.period)))
        let pictures = KittyGraphics.withSupport(true) { rendered(bar, height: 1) }
        let glyphs = rendered(bar, height: 1)
        #expect(placeholders(pictures.buffer) == 20, "the picture path was not taken")
        #expect(placeholders(glyphs.buffer) == 0, "the glyph path drew pictures")
        let pictureRun = try #require(pictures.buffer.animatedCells.first)
        let glyphRun = try #require(glyphs.buffer.animatedCells.first)
        #expect(pictureRun.frameTicks == glyphRun.frameTicks)
        #expect(pictureRun.frames.count == glyphRun.frames.count)
    }

    /// A ramp of red, blue, red, blue repeats halfway across the track, so the bar slid
    /// half a pass on is the same bar. Its cycle is that half: 36 frames of 2 ticks
    /// rather than 72, on both paths, and as pictures 36 of them rather than 72 held by
    /// the terminal.
    ///
    /// Channels of 240, not 255: a sample of a red-to-blue segment is then a whole
    /// number of levels on both paths (240 · k/20 = 12k), so the two halves are the same
    /// bytes. At 255 some samples fall on a tie (255 · 9/10 = 229.5), which the two
    /// halves' floating point breaks differently, (230, 0, 26) against (229, 0, 26):
    /// those frames are not the same, and are rightly not cut.
    @Test("An indeterminate bar whose ramp repeats halfway along holds half its pass, as glyphs and as pictures")
    func repeatingRampHoldsOneRepeat() throws {
        let ramp = Gradient(colors: [.rgb(240, 0, 0), .rgb(0, 0, 240), .rgb(240, 0, 0), .rgb(0, 0, 240)])
        let bar = ProgressView().indeterminateStyle(.gradient(ramp))
        let pictures = KittyGraphics.withSupport(true) { rendered(bar, height: 1) }
        let glyphs = rendered(bar, height: 1)
        #expect(placeholders(pictures.buffer) == 20, "the picture path was not taken")
        #expect(placeholders(glyphs.buffer) == 0, "the glyph path drew pictures")
        let glyphRun = try #require(glyphs.buffer.animatedCells.first)
        let pictureRun = try #require(pictures.buffer.animatedCells.first)
        #expect(glyphRun.frames.count == 36)
        #expect(glyphRun.cycleTicks == 72)
        #expect(pictureRun.frames.count == 36)
        #expect(pictureRun.cycleTicks == 72)
        #expect(pictures.store.imageCount == 36)
    }

    @Test("Two identical bars share one picture")
    func identicalBarsShare() {
        let two = VStack {
            ProgressView(value: 0.5).trackStyle(.block)
            ProgressView(value: 0.5).trackStyle(.block)
        }
        let (buffer, store) = KittyGraphics.withSupport(true) { rendered(two, height: 2) }
        #expect(placeholders(buffer) == 40)
        #expect(store.imageCount == 3, "one bar's three tiles, shared by both")
        #expect(buffer.lines[0] == buffer.lines[1], "the same cells naming the same ids")
    }

    /// Each picture path declines a colour with no RGB, and the cells draw it. The
    /// sweep's stops are the palette's error, warning, success, info and accent: with
    /// none measurable it falls back to a ramp of the accent alone, which had no RGB
    /// and was sent black.
    @Test("A ramp, a block bar and a sweep in colours with no RGB are drawn in cells")
    func unmeasurableColoursAreCells() {
        let ink = Color(value: .terminalForeground)
        let page = Color(value: .terminalBackground)
        let palette: ThemeProbePalette = {
            var palette = ThemeProbePalette()
            palette.foregroundSecondary = ink
            palette.accent = ink
            palette.error = ink
            palette.warning = page
            palette.success = ink
            palette.info = page
            return palette
        }()
        let views: [(name: String, view: AnyView)] = [
            ("a ramp", AnyView(LinearGradient(colors: [.rgb(255, 4, 3), ink], startPoint: .leading, endPoint: .trailing))),
            ("a block bar", AnyView(ProgressView(value: 0.5).trackStyle(.block))),
            ("a sweep", AnyView(ProgressView().indeterminateStyle(.gradient()))),
        ]
        for (name, view) in views {
            TerminalColors.withCurrent(.unknown) {
                let (buffer, store) = KittyGraphics.withSupport(true) {
                    rendered(view, height: 1) { $0.palette = palette }
                }
                #expect(placeholders(buffer) == 0, "\(name) was a picture")
                #expect(store.imageCount == 0, "\(name) was transmitted")
            }
            TerminalColors.withCurrent(reportedOneDark) {
                let (buffer, _) = KittyGraphics.withSupport(true) {
                    rendered(view, height: 1) { $0.palette = palette }
                }
                #expect(placeholders(buffer) == 20, "\(name): reported, the picture path is taken")
            }
        }
    }

    /// The same three in the terminal's own colours, once it has reported them: the
    /// pixels are those colours, so a report of others is a new picture. The store
    /// keeps the terminal's picture under the view's signature, which named the
    /// colours unresolved, so a theme change kept the old pixels on screen.
    @Test("A ramp, a block bar and a sweep in the terminal's colours are sent again when it reports others")
    func terminalColourPicturesFollowTheReport() {
        let ink = Color(value: .terminalForeground)
        let page = Color(value: .terminalBackground)
        let palette: ThemeProbePalette = {
            var palette = ThemeProbePalette()
            palette.foregroundSecondary = page
            palette.accent = ink
            palette.error = ink
            palette.warning = page
            palette.success = ink
            palette.info = page
            return palette
        }()
        let paper = TerminalColors(
            foreground: TerminalColors.RGB(red: 40, green: 44, blue: 52),
            background: TerminalColors.RGB(red: 250, green: 250, blue: 250))
        let views: [(name: String, view: AnyView)] = [
            ("a ramp", AnyView(LinearGradient(colors: [.rgb(255, 4, 3), ink], startPoint: .leading, endPoint: .trailing))),
            ("a block bar", AnyView(ProgressView(value: 0.5).trackStyle(.block))),
            ("a sweep", AnyView(ProgressView().indeterminateStyle(.gradient()))),
        ]
        for (name, view) in views {
            let tui = Self.snapshotContext()
            func sent(under colours: TerminalColors) -> String {
                TerminalColors.withCurrent(colours) {
                    _ = KittyGraphics.withSupport(true) {
                        rendered(view, height: 1, in: tui) { $0.palette = palette }
                    }
                }
                return tui.terminalImageStore.takePending()
            }
            #expect(sent(under: reportedOneDark).contains("a=t,"), "\(name): the first frame sends nothing")
            #expect(!sent(under: reportedOneDark).contains("a=t,"), "\(name): nothing changed, and it was sent again")
            let changed = sent(under: paper)
            guard name == "a ramp" else {
                #expect(changed.contains("a=t,"), "\(name): the terminal's colours changed and the old picture stayed")
                continue
            }
            // The ramp's colours come from `Color.quantisedRamp`'s memo, keyed by the PROCESS's colour generation,
            // which `withCurrent`'s task-local pin doesn't move: under the pin its pixels are still the first
            // colours'. A real report moves the generation, so an app's ramp follows. The old whole-picture path
            // passed this by resending those same pixels under a new signature; tiles named by their pixels see
            // that nothing changed.
            // Intermittent: it shows only when that memo still holds this ramp from the first frame, which depends
            // on what the tests running beside it put there.
            withKnownIssue(
                "generation-keyed memos answer for the process's colours under a task-local pin", isIntermittent: true
            ) {
                #expect(changed.contains("a=t,"), "\(name): the terminal's colours changed and the old picture stayed")
            }
        }
    }
}
