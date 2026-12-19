//  🖥️ TUI — A Terminal UI framework for Swift
//  CanvasSetCellStyleTests.swift
//
//  `GraphicsContext.setCell` states a cell's colours on its style directly,
//  where it used to spell each as an escape sequence and parse it back. The
//  pin that the bytes it draws did not change: every kind of colour, as ink
//  and as field, at every depth, against a cell written with the style the
//  sequences parse to.
//
//  Created by Wade Tregaskis
//  License: MIT

#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUIStyling
@testable import TUITestSupport

@MainActor
@Suite("setCell draws the colours its escape sequences would")
struct CanvasSetCellStyleTests {
    /// Every kind of colour a cell can be given: named, indexed, 24-bit, a
    /// palette role, the terminal's own three, and a translucent one, which a
    /// cell spells opaque.
    private static let colours: [Color?] = [
        nil, .ansi(.red), .ansi(.brightBlue), .palette256(208), .palette256(17), .rgb(10, 200, 30),
        .rgb(255, 255, 255), .rgb(0, 0, 0), .primary, .accentColor, .default, .terminalForeground,
        .terminalBackground, .rgb(200, 40, 90).opacity(0.5),
    ]

    /// The style the sequences parse to: how `setCell` built a cell's style
    /// before it stated the colours.
    private static func parsedStyle(foreground: Color?, background: Color?, palette: any Palette) -> SGRState {
        var style = SGRState()
        if let foreground {
            let codes = foreground.resolve(with: palette).opaqueSpelling.foregroundCodes()
            style.apply("\u{1B}[" + codes.joined(separator: ";") + "m")
        }
        if let background { style.apply(background.resolve(with: palette).opaqueSpelling.backgroundEscape()) }
        return style
    }

    @Test(
        "Every pair of colours, at every depth, draws byte for byte as its parsed sequences",
        arguments: [ColorDepth.truecolor, .palette256, .basic16, .noColor])
    func matchesTheParsedSequences(depth: ColorDepth) {
        let colours = Self.colours
        let columns = colours.count
        let stated = Canvas { context, _ in
            for (row, foreground) in colours.enumerated() {
                for (column, background) in colours.enumerated() {
                    context.setCell(column: column, row: row, to: "┼", foreground: foreground, background: background)
                }
            }
        }
        let parsed = Canvas { context, _ in
            let palette = context.environment.palette
            for (row, foreground) in colours.enumerated() {
                for (column, background) in colours.enumerated() {
                    let style = Self.parsedStyle(foreground: foreground, background: background, palette: palette)
                    context.writeGlyph("┼", width: 1, style: style, column: column, row: row)
                }
            }
        }
        let expected = canvasDrawn(parsed, columns: columns, rows: columns, depth: depth)
        let drawn = canvasDrawn(stated, columns: columns, rows: columns, depth: depth)
        #expect(drawn.lines.count == columns)
        for (row, line) in drawn.lines.enumerated() {
            #expect(
                line == expected.lines[row],
                "ink \(String(describing: colours[row])) at \(depth): \(line.debugDescription) vs \(expected.lines[row].debugDescription)")
        }
    }
}
