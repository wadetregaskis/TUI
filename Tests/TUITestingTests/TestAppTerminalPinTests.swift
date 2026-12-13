//  🖥️ TUI — A Terminal UI framework for Swift
//  TestAppTerminalPinTests.swift
//
//  A pin of what the terminal can do, read around a TestApp's screen, draws
//  the screen for it: the frame before it was drawn for another terminal, and
//  the pin asks the app for no frame (am's feedback, item 7). No `@testable`,
//  as a client's tests.
//
//  Created by Wade Tregaskis
//  License: MIT

import Testing
import TUITesting

@MainActor
@Suite("A TestApp's screen read inside a pin of the terminal is drawn for it")
struct TestAppTerminalPinTests {
    /// The cells a placed picture covers: TUI's placeholders, which the
    /// terminal draws the picture over.
    private static func pictureCells(_ screen: TestScreen) -> Int {
        screen.lines.joined().unicodeScalars.filter { $0 == .terminalImagePlaceholder }.count
    }

    /// Red to blue across: a picture where the terminal draws them, and
    /// coloured cells elsewhere.
    private static func mesh() -> TestApp {
        TestApp(width: 20, height: 3) {
            MeshGradient(
                width: 2, height: 2, points: [[0, 0], [1, 0], [0, 1], [1, 1]],
                colors: [
                    Color(red: 1, green: 0, blue: 0), Color(red: 0, green: 0, blue: 1),
                    Color(red: 1, green: 0, blue: 0), Color(red: 0, green: 0, blue: 1),
                ],
                smoothsColors: false)
        }
    }

    @Test("A picture is placed inside KittyGraphics.withSupport(true), and drawn in cells again after it")
    func picturePin() {
        let app = Self.mesh()
        let unpinned = KittyGraphics.withSupport(false) { app.screen }
        #expect(Self.pictureCells(unpinned) == 0, "precondition: no picture where the terminal draws none")
        let pictured = KittyGraphics.withSupport(true) { app.screen }
        #expect(Self.pictureCells(pictured) == 20 * 3, "the screen drawn before the pin, with no picture:\n\(pictured)")
        let after = KittyGraphics.withSupport(false) { app.screen }
        #expect(Self.pictureCells(after) == 0, "the picture stayed after the pin:\n\(after)")
    }

    @Test("A colour depth pinned around a read of the screen is the depth that read draws in")
    func colourDepthPin() {
        let app = TestApp(width: 10, height: 1) { Text("red").foregroundStyle(Color(red: 1, green: 0, blue: 0)) }
        #expect(app.screen.styledLines[0].contains("38;2;255;0;0"), "precondition: 24-bit colour")
        let plain = ColorDepth.withCurrent(.noColor) { app.screen }
        #expect(!plain.styledLines[0].contains("38;"), "the 24-bit screen drawn before the pin")
        #expect(app.screen.styledLines[0].contains("38;2;255;0;0"), "and in 24-bit colour again after it")
    }
}
