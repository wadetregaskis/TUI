//  🖥️ TUI — A Terminal UI framework for Swift
//  ANSIRendererFullTests.swift
//
//  Comprehensive tests for ANSIRenderer: style rendering, color codes,
//  cursor control, screen control, and convenience methods.
//
//  Created by LAYERED.work
//  License: MIT

import Testing

@testable import TUICore
@testable import TUIFoundation
@testable import TUIStyling
@testable import TUITestSupport

// MARK: - Style Rendering Tests

@MainActor
@Suite("ANSIRenderer Style Rendering Tests")
struct ANSIRendererStyleTests {

    @Test("Plain text without style returns unchanged")
    func plainText() {
        let result = ANSIRenderer.render("Hello", with: TextStyle())
        #expect(result == "Hello")
    }

    fileprivate struct AttributeCase: CustomTestStringConvertible, Sendable {
        let testDescription: String
        let sample: String
        let code: String
        let apply: @Sendable (inout TextStyle) -> Void
    }

    fileprivate struct ColorCase: CustomTestStringConvertible, Sendable {
        let testDescription: String
        let sample: String
        let color: Color
        let isBackground: Bool
        let depth: ColorDepth?
        let expected: String
    }

    nonisolated private static let attributeCases: [AttributeCase] = [
        AttributeCase(testDescription: "bold", sample: "Bold", code: "\u{1B}[1m") { $0.isBold = true },
        AttributeCase(testDescription: "dim", sample: "Dim", code: "\u{1B}[2m") { $0.isDim = true },
        AttributeCase(testDescription: "italic", sample: "Italic", code: "\u{1B}[3m") { $0.isItalic = true },
        AttributeCase(testDescription: "underlined", sample: "Underline", code: "\u{1B}[4m") { $0.isUnderlined = true },
        AttributeCase(testDescription: "blink", sample: "Blink", code: "\u{1B}[5m") { $0.isBlink = true },
        AttributeCase(testDescription: "inverted", sample: "Inv", code: "\u{1B}[7m") { $0.isInverted = true },
        AttributeCase(testDescription: "strikethrough", sample: "Strike", code: "\u{1B}[9m") { $0.isStrikethrough = true },
    ]

    nonisolated private static let colorCases: [ColorCase] = [
        ColorCase(
            testDescription: "foreground ANSI red", sample: "Red",
            color: .ansi(.red), isBackground: false, depth: nil, expected: "\u{1B}[31m"),
        ColorCase(
            testDescription: "background ANSI blue", sample: "Blue",
            color: .ansi(.blue), isBackground: true, depth: nil, expected: "\u{1B}[44m"),
        ColorCase(
            testDescription: "palette256 foreground", sample: "Pal",
            color: .palette256(42), isBackground: false, depth: .palette256, expected: "38;5;42"),
        ColorCase(
            testDescription: "palette256 background", sample: "Pal",
            color: .palette256(200), isBackground: true, depth: .palette256, expected: "48;5;200"),
        ColorCase(
            testDescription: "bright foreground red", sample: "Bright",
            color: .ansi(.brightRed), isBackground: false, depth: nil, expected: "\u{1B}[91m"),
        ColorCase(
            testDescription: "bright background blue", sample: "Bright",
            color: .ansi(.brightBlue), isBackground: true, depth: nil, expected: "\u{1B}[104m"),
    ]

    @Test("Single attribute wraps text with its SGR code and reset", arguments: attributeCases)
    fileprivate func singleAttribute(_ item: AttributeCase) {
        var style = TextStyle()
        item.apply(&style)
        let result = ANSIRenderer.render(item.sample, with: style)
        #expect(result.contains(item.code))
        #expect(result.contains(item.sample))
        #expect(result.hasSuffix(ANSIRenderer.reset))
    }

    @Test("Combined styles produce semicolon-separated codes")
    func combinedStyles() {
        var style = TextStyle()
        style.isBold = true
        style.isUnderlined = true
        let result = ANSIRenderer.render("Both", with: style)
        #expect(result.contains("\u{1B}[1;4m"))
    }

    @Test("Single color produces its expected SGR code", arguments: colorCases)
    fileprivate func singleColor(_ item: ColorCase) {
        var style = TextStyle()
        if item.isBackground {
            style.backgroundColor = item.color
        } else {
            style.foregroundColor = item.color
        }
        let check = {
            let result = ANSIRenderer.render(item.sample, with: style)
            #expect(result.contains(item.expected))
        }
        if let depth = item.depth {
            withColorDepth(depth, check)
        } else {
            check()
        }
    }

    @Test("RGB foreground uses 38;2;r;g;b format at truecolor depth")
    func rgbForeground() {
        let codes = Color.rgb(255, 128, 0).foregroundCodes(depth: .truecolor)
        #expect(codes == ["38", "2", "255", "128", "0"])
    }

    @Test("RGB background uses 48;2;r;g;b format at truecolor depth")
    func rgbBackground() {
        let codes = Color.rgb(0, 255, 128).backgroundCodes(depth: .truecolor)
        #expect(codes == ["48", "2", "0", "255", "128"])
    }
}

// MARK: - Convenience Methods Tests

@MainActor
@Suite("ANSIRenderer Convenience Tests")
struct ANSIRendererConvenienceTests {

    @Test("colorize with foreground applies color")
    func colorizeForeground() {
        let result = ANSIRenderer.colorize("Hello", foreground: .ansi(.green))
        #expect(result.contains("\u{1B}[32m"))
        #expect(result.stripped == "Hello")
    }

    @Test("colorize with background applies color")
    func colorizeBackground() {
        let result = ANSIRenderer.colorize("Hello", background: .ansi(.red))
        #expect(result.contains("\u{1B}[41m"))
    }

    @Test("colorize with bold applies bold")
    func colorizeBold() {
        let result = ANSIRenderer.colorize("Hello", bold: true)
        #expect(result.contains("\u{1B}[1m"))
    }

    @Test("colorize with all options applies foreground, background, and bold")
    func colorizeAll() {
        let result = ANSIRenderer.colorize("Hello", foreground: .ansi(.white), background: .ansi(.blue), bold: true)
        #expect(result.stripped == "Hello")
        #expect(result.contains("\u{1B}[1;37;44m"))
    }

    @Test("colorize without options returns plain text")
    func colorizeNoOptions() {
        let result = ANSIRenderer.colorize("Plain")
        #expect(result == "Plain")
    }

    @Test("backgroundCode produces correct sequence")
    func backgroundCodeMethod() {
        let code = ANSIRenderer.backgroundCode(for: .ansi(.green))
        #expect(code == "\u{1B}[42m")
    }

    @Test("applyPersistentBackground wraps with bg code")
    func persistentBackground() {
        let result = ANSIRenderer.applyPersistentBackground("Text", color: .ansi(.blue))
        #expect(result.contains("\u{1B}[44m"))
    }

    @Test("applyPersistentBackground replaces inner resets")
    func persistentBackgroundReplacesResets() {
        let input = "Before\(ANSIRenderer.reset)After"
        let result = ANSIRenderer.applyPersistentBackground(input, color: .ansi(.red))
        // After reset, the bg code should be re-applied
        let bgCode = ANSIRenderer.backgroundCode(for: .ansi(.red))
        // The reset in the middle should be followed by the bg code
        #expect(result.contains(ANSIRenderer.reset + bgCode))
    }
}

// MARK: - Persistent Reverse Tests

/// `applyPersistentReverse(_:ink:field:)`: SGR 7 with the ink and field restated after
/// every reset. A bare 7 exchanges the TERMINAL's colours, not the palette's, so a cell
/// after a child's reset, or plain padding, would fill with the terminal's foreground.
@MainActor
@Suite("ANSIRenderer persistent reverse")
struct ANSIRendererPersistentReverseTests {

    private static let ink = Color.rgb(10, 20, 30)
    private static let field = Color.ansi(.blue)

    /// The state `ESC[7;<ink>;<field>m` puts the terminal in from its defaults.
    private static var reversed: SGRState {
        var state = SGRState()
        state.apply("\u{1B}[7;38;2;10;20;30;44m")
        return state
    }

    private func wrapped(_ line: String) -> String {
        ColorDepth.withCurrent(.truecolor) {
            ANSIRenderer.applyPersistentReverse(line, ink: Self.ink, field: Self.field)
        }
    }

    @Test("It opens with 7, the ink and the field, and closes with a reset")
    func opensAndCloses() {
        #expect(wrapped("ab") == "\u{1B}[7;38;2;10;20;30;44mab\u{1B}[0m")
    }

    @Test("A cell after a child's reset is reversed in the stated pair")
    func survivesAnInnerReset() {
        let line = wrapped("\u{1B}[31mab\u{1B}[0mcd")
        for column in 2...3 {
            #expect(line.ansiSGRStateAt(visibleColumn: column) == Self.reversed, "\(column): \(line.debugDescription)")
        }
        // The child's own colour stays its own, still reversed over the stated field.
        var child = Self.reversed
        child.apply("\u{1B}[31m")
        #expect(line.ansiSGRStateAt(visibleColumn: 0) == child, "\(line.debugDescription)")
    }

    @Test("A collapsed reset restates the pair before the child's colour")
    func survivesACollapsedReset() {
        let line = wrapped("x\u{1B}[0;38;5;9my")
        var child = Self.reversed
        child.apply("\u{1B}[38;5;9m")
        #expect(line.ansiSGRStateAt(visibleColumn: 0) == Self.reversed, "\(line.debugDescription)")
        #expect(line.ansiSGRStateAt(visibleColumn: 1) == child, "\(line.debugDescription)")
    }

    /// The trap the ink and field are restated for: padding is plain spaces after the
    /// content's last reset.
    @Test("Padding after a child's reset carries the stated ink and field")
    func paddingCarriesThePair() {
        let line = wrapped("\u{1B}[0;38;5;9mchild\u{1B}[0m   ")
        for column in 5...7 {
            #expect(line.ansiSGRStateAt(visibleColumn: column) == Self.reversed, "\(column): \(line.debugDescription)")
        }
    }

    @Test("Nothing reversed is left in force after the line")
    func leavesNoTrailingReverse() {
        for line in ["ab", "\u{1B}[31mab\u{1B}[0m", "x\u{1B}[0;38;5;9my", "\u{1B}[7mz"] {
            var state = SGRState()
            for segment in wrapped(line).ansiSegments() {
                if case .ansi(let sequence, true) = segment { state.apply(sequence) }
            }
            #expect(state == SGRState(), "\(line.debugDescription)")
        }
    }
}

// MARK: - Cursor Control Tests

@MainActor
@Suite("ANSIRenderer Cursor Control Tests")
struct ANSIRendererCursorTests {

    @Test("moveCursor generates correct sequence")
    func moveCursor() {
        let result = ANSIRenderer.moveCursor(toRow: 5, column: 10)
        #expect(result == "\u{1B}[5;10H")
    }

    @Test("hideCursor and showCursor codes")
    func cursorVisibility() {
        #expect(ANSIRenderer.hideCursor == "\u{1B}[?25l")
        #expect(ANSIRenderer.showCursor == "\u{1B}[?25h")
    }

    @Test("Alternate screen codes")
    func alternateScreen() {
        #expect(ANSIRenderer.enterAlternateScreen == "\u{1B}[?1049h")
        #expect(ANSIRenderer.exitAlternateScreen == "\u{1B}[?1049l")
    }
}
