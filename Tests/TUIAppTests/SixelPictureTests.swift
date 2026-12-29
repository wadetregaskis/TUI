//  🖥️ TUI — A Terminal UI framework for Swift
//  SixelPictureTests.swift
//
//  A picture on a host that speaks Sixel and no Kitty graphics: which hosts, what
//  the encoder writes, and what a frame owes the screen.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport

private struct Signature: ImageStoreSignature {
    var name: String
    var storeBucket: String { name }
}

// MARK: - Which hosts

@Suite("Sixel: which hosts draw by it")
struct SixelHostTests {
    private static let saysFour = "\u{1B}[?64;1;2;4;6;17;18;21;22;52c"

    private func sixel(
        override: Bool? = nil, environment: [String: String] = [:], pictures: Bool? = false,
        attributes: String? = saysFour, tmux: Bool = false
    ) -> Bool {
        TerminalClient.sixelInUse(
            override: override, environment: environment, detectedPictures: pictures, primaryAttributes: attributes,
            isTmux: tmux)
    }

    @Test("Last of the paths: only a host with no Kitty that says 4")
    func order() {
        #expect(sixel())
        #expect(!sixel(pictures: true), "any Kitty placement goes first")
        #expect(!sixel(pictures: nil), "never asked")
        #expect(!sixel(attributes: "\u{1B}[?62;22c"), "does not say 4")
        #expect(!sixel(attributes: nil))
    }

    @Test("tmux says 4 of itself, so only TUI_GRAPHICS=sixel takes it there")
    func tmux() {
        #expect(!sixel(tmux: true))
        #expect(sixel(environment: ["TUI_GRAPHICS": "sixel"], tmux: true))
    }

    @Test("TUI_GRAPHICS=sixel prefers it over Kitty; the others and code say no")
    func forced() {
        #expect(sixel(environment: ["TUI_GRAPHICS": "sixel"], pictures: true, attributes: nil))
        for value in ["0", "1", "classic"] { #expect(!sixel(environment: ["TUI_GRAPHICS": value])) }
        #expect(!sixel(override: false, environment: ["TUI_GRAPHICS": "sixel"]))
        #expect(!sixel(override: true), "a claim about placements")
    }

    @Test("It is pictures, and no classic placement of its own")
    func ladders() {
        #expect(TerminalClient.graphicsSupported(override: nil, environment: ["TUI_GRAPHICS": "sixel"], detected: nil))
        #expect(
            !TerminalClient.classicPlacementsInUse(
                override: nil, environment: ["TUI_GRAPHICS": "sixel"], detectedPlacement: false, detectedClassic: true))
    }

    @Test("Attribute 4 is a whole parameter")
    func attributes() {
        #expect(TerminalClient.deviceAttributesAdvertiseSixel(Self.saysFour))
        #expect(!TerminalClient.deviceAttributesAdvertiseSixel("\u{1B}[?64;14;42c"))
        #expect(!TerminalClient.deviceAttributesAdvertiseSixel("4"))
    }

    @Test("The cell: Windows Terminal's is fixed, then TIOCGWINSZ, then CSI 16 t")
    func cell() {
        let reported = TerminalCellPixels(width: 14, height: 34)
        let asked = TerminalCellPixels(width: 7, height: 17)
        #expect(TerminalClient.sixelCell(reported: reported, asked: asked, isWindowsTerminal: false) == reported)
        #expect(TerminalClient.sixelCell(reported: nil, asked: asked, isWindowsTerminal: false) == asked)
        #expect(
            TerminalClient.sixelCell(reported: reported, asked: asked, isWindowsTerminal: true)
                == TerminalCellPixels(width: 10, height: 20))
    }

    @Test("Its questions' replies, and a host that does not answer one")
    func geometry() {
        let both = SixelGeometryQuery.parse(Array("\u{1B}[?1;0;256S\u{1B}[6;17;7t\u{1B}[0n".utf8))
        #expect(both.registers == 256)
        #expect(both.cell == TerminalCellPixels(width: 7, height: 17))
        let failed = SixelGeometryQuery.parse(Array("\u{1B}[?1;3;0S\u{1B}[0n".utf8))
        #expect(failed.registers == nil)
        #expect(failed.cell == nil)
        #expect(SixelGeometryQuery.parse(Array("\u{1B}[?1;0;4096S".utf8)).registers == 256)
    }

    @Test(
        "A cell-size reply no terminal's cell could be is no answer",
        arguments: [
            ("6;20;10", TerminalCellPixels(width: 10, height: 20)),
            ("6;512;512", TerminalCellPixels(width: 512, height: 512)),
            ("6;513;10", nil),
            ("6;20;513", nil),
            // No overflow, and 180 GB for a picture of ten cells by five.
            ("6;30000;30000", nil),
            // Trapped on overflow at the first picture.
            ("6;9000000000000000000;9000000000000000000", nil),
            ("6;0;10", nil),
        ] as [(String, TerminalCellPixels?)])
    func cellReplyIsBounded(body: String, expected: TerminalCellPixels?) {
        #expect(SixelGeometryQuery.parse(Array("\u{1B}[\(body)t".utf8)).cell == expected)
    }
}

// MARK: - The encoder

@Suite("Sixel: the encoder")
struct SixelEncoderTests {
    private func solid(_ red: UInt8, _ green: UInt8, _ blue: UInt8, alpha: UInt8 = 255, count: Int) -> [UInt8] {
        (0..<count).flatMap { _ in [red, green, blue, alpha] }
    }

    private func encoded(_ rgba: [UInt8], width: Int, height: Int, background: SixelEncoder.Background? = nil) -> String {
        var palette = SixelEncoder.Palette(rgba: rgba, background: background)
        return SixelEncoder.encode(rgba: rgba, width: width, height: height, palette: &palette, background: background)
    }

    @Test("One colour: its raster size, one register, a run of whole bands")
    func oneColour() {
        let out = encoded(solid(255, 0, 0, count: 8 * 12), width: 8, height: 12)
        #expect(out.hasPrefix("\u{1B}P0;1;0q\"1;1;8;12#0;2;"))
        #expect(out.hasSuffix("#0!8~-#0!8~-\u{1B}\\"))
    }

    @Test("A height that is no multiple of six leaves the last band's lower bits unset")
    func partialBand() {
        // Two rows of a band: bits 0 and 1, which is 3, which is `B`.
        let out = encoded(solid(0, 255, 0, count: 4 * 2), width: 4, height: 2)
        #expect(out.hasSuffix("#0!4B-\u{1B}\\"))
    }

    @Test("A short run is spelled out, and each colour has its pass")
    func twoColours() {
        var rgba = solid(255, 0, 0, count: 3)
        rgba += solid(0, 0, 255, count: 3)
        let out = encoded(rgba, width: 3, height: 2)
        // A band of two rows: the top row's colour is bit 0, the next one's bit 1.
        #expect(out.hasSuffix("#0AAA$#1@@@-\u{1B}\\") || out.hasSuffix("#0@@@$#1AAA-\u{1B}\\"))
    }

    @Test("At most the colours asked for, whatever the picture")
    func palette() {
        var rgba: [UInt8] = []
        for red in stride(from: 0, to: 256, by: 8) {
            for green in stride(from: 0, to: 256, by: 8) { rgba += [UInt8(red), UInt8(green), 128, 255] }
        }
        #expect(SixelEncoder.Palette(rgba: rgba, background: nil, limit: 16).count == 16)
        #expect(SixelEncoder.Palette(rgba: rgba, background: nil, limit: 4096).count == 256)
        #expect(SixelEncoder.Palette(rgba: solid(1, 2, 3, count: 9), background: nil).count == 1)
    }

    @Test("A see-through pixel is filled with the background as the terminal's colours show it", arguments: [
        (ColorDepth.truecolor, [5, 10, 5] as [UInt8]), (.palette256, [0, 0, 0]), (.basic16, [0, 0, 0]), (.noColor, [30, 31, 32]),
    ])
    func backgroundAsDrawn(depth: ColorDepth, expected: [UInt8]) throws {
        let terminal = TerminalColors(background: .init(red: 30, green: 31, blue: 32))
        let filled = try #require(TerminalClient.sixelBackground(of: .rgb(5, 10, 5), depth: depth, terminal: terminal))
        #expect([filled.red, filled.green, filled.blue] == expected)
        let own = try #require(TerminalClient.sixelBackground(of: .default, depth: depth, terminal: terminal))
        #expect([own.red, own.green, own.blue] == [30, 31, 32], "a page that states none")
    }

    @Test("Translucent pixels: flattened where the background is known, on or off where not")
    func alpha() {
        // Half of white over black is mid grey, about 50%.
        let flat = encoded(solid(255, 255, 255, alpha: 128, count: 6), width: 1, height: 6, background: (0, 0, 0))
        #expect(flat.contains(";2;50;50;50"))
        // Unknown: mostly transparent draws nothing, not a register's worth.
        let unset = encoded(solid(255, 255, 255, alpha: 40, count: 6), width: 1, height: 6)
        #expect(unset.hasSuffix("-\u{1B}\\"))
        #expect(!unset.contains("~"))
        let set = encoded(solid(255, 255, 255, alpha: 200, count: 6), width: 1, height: 6)
        #expect(set.contains("~"))
    }

    @Test("Resampling: the same size is the same pixels; a shrink averages; a grow repeats")
    func resampling() {
        let rgba: [UInt8] = [0, 0, 0, 255, 100, 100, 100, 255]
        #expect(SixelEncoder.resampled(rgba: rgba, width: 2, height: 1, toWidth: 2, toHeight: 1) == rgba)
        #expect(SixelEncoder.resampled(rgba: rgba, width: 2, height: 1, toWidth: 1, toHeight: 1) == [50, 50, 50, 255] as [UInt8])
        #expect(
            SixelEncoder.resampled(rgba: rgba, width: 2, height: 1, toWidth: 4, toHeight: 1)
                == [0, 0, 0, 255, 0, 0, 0, 255, 100, 100, 100, 255, 100, 100, 100, 255])
    }

    @Test("A transparent pixel lends no colour to the ones it is averaged with")
    func resamplingTransparency() {
        let rgba: [UInt8] = [255, 255, 255, 255, 0, 0, 0, 0]
        #expect(
            SixelEncoder.resampled(rgba: rgba, width: 2, height: 1, toWidth: 1, toHeight: 1) == [255, 255, 255, 128] as [UInt8])
        let clear = [UInt8](repeating: 0, count: 8)
        #expect(SixelEncoder.resampled(rgba: clear, width: 2, height: 1, toWidth: 1, toHeight: 1) == [0, 0, 0, 0] as [UInt8])
        // White over a white page is white.
        let cells = SixelEncoder.halfBlocks(
            rgba: rgba + rgba, width: 2, height: 2, columns: 1, rows: 1, background: (255, 255, 255))
        #expect(cells == [["\u{1B}[38;2;255;255;255;48;2;255;255;255m\u{2580}"]])
    }

    @Test("Half blocks: one a cell, its upper half in the ink and its lower in the ground")
    func halfBlocks() {
        let rgba: [UInt8] = [10, 20, 30, 255, 40, 50, 60, 255]
        let cells = SixelEncoder.halfBlocks(rgba: rgba, width: 1, height: 2, columns: 1, rows: 1, background: nil)
        #expect(cells == [["\u{1B}[38;2;10;20;30;48;2;40;50;60m\u{2580}"]])
    }

    @Test("Picture cells become a move past them, and nothing else changes")
    func skipping() {
        let cell = String(Character(.terminalImagePlaceholder))
        #expect(KittyGraphics.skippingPictureCells("a" + cell + cell + cell + "b") == "a\u{1B}[3Cb")
        #expect(KittyGraphics.skippingPictureCells("é\u{1B}[1m") == "é\u{1B}[1m")
        #expect(KittyGraphics.skippingPictureCells("\u{1B}[2Kab" + cell) == "ab\u{1B}[1C", "its erase would take the pixels")
        #expect(KittyGraphics.skippingPictureCells("\u{1B}[2Kab") == "\u{1B}[2Kab", "no picture, no change")
    }
}

// MARK: - The frame

@MainActor
@Suite("Sixel: what a frame owes")
struct SixelFrameTests {
    private static let cell = TerminalCellPixels(width: 4, height: 8)

    /// `body` as a Sixel host would run it.
    private func onSixel(_ body: () -> Void) {
        KittyGraphics.withSupport(true) {
            KittyGraphics.withClassicPlacements(true) {
                KittyGraphics.withClassicPlacementsCrop(false) {
                    KittyGraphics.withSixel(true, operation: body)
                }
            }
        }
    }

    private func picture(in store: TerminalImageStore, name: String = "a") -> [String] {
        store.placeholderRows(token: name, signature: Signature(name: name), columns: 10, rows: 6) {
            var bytes = [UInt8]()
            for y in 0..<48 {
                for x in 0..<40 { bytes += [UInt8(x * 6), UInt8(y * 5), 7] }
            }
            return (bytes, .rgb, 40, 48)
        } ?? []
    }

    @MainActor
    private struct Rig {
        let store = TerminalImageStore()
        let layer = SixelPictureLayer()
        let writer = FrameDiffWriter(program: .unidentified)
        var nanos: UInt64 = 1_000_000_000
    }

    /// One frame of `lines`, as `writeFrame` runs it, returning all it wrote.
    private func frame(_ lines: [String], rig: inout Rig, secondsLater: UInt64 = 60) -> (out: String, result: SixelPictureLayer.Result) {
        rig.nanos += secondsLater * 1_000_000_000
        let terminal = MockTerminal()
        let built = rig.writer.buildReusingOutputLines(
            buffer: FrameBuffer(lines: lines), terminalWidth: 40, terminalHeight: 24, bgCode: "", reset: "\u{1B}[0m")
        rig.writer.writeContentDiff(
            newLines: built, terminal: terminal, startRow: 1, terminalWidth: 40, bgCode: "", reset: "\u{1B}[0m")
        rig.layer.cell = Self.cell
        let result = rig.layer.draw(
            rows: rig.writer.imagePlaceholderRows, store: rig.store,
            background: nil, screenRows: 24, nowNanos: rig.nanos, on: terminal, startRow: 1)
        return (terminal.allOutput, result)
    }

    /// `rows` with a covering view over columns 4..<6 of rows 2..<4.
    private func covered(_ rows: [String]) -> [String] {
        rows.enumerated().map { index, row in
            guard (2..<4).contains(index) else { return row }
            let cells = KittyGraphics.extractingPlaceholders(row).runs.first
            let cell = { (column: Int) -> String in
                KittyGraphics.PlaceholderCell(id: cells?.image ?? 0, row: index, column: column).spelled
            }
            return (0..<4).map(cell).joined() + "\u{1B}[39mXX" + (6..<10).map(cell).joined() + "\u{1B}[39m"
        }
    }

    private func sixels(in out: String) -> Int { out.components(separatedBy: "\u{1B}P0;1;0q").count - 1 }

    private func rasters(in out: String) -> [String] {
        out.components(separatedBy: "\"1;1;").dropFirst().map { String($0.prefix { $0 != "#" }) }
    }

    @Test("The store sends no APC at all: not the picture, not a delete")
    func noAPC() {
        onSixel {
            var rig = Rig()
            _ = picture(in: rig.store)
            #expect(rig.store.takePending().isEmpty)
            rig.store.release(token: "a")
            #expect(rig.store.takeDeletes().isEmpty)
            #expect(rig.store.farewell().isEmpty)
            rig.nanos = 0
        }
    }

    @Test("A picture draws once, at its cells' own pixels, and no placeholder reaches the wire")
    func drawsOnce() {
        onSixel {
            var rig = Rig()
            let rows = picture(in: rig.store)
            let first = frame(rows, rig: &rig)
            #expect(sixels(in: first.out) == 1)
            #expect(rasters(in: first.out) == ["40;48"])
            #expect(!first.out.unicodeScalars.contains(.terminalImagePlaceholder))
            #expect(!first.out.contains("\u{1B}_G"))
            #expect(first.result.bytes > 0)
            #expect(first.result.retryNanos == nil)
            let second = frame(rows, rig: &rig)
            #expect(second.out.isEmpty, "an unchanged picture is not sent again")
            let callsAfterSecond = rig.layer.keepCallCount
            let third = frame(rows, rig: &rig)
            #expect(third.out.isEmpty)
            #expect(rig.layer.keepCallCount == callsAfterSecond, "steady-state frame skips per-cell keep() walk")
        }
    }

    @Test("A view opening over a picture costs no Sixel, and closing costs what it uncovers")
    func coverAndUncover() {
        onSixel {
            var rig = Rig()
            let rows = picture(in: rig.store)
            _ = frame(rows, rig: &rig)
            let opened = frame(covered(rows), rig: &rig)
            #expect(sixels(in: opened.out) == 0)
            #expect(opened.out.contains("XX"))
            let closed = frame(rows, rig: &rig)
            #expect(rasters(in: closed.out) == ["8;16"], "two cells across, two rows down")
            #expect(!closed.out.contains("XX"))
            // The writer moves past the cells it leaves to the pixels.
            #expect(closed.out.contains("\u{1B}[10C") || closed.out.contains("\u{1B}[2C"))
        }
    }

    @Test("A row written beside a picture does not touch its cells")
    func besideAPicture() {
        onSixel {
            var rig = Rig()
            let rows = picture(in: rig.store)
            _ = frame(rows.map { $0 + "\u{1B}[39m spin" }, rig: &rig)
            let next = frame(rows.map { $0 + "\u{1B}[39m spun" }, rig: &rig)
            #expect(sixels(in: next.out) == 0)
            #expect(next.out.contains("n"))
        }
    }

    /// A list row's breath is a run the row's whole width, so its frames carry
    /// the picture's cells. A tick that spliced them in as spaces wrote them, and
    /// the row's erase with them: the pixels went, and no later frame drew them,
    /// since the layer was never told.
    @Test("A replay tick over a picture's row moves past its cells, and erases nothing")
    func replayOverAPicture() {
        onSixel {
            var rig = Rig()
            let rows = picture(in: rig.store)
            _ = frame(rows, rig: &rig)
            let built = rig.writer.buildReusingOutputLines(
                buffer: FrameBuffer(lines: rows), terminalWidth: 40, terminalHeight: 24, bgCode: "",
                reset: "\u{1B}[0m")
            let breath = rows[0] + "\u{1B}[39m\u{1B}[1mbreath" + String(repeating: " ", count: 24) + "\u{1B}[0m"
            let run = AnimatedCellRun(offsetX: 0, offsetY: 0, width: 40, frames: [breath], frameTicks: 1, clock: .content)
            var lines = built
            lines[0] = rig.writer.patchingAnimatedRun(run, showing: breath, in: built[0], fields: run.fields(onPage: ""))
            let terminal = MockTerminal()
            rig.writer.writeContentDiff(
                newLines: lines, terminal: terminal, startRow: 1, terminalWidth: 40, bgCode: "", reset: "\u{1B}[0m")
            let out = terminal.allOutput
            #expect(out.contains("breath"))
            #expect(!out.contains("\u{1B}[2K"), "the row's erase would take the pixels")
            #expect(out.contains("\u{1B}[10C"), "a move past the picture's ten cells")
        }
    }

    @Test("Past the bound on bytes: a blank cell gets a half block, and a later frame the pixels")
    func budget() {
        onSixel {
            var rig = Rig()
            let rows = picture(in: rig.store)
            let moved = rows.map { "  " + $0 }
            let first = frame(rows, rig: &rig)
            #expect(first.result.bytes > 0)
            let soon = frame(moved, rig: &rig, secondsLater: 0)
            #expect(sixels(in: soon.out) == 0, "still paying for the first")
            #expect(soon.out.contains("\u{2580}"), "the column nothing showed in")
            #expect(soon.result.retryNanos != nil)
            #expect(soon.result.styled)
            // The same frame again writes no glyph it has already written.
            let again = frame(moved, rig: &rig, secondsLater: 0)
            #expect(!again.out.contains("\u{2580}"))
            let later = frame(moved, rig: &rig)
            #expect(sixels(in: later.out) >= 1)
            #expect(later.result.retryNanos == nil)
        }
    }

    @Test("A picture on the last row asks for the cursor beside it, and no other does")
    func lastRow() {
        onSixel {
            var rig = Rig()
            let rows = picture(in: rig.store)
            let top = frame(rows, rig: &rig)
            #expect(!top.out.contains("?8452"))
            let terminal = MockTerminal()
            rig.nanos += 60_000_000_000
            rig.layer.invalidate()
            _ = rig.layer.draw(
                rows: rig.writer.imagePlaceholderRows, store: rig.store, background: nil,
                screenRows: 6, nowNanos: rig.nanos, on: terminal, startRow: 1)
            #expect(terminal.allOutput.contains("\u{1B}[?8452h"))
            #expect(terminal.allOutput.contains("\u{1B}[?8452l"))
        }
    }

    /// Its edges are mixed with the page's background as it is encoded, so a
    /// new palette left a dark halo round it.
    @Test("A see-through picture is drawn again over a new background, and an opaque one is not", arguments: [true, false])
    func newBackground(seeThrough: Bool) {
        onSixel {
            let rig = Rig()
            let rows =
                rig.store.placeholderRows(token: "a", signature: Signature(name: "a"), columns: 10, rows: 6) {
                    let pixel: [UInt8] = [200, 0, 0, seeThrough ? 128 : 255]
                    return ((0..<(40 * 48)).flatMap { _ in pixel }, .rgba, 40, 48)
                } ?? []
            @MainActor
            func draw(over background: SixelEncoder.Background, atNanos nanos: UInt64) -> String {
                let terminal = MockTerminal()
                _ = rig.writer.buildReusingOutputLines(
                    buffer: FrameBuffer(lines: rows), terminalWidth: 40, terminalHeight: 24, bgCode: "",
                    reset: "\u{1B}[0m")
                rig.layer.cell = Self.cell
                _ = rig.layer.draw(
                    rows: rig.writer.imagePlaceholderRows, store: rig.store, background: background, screenRows: 24,
                    nowNanos: nanos, on: terminal, startRow: 1)
                return terminal.allOutput
            }
            let minute: UInt64 = 60_000_000_000
            let first = draw(over: (0, 0, 0), atNanos: minute)
            #expect(sixels(in: first) == 1)
            #expect(sixels(in: draw(over: (0, 0, 0), atNanos: minute * 2)) == 0, "nothing has changed")
            let second = draw(over: (255, 255, 255), atNanos: minute * 3)
            #expect(sixels(in: second) == (seeThrough ? 1 : 0))
            #expect(second != first, "in the new background's colours")
        }
    }

    @Test("Pinning Sixel alone extracts placeholders and preserves cells without classic placement")
    func sixelWithoutClassicPlacement() {
        KittyGraphics.withSupport(true) {
            KittyGraphics.withClassicPlacements(false) {
                KittyGraphics.withSixel(true) {
                    let rig = Rig()
                    let rows = picture(in: rig.store)
                    let built = rig.writer.buildReusingOutputLines(
                        buffer: FrameBuffer(lines: rows), terminalWidth: 40, terminalHeight: 24, bgCode: "",
                        reset: "\u{1B}[0m")
                    #expect(!rig.writer.imagePlaceholderRows.isEmpty)
                    #expect(built[0].unicodeScalars.contains(.terminalImagePlaceholder))
                    let terminal = MockTerminal()
                    _ = rig.layer.draw(
                        rows: rig.writer.imagePlaceholderRows, store: rig.store,
                        background: nil, screenRows: 24, nowNanos: rig.nanos, on: terminal, startRow: 1)
                    #expect(sixels(in: terminal.allOutput) == 1)
                }
            }
        }
    }

    @Test("Exact-palette Sixel canvas tiles into strips and redraws only the strip that changed")
    func exactPaletteSixelCanvasTilesIntoStrips() {
        onSixel {
            KittyGraphics.withSixelStrips(registers: 256) {
                let rig = Rig()
                rig.layer.cell = Self.cell
                let cols = 16
                let rows = 16  // 4 strips of 4 rows each
                let cellWidth = Self.cell.width
                let cellHeight = Self.cell.height
                let width = cols * cellWidth
                let height = rows * cellHeight

                func makeCanvas(spriteX: Int) -> [UInt8] {
                    var bytes = [UInt8](repeating: 0, count: width * height * 4)
                    for y in 0..<height {
                        let strip = y / (4 * cellHeight)
                        for x in 0..<width {
                            let off = (y * width + x) * 4
                            let checker = ((x / 4) + (y / 4)).isMultiple(of: 2)
                            let highlight = strip == 0 && x >= spriteX && x < spriteX + 24
                            if highlight {
                                bytes[off] = 240
                                bytes[off + 1] = 80
                                bytes[off + 2] = 32
                            } else {
                                bytes[off] = UInt8(checker ? 24 + strip * 40 : 48 + strip * 30)
                                bytes[off + 1] = UInt8(checker ? 40 + strip * 30 : 20 + strip * 20)
                                bytes[off + 2] = UInt8(checker ? 96 : 160 - strip * 20)
                            }
                            bytes[off + 3] = 255
                        }
                    }
                    return bytes
                }

                @MainActor
                func drawFrame(
                    name: String, pixels: [UInt8], at nanos: UInt64
                ) -> (result: SixelPictureLayer.Result, output: String) {
                    let lines =
                        rig.store.placeholderRows(
                            token: "canvas", signature: Signature(name: name), columns: cols, rows: rows,
                            tiles: true, pixels: { (pixels, .rgba, width, height) }) ?? []
                    let pending = rig.store.takePending()
                    #expect(pending.isEmpty, "a Sixel host is sent nothing of Kitty's")
                    _ = rig.writer.buildReusingOutputLines(
                        buffer: FrameBuffer(lines: lines), terminalWidth: 40, terminalHeight: 24, bgCode: "",
                        reset: "\u{1B}[0m")
                    let terminal = MockTerminal()
                    let result = rig.layer.draw(
                        rows: rig.writer.imagePlaceholderRows, store: rig.store,
                        background: nil, screenRows: 24, nowNanos: nanos, on: terminal, startRow: 1)
                    _ = rig.store.takeDeletes()
                    return (result, terminal.allOutput)
                }

                let first = drawFrame(name: "f1", pixels: makeCanvas(spriteX: 0), at: 1_000_000_000)
                #expect(rig.store.imageCount == 4, "16 rows tiled into 4 distinct strips")
                #expect(sixels(in: first.output) == 4)
                #expect(first.result.bytes > 0)

                // Move sprite within strip 0 only: strips 1, 2, 3 stay untouched on screen.
                let second = drawFrame(name: "f2", pixels: makeCanvas(spriteX: 32), at: 2_000_000_000)
                #expect(sixels(in: second.output) == 1, "only the changed strip emits a Sixel block")
                #expect(second.result.bytes > 0)
                #expect(
                    second.result.bytes * 2 < first.result.bytes,
                    "only 1 of 4 strips re-encoded (\(second.result.bytes) vs \(first.result.bytes))")
            }
        }
    }

    @Test("Rich true-colour or semi-transparent Sixel canvas stays whole to avoid palette seams")
    func richTrueColourSixelCanvasStaysWhole() {
        onSixel {
            KittyGraphics.withSixelStrips(registers: 256) {
                let store = TerminalImageStore()
                let cols = 16
                let rows = 8
                let width = cols * 4
                let height = rows * 4

                // > 256 distinct 5-bit RGB buckets (32 * 32 = 1024 colours).
                var rich = [UInt8](repeating: 255, count: width * height * 4)
                for y in 0..<height {
                    for x in 0..<width {
                        let off = (y * width + x) * 4
                        rich[off] = UInt8((x * 8) & 255)
                        rich[off + 1] = UInt8((y * 8) & 255)
                        rich[off + 2] = UInt8(((x + y) * 4) & 255)
                    }
                }
                _ = store.placeholderRows(
                    token: "rich", signature: Signature(name: "rich"), columns: cols, rows: rows,
                    tiles: true, pixels: { (rich, .rgba, width, height) })
                #expect(store.imageCount == 1, "rich >256-colour canvas stays whole on Sixel")

                // Semi-transparent pixel also stays whole.
                var alpha = [UInt8](repeating: 255, count: width * height * 4)
                alpha[3] = 128
                _ = store.placeholderRows(
                    token: "alpha", signature: Signature(name: "alpha"), columns: cols, rows: rows,
                    tiles: true, pixels: { (alpha, .rgba, width, height) })
                #expect(store.imageCount == 2, "semi-transparent canvas stays whole on Sixel")
            }
        }
    }

    /// The strips a host gets that answers XTVERSION with `version`, and says it has 1,024 registers.
    private func stripRegisters(_ version: String?, environment: [String: String] = [:]) -> Int? {
        let identity = TerminalIdentity(
            primaryAttributes: "\u{1B}[?65;4;6;18;22c", answeredVersion: version != nil, version: version, sawFence: true)
        let profile = TerminalHost.detectProfile(environment: environment, identity: identity)
        return TerminalClient.sixelStripRegisters(profile: profile.id, registers: 1_024)
    }

    @Test("Strips go only to the hosts measured to join them, once they say how many registers they have")
    func stripsGoToMeasuredHosts() {
        #expect(stripRegisters("WezTerm 20240203-110809-5046fc22") == 1_024)
        #expect(stripRegisters("XTerm(414)") == 1_024)
        #expect(stripRegisters("XTerm(414)", environment: ["TERM_PROGRAM": "WezTerm"]) == 1_024)
        #expect(stripRegisters("foot(1.18.1)", environment: ["TERM_PROGRAM": "WezTerm"]) == nil)
        #expect(stripRegisters("tmux 3.7c", environment: ["TERM_PROGRAM": "tmux", "TMUX": "/tmp/tmux-501/default,1,0"]) == nil)
        #expect(stripRegisters(nil) == nil)
        for id in ["wezterm", "xterm"] {
            #expect(TerminalClient.sixelStripRegisters(profile: id, registers: nil) == nil, "\(id) said nothing")
        }
    }

    @Test("A Sixel canvas is tiled only where the host takes strips, and has a register for each of its colours")
    func stripsNeedAHostWithTheRegisters() {
        let (columns, rows, width, height) = (8, 8, 32, 64)
        /// Eight colours, in another order in each half (two strips alike are one image), and a clear pixel if `clear`.
        func canvas(clear: Bool) -> [UInt8] {
            var bytes = [UInt8](repeating: 255, count: width * height * 4)
            for pixel in 0..<(width * height) { bytes[pixel * 4] = UInt8((pixel + pixel / (width * 32)) % 8 * 32) }
            if clear { bytes[3] = 0 }
            return bytes
        }
        func images(registers: Int?, clear: Bool = false) -> Int {
            var count = 0
            onSixel {
                KittyGraphics.withSixelStrips(registers: registers) {
                    let store = TerminalImageStore()
                    _ = store.placeholderRows(
                        token: "canvas", signature: Signature(name: "canvas"), columns: columns, rows: rows,
                        tiles: true, pixels: { (canvas(clear: clear), .rgba, width, height) })
                    count = store.imageCount
                }
            }
            return count
        }
        #expect(images(registers: nil) == 1, "no host has been measured to take strips")
        #expect(images(registers: 7) == 1)
        #expect(images(registers: 8) == 2)
        #expect(images(registers: 8, clear: true) == 1, "the background takes a register")
        #expect(images(registers: 9, clear: true) == 2)
    }
}
