//  🖥️ TUI — A Terminal UI framework for Swift
//  StackClearCellsTests.swift
//
//  What a view leaves clear — padding, a frame's room, a spacer, the gap
//  between two words — shows what is beneath it in a `ZStack`, over a
//  `.background { }` and in a custom layout, as in SwiftUI
//  (`Tools/SwiftUIProbes/Room in a ZStack and over a background
//  (ZSTACK-CLEAR)/zstackclear.out`). `OverlayClearCellsTests` asks the same of
//  an `.overlay`, and checks the composite they share cell by cell.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport

@MainActor
@Suite("What a view leaves clear shows what is beneath it")
struct StackClearCellsTests {
    private static let ground = "abcdefghij"

    /// Three rows of letters to land on.
    private var ground: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<3, id: \.self) { _ in Text(verbatim: Self.ground) }
        }
    }

    private func render(_ view: some View) -> FrameBuffer {
        renderToBuffer(
            view,
            context: RenderContext(availableWidth: 40, availableHeight: 10, tuiContext: TUIContext())
                .isolatingRenderCache())
    }

    /// The rows of `layer` over the ground, by each container that lays one
    /// view over another.
    private func rows(over layer: some View) -> [(name: String, rows: [String])] {
        let views: [(String, FrameBuffer)] = [
            ("ZStack", render(ZStack(alignment: .topLeading) { ground; layer })),
            (
                "background",
                render(
                    layer.frame(width: 10, height: 3, alignment: .topLeading)
                        .background(alignment: .topLeading) { ground })
            ),
            ("Layout", render(Piled { ground; layer })),
        ]
        return views.map { ($0.0, $0.1.lines.map(\.stripped)) }
    }

    /// Every subview at the top-leading corner, over the one before it.
    private struct Piled: Layout {
        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> ViewSize {
            subviews.first?.sizeThatFits(proposal) ?? .fixed(0, 0)
        }

        func placeSubviews(in bounds: CellRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            for subview in subviews { subview.place(at: bounds.origin, proposal: proposal) }
        }
    }

    private func expect(_ layer: some View, shows expected: [String], sourceLocation: SourceLocation = #_sourceLocation) {
        for (name, rows) in rows(over: layer) {
            #expect(rows == expected, "\(name)", sourceLocation: sourceLocation)
        }
    }

    @Test("Padding shows what is beneath, on every side")
    func padding() {
        expect(Text(verbatim: "XY").padding(1), shows: ["abcdefghij", "aXYdefghij", "abcdefghij"])
    }

    @Test("The room a frame gives shows what is beneath")
    func frame() {
        expect(
            Text(verbatim: "XY").frame(width: 8, height: 3, alignment: .center),
            shows: ["abcdefghij", "abcXYfghij", "abcdefghij"])
    }

    @Test("A spacer shows what is beneath")
    func spacer() {
        expect(
            HStack(spacing: 0) { Text(verbatim: "X"); Spacer(minLength: 0); Text(verbatim: "Y") }.frame(width: 10),
            shows: ["XbcdefghiY", "abcdefghij", "abcdefghij"])
    }

    @Test("The gap between words shows what is beneath")
    func gapBetweenWords() {
        expect(Text(verbatim: "X  Y"), shows: ["XbcYefghij", "abcdefghij", "abcdefghij"])
    }

    @Test("A blank with a background, a reversal or an underline covers")
    func drawnBlanks() {
        let rest = ["abcdefghij", "abcdefghij"]
        expect(Text(verbatim: "X").padding(.horizontal, 1).background(Color.red), shows: [" X defghij"] + rest)
        expect(Text(verbatim: "X").padding(.horizontal, 1).background(Color.default), shows: [" X defghij"] + rest)
        expect(Text(verbatim: "X Y").inverted(), shows: ["X Ydefghij"] + rest)
        expect(Text(verbatim: "X Y").underline(), shows: ["X Ydefghij"] + rest)
        expect(Color.red.frame(width: 4, height: 1), shows: ["    efghij"] + rest)
    }

    /// Each layer in turn, by z-index.
    @Test("Several layers each show through the ones above")
    func severalLayers() {
        let view = ZStack(alignment: .topLeading) {
            Text(verbatim: "Z").padding(.leading, 4).zIndex(1)
            Text(verbatim: Self.ground)
            Text(verbatim: "X  Y")
        }
        #expect(render(view).lines.map(\.stripped) == ["XbcYZfghij"])
    }

    /// What plays beneath plays on beside the layer's glyph, not only outside
    /// its box.
    @Test("A run beneath animates on under the cells left clear")
    func runUnderClearCells() {
        var spinner = FrameBuffer(lines: ["abcd"], width: 4)
        spinner.animatedCells = [
            AnimatedCellRun(offsetX: 0, offsetY: 0, width: 4, frames: ["abcd", "ABCD"], clock: .cursor)
        ]
        let layer = Text(verbatim: "X").padding(.leading, 2).padding(.trailing, 1)
        for buffer in [
            render(ZStack(alignment: .leading) { BufferView(buffer: spinner); layer }),
            render(layer.background { BufferView(buffer: spinner) }),
        ] {
            #expect(buffer.lines.map(\.stripped) == ["abXd"])
            let played = Set(buffer.animatedCells.flatMap { $0.offsetX..<($0.offsetX + $0.width) })
            #expect(played == [0, 1, 3])
        }
    }

    /// The canvas still holds all of a child it lays past its edge, the cells
    /// left clear with the rest.
    @Test("A canvas grows to hold a layer's clear cells")
    func growth() {
        var canvas = FrameBuffer(lines: ["abcd"], width: 4)
        canvas.composite(
            drawnCellsOf: FrameBuffer(lines: ["X   ", "    "], width: 4), at: (x: 2, y: 0),
            in: CompositeEnvironment(EnvironmentValues()))
        #expect(canvas.width == 6 && canvas.height == 2)
        #expect(canvas.lines.map(\.stripped) == ["abXd  ", "      "])
    }

    /// A row with nothing under its clear cells is laid whole, which must look
    /// as it does laid in pieces.
    @Test("Over colours alone, a label keeps each one behind it, its spaces too")
    func overColoursAlone() {
        let colours = HStack(spacing: 0) {
            Color.rgb(1, 2, 3).frame(width: 2, height: 1)
            Color.rgb(4, 5, 6).frame(width: 2, height: 1)
        }
        let buffer = render(ZStack(alignment: .topLeading) { colours; Text(verbatim: "X  Y") })
        let cells = paintedCells(buffer.lines[0])
        #expect(cells.map(\.glyph) == ["X", " ", " ", "Y"])
        let (left, right) = (renderedBackground(of: .rgb(1, 2, 3)), renderedBackground(of: .rgb(4, 5, 6)))
        #expect(cells.map(\.background) == [left, left, right, right])
    }

    /// What shows through one row and not the next, and what only looks blank.
    @Test("What is under a label's spaces shows, whatever is beside it")
    func besideAndBeneath() {
        func over(_ beneath: some View) -> [String] {
            let label = Text(verbatim: "X  Y\nX  Y")
            return render(ZStack(alignment: .topLeading) { beneath; label }).lines
        }
        #expect(over(Text(verbatim: "    ab\n .. cd")).map(\.stripped) == ["X  Yab", "X..Ycd"])
        #expect(over(Text(verbatim: "é   ab\né日 cd")).map(\.stripped) == ["X  Yab", "X日Ycd"])
        #expect(over(Text(verbatim: "ab").padding(.leading, 4)).map(\.stripped) == ["X  Yab", "X  Y  "])
        // A ruled or reversed blank is a drawing.
        let ruled = over(Text(verbatim: "    \n    ").strikethrough())
        let ruledCells = paintedCells(ruled[0]).map(\.state.paintsInkOnBlankCell)
        #expect(ruledCells[1...2] == [true, true], "\(ruled)")
    }
}
