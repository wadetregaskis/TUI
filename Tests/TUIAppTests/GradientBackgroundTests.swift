//  🖥️ TUI — A Terminal UI framework for Swift
//  GradientBackgroundTests.swift
//
//  `.background(gradient)`. The background is the harder half of the two: a
//  foreground replaces the colour a leaf was going to use, while a background
//  has to survive being interleaved with whatever the content already emitted.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing
import TUICore

@testable import TUIApp
@testable import TUIFoundation
@testable import TUITestSupport

@MainActor
@Suite("Gradient backgrounds")
struct GradientBackgroundTests {

    private let red = Color.rgb(255, 0, 0)
    private let blue = Color.rgb(0, 0, 255)

    private func context(width: Int = 20, height: Int = 6) -> RenderContext {
        let tui = TUIContext()
        var environment = EnvironmentValues()
        environment.palette = SystemPalette.green
        environment.focusManager = FocusManager()
        environment.applyRuntimeServices(from: tui)
        return RenderContext(
            availableWidth: width, availableHeight: height, environment: environment,
            tuiContext: tui)
    }

    /// The truecolor BACKGROUND of each visible cell, `nil` where none.
    private func fills(_ line: String) -> [String?] {
        var out: [String?] = []
        var current: String?
        var rest = Substring(line)
        while let escape = rest.firstIndex(of: "\u{1B}") {
            for character in rest[rest.startIndex..<escape] {
                out.append(contentsOf: repeatElement(current, count: character.terminalWidth))
            }
            rest = rest[escape...]
            guard let end = rest.firstIndex(of: "m") else { break }
            let body = rest[rest.index(rest.startIndex, offsetBy: 2)..<end]
            if let range = body.range(of: "48;2;") {
                current = body[range.upperBound...].split(separator: ";").prefix(3)
                    .joined(separator: ";")
            } else if body == "0" {
                current = nil
            }
            rest = rest[rest.index(after: end)...]
        }
        for character in rest {
            out.append(contentsOf: repeatElement(current, count: character.terminalWidth))
        }
        return out
    }

    /// One sample a cell, as on a terminal whose Block Elements fall short of
    /// the line: where they fill it, a row's bare cells are two samples each
    /// (`GradientHalfBlockTests`, decisions B95).
    @Test("A vertical ramp fills each row with one colour")
    func verticalFillsRows() {
        var oneSample = context()
        oneSample.environment.blockElementsFillTheLine = false
        let lines = renderToBuffer(
            Text(verbatim: "one\ntwo\nthree")
                .background(
                    LinearGradient(colors: [red, blue], startPoint: .top, endPoint: .bottom)),
            context: oneSample
        ).lines
        let rows = lines.prefix(3).map { Set(fills($0).compactMap { $0 }) }
        for (index, row) in rows.enumerated() {
            #expect(row.count == 1, "row \(index) was not one colour: \(row)")
        }
        #expect(rows[0] == ["255;0;0"])
        #expect(rows[2] == ["0;0;255"])
    }

    @Test("A horizontal ramp fills across a row")
    func horizontalFillsColumns() {
        let lines = renderToBuffer(
            Text(verbatim: "hello")
                .background(
                    LinearGradient(colors: [red, blue], startPoint: .leading, endPoint: .trailing)),
            context: context()
        ).lines
        let cells = fills(lines[0]).compactMap { $0 }
        #expect(cells.count == 5, "\(cells)")
        #expect(cells.first == "255;0;0")
        #expect(cells.last == "0;0;255")
        let blues = cells.map { Int($0.split(separator: ";").last ?? "0") ?? 0 }
        #expect(blues == blues.sorted(), "the fill did not run left to right: \(blues)")
    }

    /// The point of slicing rather than rebuilding: the content keeps its own
    /// colours through being cut at the ramp's boundaries.
    @Test("The content's own foreground survives the fill")
    func contentKeepsItsForeground() {
        let lines = renderToBuffer(
            Text(verbatim: "hello").foregroundStyle(Color.rgb(1, 2, 3))
                .background(
                    LinearGradient(colors: [red, blue], startPoint: .leading, endPoint: .trailing)),
            context: context()
        ).lines
        // Every cell of the word still asks for the stated ink.
        var seen = 0
        var rest = Substring(lines[0])
        while let range = rest.range(of: "38;2;1;2;3") {
            seen += 1
            rest = rest[range.upperBound...]
        }
        #expect(seen >= 1, "the foreground was lost: \(lines[0].debugDescription)")
        let cells = fills(lines[0]).compactMap { $0 }
        #expect(Set(cells).count > 1, "the background did not vary")
    }

    /// A horizontal ramp changes colour at nearly every column, so nearly every
    /// wide glyph has a boundary inside it. Cut there, each was drawn as two blank
    /// cells: `漢` disappeared, and so did the toggle mark iTerm2 draws (`⬛︎`),
    /// which is how a replayed tick (drawing the mark) and a render (drawing
    /// none) came to disagree under iTerm2 (`ReplayedRunFieldTests`, 2026-11-29).
    /// Kept whole, the glyph is on its first cell's colour, and the row is the
    /// width it was.
    @Test(
        "A wide glyph on a horizontal ramp is drawn, on its first cell's colour",
        arguments: [false, true])
    func wideGlyphsSurviveTheRamp(halfRows: Bool) {
        var context = context(width: 12)
        // With half rows, the bare cells beside the glyphs take two samples each
        // (`GradientHalfRows`), which cuts the row by another painter.
        context.environment.blockElementsFillTheLine = halfRows
        let line = renderToBuffer(
            Text(verbatim: "漢 x ⬛︎ 字")
                .background(
                    LinearGradient(colors: [red, blue], startPoint: .leading, endPoint: .trailing)),
            context: context
        ).lines[0]
        // Only the content's glyphs: a bare cell is a space, or with half rows a
        // half block.
        #expect(line.stripped.filter { "漢x⬛︎字".contains($0) } == "漢x⬛︎字", "\(line.debugDescription)")
        #expect(line.strippedLength == 10, "\(line.debugDescription)")
        let cells = fills(line)
        #expect(cells[0] != nil && cells[0] == cells[1], "\(cells)")
    }

    @Test("A plain colour background is unchanged")
    func plainColourIsUnchanged() {
        let gradient = renderToBuffer(
            Text(verbatim: "hi").background(Color.rgb(7, 8, 9)), context: context()
        ).lines
        #expect(Set(fills(gradient[0]).compactMap { $0 }) == ["7;8;9"])
    }

    /// A background under `.gradientExtent(.subtree)` resolves over the same
    /// rectangle a foreground would.
    @Test("A subtree extent reaches the background too")
    func subtreeExtentAppliesToBackgrounds() throws {
        let lines = renderToBuffer(
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: "aa").background(
                    LinearGradient(colors: [red, blue], startPoint: .top, endPoint: .bottom))
                Text(verbatim: "bb").background(
                    LinearGradient(colors: [red, blue], startPoint: .top, endPoint: .bottom))
                Text(verbatim: "cc").background(
                    LinearGradient(colors: [red, blue], startPoint: .top, endPoint: .bottom))
            }
            .gradientExtent(.subtree),
            context: context()
        ).lines
        let rows = lines.prefix(3).compactMap { fills($0).compactMap { $0 }.first }
        try #require(rows.count == 3)
        #expect(rows[0] == "255;0;0", "\(rows)")
        #expect(rows[2] == "0;0;255", "\(rows)")
    }
}
