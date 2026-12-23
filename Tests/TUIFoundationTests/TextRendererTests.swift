//  🖥️ TUI — A Terminal UI framework for Swift
//  TextRendererTests.swift
//
//  `TextRenderer`, `Text.Layout`, `customAttribute` and the `GraphicsContext`
//  a renderer draws with (the owner's TEXT-EFFECTS ruling, 2026-10-28).
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport

/// Hands back the layout it was given, and draws it as it is.
private final class LayoutProbe: @unchecked Sendable {
    var layout: Text.Layout?
}

private struct Recording: TextRenderer {
    let probe: LayoutProbe
    var animatableData = EmptyAnimatableData()

    func draw(layout: Text.Layout, in ctx: inout GraphicsContext) {
        probe.layout = layout
        for line in layout { ctx.draw(line) }
    }
}

/// Draws each glyph through `body`.
private struct PerGlyph: TextRenderer {
    let body: @Sendable (Int, Text.Layout.RunSlice, inout GraphicsContext) -> Void
    var animatableData = EmptyAnimatableData()

    func draw(layout: Text.Layout, in ctx: inout GraphicsContext) {
        var index = 0
        for line in layout {
            for run in line {
                for glyph in run {
                    var copy = ctx
                    body(index, glyph, &copy)
                    index += 1
                }
            }
        }
    }
}

private struct Emphasis: TextAttribute {}

private struct Tag: TextAttribute {
    let value: String
}

@MainActor
@Suite("Text renderers", .serialized, .rendersEnglishUI)
struct TextRendererTests {
    private func rendered(_ view: some View, width: Int = 20, height: Int = 4) -> FrameBuffer {
        renderToBuffer(view, context: makeBareRenderContext(width: width, height: height))
    }

    private func screen(_ view: some View, width: Int = 20, height: Int = 4) -> String {
        rendered(view, width: width, height: height).lines.map(\.stripped).joined(separator: "\n")
    }

    @Test("A renderer that draws every line draws the text as it was")
    func identity() {
        let probe = LayoutProbe()
        let plain = screen(Text(verbatim: "Hello world"))
        let drawn = screen(Text(verbatim: "Hello world").textRenderer(Recording(probe: probe)))
        #expect(drawn == plain)
        #expect(probe.layout?.count == 1)
    }

    @Test("Lines, runs and glyphs: wrapped lines, a run per style, a glyph per grapheme")
    func layoutShape() throws {
        let probe = LayoutProbe()
        let text = Text("\(Text(verbatim: "abc "))\(Text(verbatim: "def").bold())\(Text(verbatim: " ghij klm"))")
        _ = rendered(text.textRenderer(Recording(probe: probe)), width: 10)
        let layout = try #require(probe.layout)
        try #require(layout.count == 2, "\(layout.map { $0.map { $0.glyphs.map(\.character).joined() } })")
        let first = layout[0]
        try #require(first.count == 2, "plain, then bold: the wrap drops the space after it")
        #expect(first[1].glyphs.map(\.character).joined() == "def")
        #expect(first[1].typographicBounds.rect == CGRect(x: 4, y: 0, width: 3, height: 1))
        #expect(layout[1].origin == CGPoint(x: 0, y: 1))
        #expect(!layout.isTruncated)
    }

    @Test("A wide character is one glyph two cells wide")
    func wideGlyph() throws {
        let probe = LayoutProbe()
        _ = rendered(Text(verbatim: "a漢b").textRenderer(Recording(probe: probe)))
        let run = try #require(probe.layout?.first?.first)
        try #require(run.count == 3)
        #expect(run[1].typographicBounds.width == 2)
        #expect(run[2].typographicBounds.origin.x == 3)
    }

    @Test("A custom attribute is found on its span's runs, and only there")
    func customAttribute() throws {
        let probe = LayoutProbe()
        let text = Text("\(Text(verbatim: "plain "))\(Text(verbatim: "loud").customAttribute(Emphasis()))")
        _ = rendered(text.textRenderer(Recording(probe: probe)))
        let runs = Array(try #require(probe.layout?.first))
        try #require(runs.count == 2)
        #expect(runs[0][Emphasis.self] == nil)
        #expect(runs[1][Emphasis.self] != nil)
        #expect(runs[1].glyphs.map(\.character).joined() == "loud")
    }

    /// SwiftUI's renderer reads the last written (measured, macOS 15.8.3:
    /// `Tools/SwiftUIProbes/Text foregroundStyle levels (TXTFG)/stacked.out`),
    /// where a `Text`'s style modifiers keep the first.
    @Test("Of two custom attributes of a type, the last written is the one a run carries")
    func lastCustomAttributeWins() throws {
        let probe = LayoutProbe()
        let text = Text(verbatim: "tagged").customAttribute(Tag(value: "first")).customAttribute(Tag(value: "last"))
        _ = rendered(text.textRenderer(Recording(probe: probe)))
        #expect(try #require(probe.layout?.first?.first)[Tag.self]?.value == "last")
        let whole = Text("\(Text(verbatim: "a ").customAttribute(Tag(value: "fragment")))\(Text(verbatim: "b"))")
            .customAttribute(Tag(value: "whole"))
        _ = rendered(whole.textRenderer(Recording(probe: probe)))
        let runs = Array(try #require(probe.layout?.first))
        #expect(!runs.isEmpty && runs.allSatisfy { $0[Tag.self]?.value == "whole" },
            "the whole's replaces the fragment's: \(runs.map { $0[Tag.self]?.value })")
    }

    @Test("A truncated text says so")
    func truncated() throws {
        let probe = LayoutProbe()
        _ = rendered(Text(verbatim: "a long line of text").lineLimit(1).textRenderer(Recording(probe: probe)), width: 8)
        #expect(probe.layout?.isTruncated == true)
    }

    @Test("A text cut at its head or middle keeps each glyph's attributes and place", arguments: [
        Text.TruncationMode.head, .middle,
    ])
    func cutBeforeTheEnd(mode: Text.TruncationMode) throws {
        let probe = LayoutProbe()
        let text = Text("/Users/robot/\(Text(verbatim: "report.txt").customAttribute(Emphasis()))")
        _ = rendered(text.lineLimit(1).truncationMode(mode).textRenderer(Recording(probe: probe)), width: 11)
        let layout = try #require(probe.layout)
        let line = try #require(layout.first)
        #expect(layout.isTruncated)
        let marked = line.filter { $0[Emphasis.self] != nil }.flatMap(\.glyphs)
        let words = marked.map(\.character).joined()
        #expect(words == (mode == .head ? "…report.txt" : "t.txt"), "\(words)")
        // Counted from the first: "/Users/robot/" is 13, "report.txt" 10.
        #expect(marked.suffix(5).map(\.characterIndex.offset) == [18, 19, 20, 21, 22])
    }

    @Test("A glyph drawn as another character keeps its place")
    func replacedGlyph() {
        let drawn = screen(
            Text(verbatim: "abc").textRenderer(PerGlyph { index, glyph, ctx in
                if index == 1 { ctx.drawSubstituting("▓", for: glyph) } else { ctx.draw(glyph) }
            }))
        #expect(drawn.hasPrefix("a▓c"), "\(drawn)")
    }

    @Test("A glyph not drawn leaves its cell blank")
    func skippedGlyph() {
        let drawn = screen(Text(verbatim: "abc").textRenderer(PerGlyph { index, glyph, ctx in
            if index != 1 { ctx.draw(glyph) }
        }))
        #expect(drawn.hasPrefix("a c"), "\(drawn)")
    }

    @Test("A translation moves a glyph by whole cells, rounded")
    func translation() {
        // `a` moved 1.4 cells right lands on `b`'s cell, which is not drawn.
        let drawn = screen(
            Text(verbatim: "abc").textRenderer(PerGlyph { index, glyph, ctx in
                if index == 0 { ctx.translateBy(x: 1.4, y: 0) }
                if index != 1 { ctx.draw(glyph) }
            }))
        #expect(drawn.hasPrefix(" ac"), "\(drawn)")
    }

    @Test("A glyph drawn above the frame floats over what is there, and the text's size is its own")
    func outsideTheFrame() {
        let buffer = rendered(
            Text(verbatim: "abc").textRenderer(PerGlyph { index, glyph, ctx in
                if index == 1 { ctx.translateBy(x: 0, y: -1) }
                ctx.draw(glyph)
            }))
        #expect(buffer.width == 3 && buffer.height == 1)
        #expect(!buffer.overlays.isEmpty, "drawn past its frame, the text floats")
    }

    @Test("Opacity claims the cell's fade for the compositor")
    func opacityClaims() {
        let buffer = rendered(
            Text(verbatim: "abc").textRenderer(PerGlyph { index, glyph, ctx in
                if index == 0 { ctx.opacity = 0.5 }
                ctx.draw(glyph)
            }))
        #expect(buffer.opacityRegions.count == 1)
        #expect(buffer.opacityRegions.first?.offsetX == 0 && buffer.opacityRegions.first?.opacity == 0.5)
    }

    @Test("A filter changes a glyph's colours as the colour effect would")
    func filter() {
        let buffer = rendered(
            Text(verbatim: "a").foregroundStyle(Color.rgb(200, 100, 50)).textRenderer(PerGlyph { _, glyph, ctx in
                ctx.addFilter(.colorInvert())
                ctx.draw(glyph)
            }))
        #expect(buffer.lines[0].contains("38;2;55;155;205"), "\(buffer.lines[0].debugDescription)")
    }

    @Test("A filtered glyph's underline with no colour of its own stays the text's colour")
    func filterLeavesUnsetUnderlineColour() {
        let buffer = ColorDepth.withCurrent(.truecolor) {
            rendered(
                Text(verbatim: "a").foregroundStyle(Color.rgb(200, 100, 50)).underline()
                    .textRenderer(PerGlyph { _, glyph, ctx in
                        ctx.addFilter(.colorInvert())
                        ctx.draw(glyph)
                    }))
        }
        #expect(buffer.lines[0].contains("38;2;55;155;205"), "\(buffer.lines[0].debugDescription)")
        #expect(!buffer.lines[0].contains("58"), "\(buffer.lines[0].debugDescription)")
    }

    @Test("A filter changes a glyph's colours at 256-colour depth and emits 256-colour codes")
    func filterAtPalette256() throws {
        try ColorDepth.withCurrent(.palette256) {
            let view = Text(verbatim: "abcd")
                .foregroundStyle(.palette.accent)
                .textRenderer(PerGlyph { index, glyph, ctx in
                    ctx.addFilter(.hueRotation(.degrees(Double(index) * 90)))
                    ctx.draw(glyph)
                })
            let line = rendered(view, width: 8, height: 1).lines[0]
            #expect(!line.contains("38;2;"), "256-colour depth must not emit truecolour: \(line.debugDescription)")
            var foregrounds: [SGRState.Colour?] = []
            var state = SGRState()
            _ = line.forEachANSISegment { segment in
                switch segment {
                case .ansi(let sequence, let isSGR):
                    if isSGR { state.apply(sequence) }
                case .visible:
                    foregrounds.append(state.foregroundColour)
                }
                return true
            }
            try #require(foregrounds.count == 4)
            #expect(
                foregrounds.contains { $0 != foregrounds[0] },
                "hue rotation across glyphs must change the 256-colour foreground: \(foregrounds)")
        }
    }

    @Test("Cell attributes are stated over a run's own")
    func cellAttributes() {
        let buffer = rendered(
            Text(verbatim: "ab").textRenderer(PerGlyph { index, glyph, ctx in
                if index == 1 { ctx.textAttributes.underline = true }
                ctx.draw(glyph)
            }))
        let line = buffer.lines[0]
        let a = line.range(of: "a")!, b = line.range(of: "b")!
        #expect(line[a.upperBound..<b.lowerBound].contains("4"), "underline turned on before b: \(line.debugDescription)")
    }

    /// A live text draws its reading at this frame, not its own words; its
    /// layout is built from what it draws, or every glyph is unmatched and the
    /// text reads as cut short (2026-10-29 review).
    @Test("A live text's layout is built from the words it draws")
    func liveTextLayout() throws {
        let probe = LayoutProbe()
        let base = Date(timeIntervalSinceNow: -3_725)
        let text = Text("Ran \(Text(base, style: .relative))")
        let shown = screen(text).trimmingCharacters(in: .whitespacesAndNewlines)
        _ = rendered(text.textRenderer(Recording(probe: probe)))
        let layout = try #require(probe.layout)
        let glyphs = layout.flatMap { line in line.flatMap { run in run.glyphs.map(\.character) } }.joined()
        #expect(glyphs == shown)
        #expect(!layout.isTruncated)
    }

    @Test("A glyph moved far past the text's frame is not drawn, and a huge move does not trap")
    func farGlyphsDropped() {
        // The largest finite, not a literal such as 1e300: `CGFloat` is a `Float`
        // where words are 32 bits (wasm32), and 1e300 is infinite there.
        for distance: CGFloat in [1e7, .greatestFiniteMagnitude, .infinity, .nan] {
            let buffer = rendered(
                Text(verbatim: "ab").textRenderer(PerGlyph { index, glyph, ctx in
                    if index == 1 { ctx.translateBy(x: distance, y: distance) }
                    ctx.draw(glyph)
                }))
            #expect(buffer.width == 2 && buffer.height == 1, "\(distance): \(buffer.width)×\(buffer.height)")
        }
    }

    @Test("A zero-width grapheme takes no cell: it rides with the glyph before it")
    func zeroWidthGrapheme() throws {
        let probe = LayoutProbe()
        let buffer = rendered(Text(verbatim: "a\u{200B}b\u{200E}c").textRenderer(Recording(probe: probe)))
        let run = try #require(probe.layout?.first?.first)
        #expect(run.glyphs.map(\.character) == ["a\u{200B}", "b\u{200E}", "c"] as [String])
        #expect(run.glyphs.map(\.column) == [0, 1, 2] as [Int])
        #expect(run.glyphs.map(\.characterIndex.offset) == [0, 2, 4] as [Int], "the marks still count among the words")
        #expect(buffer.width == 3 && buffer.overlays.isEmpty, "drawn in its own frame, not displaced")
        #expect(buffer.lines[0].strippedLength == buffer.lineWidths?[0] ?? buffer.width)
        #expect(ScreenSelection.cells(of: buffer.lines[0]) == ["a", "b", "c"] as [Character?], "a mark draws in no cell of its own")
    }

    @Test("A text's own translucent colour keeps its alpha under a renderer: the same picture over a field")
    func ownAlphaClaims() {
        let text = Text(verbatim: "Ghost").foregroundStyle(Color.rgb(255, 0, 0).opacity(0.3))
        let redrawn = rendered(text.textRenderer(Recording(probe: LayoutProbe())))
        #expect(redrawn.opacityRegions.contains { $0.inkOpacity < 1 }, "\(redrawn.opacityRegions)")
        func overField(_ view: some View) -> [String] {
            ColorDepth.withCurrent(.truecolor) {
                rendered(ZStack(alignment: .topLeading) { Color.rgb(0, 0, 255); view }, width: 5, height: 1).lines
            }
        }
        #expect(overField(text.textRenderer(Recording(probe: LayoutProbe()))) == overField(text))
    }

    @Test("A glyph drawn elsewhere takes its text's alpha along")
    func movedGlyphKeepsAlpha() {
        let buffer = rendered(
            Text(verbatim: "abcd").foregroundStyle(Color.rgb(255, 0, 0).opacity(0.3)).textRenderer(PerGlyph { index, glyph, ctx in
                if index == 0 { ctx.translateBy(x: 3, y: 0) }
                if index != 3 { ctx.draw(glyph) }
            }))
        let claimed = Set(buffer.opacityRegions.filter { $0.inkOpacity < 1 }.flatMap { $0.offsetX..<($0.offsetX + $0.width) })
        #expect(claimed == [1, 2, 3], "b and c where they were, a where it was moved to: \(buffer.opacityRegions)")
    }
}
