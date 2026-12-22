//  🖥️ TUI — A Terminal UI framework for Swift
//  OverlayClearCellsTests.swift
//
//  What an overlay leaves clear — padding, a frame's room, a spacer, the gap
//  between two words — shows what it's laid over, as in SwiftUI
//  (`Tools/SwiftUIProbes/Padding in an overlay (LAUNCHER-5)/overlaypad.out`).
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport

@MainActor
@Suite("What an overlay leaves clear shows its base")
struct OverlayClearCellsTests {
    private static let base = "abcdefghij"

    private struct Badge: PreferenceKey {
        static let defaultValue = 0
        static func reduce(value: inout Int, nextValue: () -> Int) {}
    }

    private func render(_ view: some View) -> FrameBuffer {
        renderToBuffer(
            view,
            context: RenderContext(availableWidth: 40, availableHeight: 10, tuiContext: TUIContext())
                .isolatingRenderCache())
    }

    private func rows(_ view: some View) -> [String] {
        render(view).lines.map(\.stripped)
    }

    /// Three rows of the base's letters, for a layer to land on.
    private var board: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<3, id: \.self) { _ in Text(verbatim: Self.base) }
        }
    }

    @Test("Padding shows the base, on every side")
    func padding() {
        #expect(
            rows(board.overlay(alignment: .topLeading) { Text(verbatim: "X").padding(.top, 1).padding(.leading, 2) })
                == ["abcdefghij", "abXdefghij", "abcdefghij"])
        #expect(rows(board.overlay { Text(verbatim: "XY").padding(1) }) == ["abcdefghij", "abcdXYghij", "abcdefghij"])
    }

    @Test("The room a frame gives shows the base")
    func frame() {
        #expect(
            rows(board.overlay { Text(verbatim: "XY").frame(width: 8, height: 3, alignment: .center) })
                == ["abcdefghij", "abcdXYghij", "abcdefghij"])
        #expect(
            rows(board.overlay { Text(verbatim: "X").frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom) })[0]
                == Self.base)
    }

    @Test("A spacer shows the base")
    func spacer() {
        #expect(
            rows(Text(verbatim: Self.base).overlay { HStack(spacing: 0) { Text(verbatim: "X"); Spacer(); Text(verbatim: "Y") } })
                == ["XbcdefghiY"])
    }

    @Test("The gap between words shows the base")
    func gapBetweenWords() {
        #expect(rows(Text(verbatim: Self.base).overlay(alignment: .leading) { Text(verbatim: "X  Y") }) == ["XbcYefghij"])
    }

    @Test("overlayPreferenceValue lays its layer the same way")
    func preferenceLayer() {
        let view = Text(verbatim: Self.base).overlayPreferenceValue(Badge.self, alignment: .leading) { _ in
            Text(verbatim: "X").padding(.leading, 3)
        }
        #expect(rows(view) == ["abcXefghij"])
    }

    /// A blank the overlay does draw: on a field of its own, or with a line
    /// through it.
    @Test("A blank with a background, a reversal or an underline covers the base")
    func drawnBlanks() {
        func over(_ layer: some View) -> [String] { rows(Text(verbatim: Self.base).overlay(alignment: .leading) { layer }) }
        #expect(over(Text(verbatim: "X").padding(.horizontal, 1).background(Color.red)) == [" X defghij"])
        #expect(over(Text(verbatim: "X").padding(.horizontal, 1).background(Color.default)) == [" X defghij"])
        #expect(over(Text(verbatim: "X Y").inverted()) == ["X Ydefghij"])
        #expect(over(Text(verbatim: "X Y").underline()) == ["X Ydefghij"])
        #expect(over(Color.red.frame(width: 4, height: 1)) == ["    efghij"])
    }

    /// The base's styling runs on where the overlay leaves off, in a base
    /// whose row changes colour under the clear cells.
    @Test("The base keeps its colours under the cells left clear")
    func baseKeepsItsColours() {
        let red = Color.rgb(200, 10, 10)
        let blue = Color.rgb(10, 10, 200)
        let base = HStack(spacing: 0) {
            Text(verbatim: "abc").background(red)
            Text(verbatim: "def").background(blue)
        }
        let line = render(base.overlay(alignment: .leading) { Text(verbatim: "X").padding(.leading, 1).padding(.trailing, 3) }).lines[0]
        #expect(line.stripped == "aXcdef")
        #expect(line.columnsFieldShown(width: 6) == render(base).lines[0].columnsFieldShown(width: 6))
    }

    /// What plays in the base plays on beside the overlay's glyph, not only
    /// outside its box.
    @Test("A run of the base animates on under the cells left clear")
    func runUnderClearCells() {
        var spinner = FrameBuffer(lines: ["abcd"], width: 4)
        spinner.animatedCells = [
            AnimatedCellRun(offsetX: 0, offsetY: 0, width: 4, frames: ["abcd", "ABCD"], clock: .cursor)
        ]
        let buffer = render(BufferView(buffer: spinner).overlay(alignment: .leading) { Text(verbatim: "X").padding(.leading, 2) })
        #expect(buffer.lines.map(\.stripped) == ["abXd"])
        let played = Set(buffer.animatedCells.flatMap { $0.offsetX..<($0.offsetX + $0.width) })
        #expect(played == [0, 1, 3])
    }

    /// And a run of the overlay's own holds its cells, whatever the frame
    /// drawn holds there.
    @Test("A run of the overlay's own covers all its cells")
    func runOfTheOverlay() {
        var blinking = FrameBuffer(lines: ["    "], width: 4)
        blinking.animatedCells = [
            AnimatedCellRun(offsetX: 1, offsetY: 0, width: 2, frames: ["  ", "XY"], clock: .cursor)
        ]
        let buffer = render(Text(verbatim: "abcdef").overlay(alignment: .leading) { BufferView(buffer: blinking) })
        #expect(buffer.lines.map(\.stripped) == ["a  def"])
        #expect(buffer.animatedCells.map { $0.offsetX..<($0.offsetX + $0.width) } == [1..<3])
    }

    /// A faded overlay mixes with the base where it draws, and leaves the rest
    /// of it at full strength.
    @Test("A faded overlay leaves the cells it doesn't draw as they were")
    func fadedOverlay() {
        let ink = Color.rgb(200, 200, 200)
        let base = Text(verbatim: Self.base).foregroundStyle(ink).background(Color.rgb(0, 0, 100))
        let plain = render(base)
        let faded = render(
            base.overlay(alignment: .leading) {
                Text(verbatim: "X").foregroundStyle(Color.rgb(250, 0, 0)).padding(.leading, 2).opacity(0.5)
            })
        #expect(faded.lines.map(\.stripped) == ["abXdefghij"])
        #expect(faded.lines[0].columnsFieldShown(width: 10) == plain.lines[0].columnsFieldShown(width: 10))
        #expect(!faded.opacityRegions.contains { $0.isTranslucent }, "the fade was spent on the one cell")
    }

    /// A button is one target, the blanks in its label with it, and lifted once.
    @Test("What the overlay takes clicks for is lifted whole, once")
    func hitRegions() {
        let button = Button("Go now") {}.buttonStyle(.plain)
        let alone = render(button).hitTestRegions
        let laid = render(Text(verbatim: "abcdefghijkl").overlay(alignment: .leading) { button.padding(.leading, 2) })
        #expect(!alone.isEmpty)
        #expect(laid.hitTestRegions.count == alone.count)
        #expect(laid.hitTestRegions.map(\.width) == alone.map(\.width))
        #expect(laid.hitTestRegions.map(\.offsetX) == alone.map { $0.offsetX + 2 })
    }

    @Test("A layer larger than its base is still cut to it")
    func cutToTheBase() {
        #expect(rows(Text(verbatim: "abc").overlay(alignment: .leading) { Text(verbatim: "X").frame(width: 6, alignment: .leading) }) == ["Xbc"])
    }

    // MARK: - Cell by cell

    /// A row `width` cells wide, each stretch of it styled at random: blanks and
    /// letters, wide glyphs, fields, reversals and underlines.
    private static func randomLine(width: Int, blanks: Double, using random: inout ScanRandom) -> String {
        let styles = ["", "\u{1B}[31m", "\u{1B}[44m", "\u{1B}[48;2;9;80;20m", "\u{1B}[7m", "\u{1B}[4m", "\u{1B}[49m"]
        var line = ""
        var column = 0
        while column < width {
            let length = min(Int.random(in: 1...4, using: &random), width - column)
            let isBlank = Double.random(in: 0..<1, using: &random) < blanks
            let style = isBlank && Bool.random(using: &random) ? "" : styles.randomElement(using: &random) ?? ""
            let glyphs: String
            if isBlank {
                glyphs = String(repeating: " ", count: length)
            } else if length == 2 {
                glyphs = "\u{6F22}"
            } else {
                glyphs = String((0..<length).map { _ in "abcxyz".randomElement(using: &random) ?? "a" })
            }
            line += style + glyphs + (style.isEmpty ? "" : "\u{1B}[0m")
            column += length
        }
        return line
    }

    /// Every cell the layer leaves clear looks as the base's does, and every
    /// other as it does with the whole layer composited, blanks and all — but
    /// for the ink a plain blank is spelled in, which nobody can see. Laid a
    /// row in one walk, and — with a claim on the layer, over cells it leaves
    /// clear — a block at a time.
    @Test("Each cell is the layer's where it draws, and the base's where it doesn't")
    func cellByCell() {
        var random = ScanRandom(seed: 20_261_221)
        let environment = CompositeEnvironment(EnvironmentValues())
        for round in 0..<300 {
            let base = FrameBuffer(
                lines: (0..<3).map { _ in Self.randomLine(width: 16, blanks: 0.2, using: &random) }, width: 16)
            let layer = FrameBuffer(
                lines: (0..<2).map { _ in "  " + Self.randomLine(width: 9, blanks: 0.6, using: &random) }, width: 11)
            let at = (x: Int.random(in: 0...4, using: &random), y: Int.random(in: 0...1, using: &random))
            let whole = base.compositedCarryingClaimsOverNothing(with: layer, at: at, in: environment)
            var claiming = layer
            claiming.opacityRegions = [OpacityRegion(offsetX: 0, offsetY: 0, width: 2, height: 2, opacity: 0.5)]
            for (name, layer) in [("one walk", layer), ("blocks", claiming)] {
                let result = base.composited(withDrawnCellsOf: layer, at: at, in: environment)
                #expect(result.width == 16 && result.height == 3)
                #expect(result.opacityRegions.isEmpty, "\(name), round \(round)")
                for row in 0..<3 {
                    let clear =
                        layer.lines.indices.contains(row - at.y)
                        ? layer.lines[row - at.y].columnsShowingNothing(width: 11) : []
                    func isDrawn(_ column: Int) -> Bool {
                        clear.indices.contains(column - at.x) && !clear[column - at.x]
                    }
                    func looks(of buffer: FrameBuffer) -> [PaintedCell] {
                        paintedCells(buffer.lines[row]).map { PaintedCell(glyph: $0.glyph, state: $0.visibleState) }
                    }
                    let (under, over, looks) = (looks(of: base), looks(of: whole), looks(of: result))
                    // A wide glyph of the base the layer covers half of is
                    // blanked, its other cell with it.
                    let isWide = under.map { $0.glyph == "\u{6F22}" }
                    for column in 0..<16 where isDrawn(column) || !isWide[column] {
                        let expected = isDrawn(column) ? over[column] : under[column]
                        #expect(
                            looks[column] == expected,
                            """
                            \(name), round \(round), column \(column) of row \(row) at \(at)
                            base  \(base.lines[row].debugDescription)
                            layer \(clear.isEmpty ? "-" : layer.lines[row - at.y].debugDescription)
                            whole \(whole.lines[row].debugDescription)
                            got   \(result.lines[row].debugDescription)
                            """)
                    }
                }
            }
        }
    }
}
