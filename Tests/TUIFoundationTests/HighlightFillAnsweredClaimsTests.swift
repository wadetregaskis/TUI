//  🖥️ TUI — A Terminal UI framework for Swift
//  HighlightFillAnsweredClaimsTests.swift
//
//  A highlight painted behind a canvas — a focused `.focusable()` view's tint —
//  drops the claims its opaque fill answers by itself: a blank cell's, which
//  hands the cell's field back to what is behind it, where the fill already is.
//  Resolved, they rebuilt every row of the canvas for every colour of the
//  breath. The look must not change, and the breath must be painted, not
//  resolved again.
//
//  Created by Wade Tregaskis
//  License: MIT

#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUIStyling
@testable import TUITestSupport

@MainActor
@Suite("A highlight's fill answers a canvas's blank cells by itself")
struct HighlightFillAnsweredClaimsTests {
    private static let columns = 12
    private static let rows = 3
    private static let fill = Color.rgb(22, 111, 22)

    /// A canvas with every kind of cell a fill meets: blank, filled whole, an
    /// edge a fill covers part of, a translucent fill, and text on blank cells.
    private static let canvas = Canvas { context, _ in
        context.fill(Path(CGRect(x: 4, y: 0, width: 3, height: 6)), with: .color(.rgb(200, 40, 40)))
        context.fill(Path(CGRect(x: 8, y: 0, width: 1.5, height: 2)), with: .color(.rgb(40, 40, 200)))
        context.fill(Path(CGRect(x: 8, y: 2, width: 2, height: 2)), with: .color(.rgb(40, 200, 40).opacity(0.6)))
        context.draw(Text(verbatim: "abc"), at: CGPoint(x: 0, y: 4), anchor: .topLeading)
    }

    private var palette: any Palette { EnvironmentValues().palette }

    /// `label`'s lines, squared off, on `colour`, as the highlight paints them.
    private func painted(_ label: FrameBuffer, _ plain: [String], on colour: Color) -> FrameBuffer {
        var bar = label
        bar.lines = plain.map { ANSIRenderer.applyPersistentBackground($0, color: colour) + ANSIRenderer.reset }
        return bar
    }

    /// What each cell shows once the root has spent every claim left.
    private func shown(_ buffer: FrameBuffer) -> [[String]] {
        let root = buffer.resolvingOpacity(surface: palette.background, palette: palette)
        return root.lines.map { line in
            paintedCells(line).map { "\($0.glyph)|\($0.visibleState.rendered(changingFrom: SGRState()))" }
        }
    }

    @Test("Dropped, the claims change no cell's look, and are the blank cells'")
    func lookUnchanged() {
        withColorDepth(.truecolor) {
            let label = canvasDrawn(Self.canvas, columns: Self.columns, rows: Self.rows)
            let plain = label.lines.map { $0.padToVisibleWidth(Self.columns) }
            let dropped = label.droppingClaimsAnOpaqueFillAnswers(unpainted: plain)
            #expect(dropped.opacityRegions.count < label.opacityRegions.count, "no claim dropped")
            #expect(dropped.hasFadeOnWhatIsBehind, "the translucent fill's claim went with the blank cells'")
            let resolved = painted(label, plain, on: Self.fill).resolvingOpacity(
                onOpaqueFill: { nil }, unpainted: plain, surface: Self.fill, palette: palette)
            let answered = painted(dropped, plain, on: Self.fill).resolvingOpacity(
                onOpaqueFill: { nil }, unpainted: plain, surface: Self.fill, palette: palette)
            #expect(shown(answered) == shown(resolved))
        }
    }

    @Test("A claim over a field the content states, or over a run, is kept")
    func keepsWhatTheFillDoesNotAnswer() {
        // Columns 0–1 state a field of their own; 2–3 are blank.
        var label = FrameBuffer(lines: ["\u{1B}[48;2;9;9;9mab\u{1B}[0m  "], width: 4, lineWidths: [4])
        let handBack = { (column: Int) in
            OpacityRegion(offsetX: column, offsetY: 0, width: 2, height: 1, opacity: 1, fieldOpacity: 0)
        }
        label.opacityRegions = [handBack(0), handBack(2)]
        let plain = label.lines
        #expect(label.droppingClaimsAnOpaqueFillAnswers(unpainted: plain).opacityRegions == [handBack(0)])
        label.animatedCells = [AnimatedCellRun(offsetX: 3, offsetY: 0, width: 1, frames: ["x", "y"], clock: .content)]
        #expect(label.droppingClaimsAnOpaqueFillAnswers(unpainted: plain).opacityRegions == label.opacityRegions)
    }

    @Test("A breathing tint behind a canvas paints each colour of its breath, rather than resolving it")
    func breathIsPainted() throws {
        try withColorDepth(.truecolor) {
            let context = makeRenderContext(width: Self.columns, height: Self.rows) { environment, _ in
                environment.animationScheduler = AnimationScheduler()
                environment.volatileReadTracker = VolatileReadTracker()
            }
            // Blank cells and whole fills alone: nothing a fill does not answer.
            let canvas = Canvas { context, _ in
                context.fill(Path(CGRect(x: 4, y: 0, width: 3, height: 6)), with: .color(.rgb(200, 40, 40)))
            }
            let label = canvasDrawn(canvas, columns: Self.columns, rows: Self.rows)
            #expect(label.hasFadeOnWhatIsBehind, "the canvas claims none of its blank cells")
            let breath = palette.focusWashEmphasis(appearsActive: true)
            let drawn = label.onHighlight(breath, width: Self.columns, wakeToken: "test", context: context)
            #expect(drawn.animatedCells.count == Self.rows, "the tint does not breathe")
            for run in drawn.animatedCells {
                let plain = label.lines[run.offsetY].padToVisibleWidth(Self.columns)
                for frame in run.frames {
                    let field = try #require(paintedCells(frame).first?.state.backgroundColour)
                    guard case .rgb(let red, let green, let blue) = field else {
                        Issue.record("a frame's field is \(field)")
                        continue
                    }
                    let colour = Color.rgb(UInt8(red), UInt8(green), UInt8(blue))
                    #expect(
                        frame == ANSIRenderer.applyPersistentBackground(plain, color: colour) + ANSIRenderer.reset,
                        "row \(run.offsetY) resolved: \(frame.debugDescription)")
                }
            }
        }
    }
}
