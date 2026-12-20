//  🖥️ TUI — A Terminal UI framework for Swift
//  ImagePixelsTests.swift
//
//  `Image(pixels:scale:)`: an image of pixels the app made, drawn as a picture
//  where the terminal shows them and in half blocks elsewhere, sent once, and
//  enlarged a pixel a sharp block under `.interpolation(.none)`.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUIBitmaps
@testable import TUICore
@testable import TUIFoundation
@testable import TUIImage
@testable import TUITestSupport

@MainActor
@Suite("Image of pixels")
struct ImagePixelsTests {
    private static let red = RGBA(r: 255, g: 0, b: 0)
    private static let green = RGBA(r: 0, g: 255, b: 0)
    private static let blue = RGBA(r: 0, g: 0, b: 255)
    private static let clear = RGBA(r: 0, g: 0, b: 0, a: 0)

    /// Two by two: red and green over blue and a clear pixel.
    private static func sprite() -> RGBAImage {
        RGBAImage(width: 2, height: 2, pixels: [red, green, blue, clear])
    }

    /// `view` drawn in a context of 8 × 16-pixel cells, and what it owed the
    /// terminal, with the context kept for a second frame.
    @MainActor
    private final class Screen {
        let tui = TUIContext(
            lifecycle: LifecycleManager(firesEffects: false), keyEventDispatcher: KeyEventDispatcher(),
            preferences: PreferenceStorage(), stateStorage: StateStorage())

        func draw(_ view: some View, width: Int, height: Int) -> (buffer: FrameBuffer, pending: String) {
            var environment = EnvironmentValues()
            environment.focusManager = FocusManager()
            environment.applyRuntimeServices(from: tui)
            environment.imageCellAspect = 2.0
            environment.imageCellPixels = TerminalCellPixels(width: 8, height: 16)
            let context = RenderContext(
                availableWidth: width, availableHeight: height, environment: environment, tuiContext: tui,
                identity: ViewIdentity(path: "Root"))
            tui.stateStorage.beginRenderPass()
            defer { tui.stateStorage.endRenderPass() }
            let buffer = renderToBuffer(view, context: context)
            return (buffer, tui.terminalImageStore.takePending())
        }
    }

    private func placeholderCells(in buffer: FrameBuffer) -> Int {
        buffer.lines.reduce(0) { $0 + $1.unicodeScalars.filter { $0 == .terminalImagePlaceholder }.count }
    }

    @Test("Where the terminal shows pictures it is one, sent once and placed again on the next frame")
    func drawsAsAPicture() {
        let screen = Screen()
        let image = Image(pixels: Self.sprite()).resizable()
        let first = KittyGraphics.withSupport(true) { screen.draw(image, width: 4, height: 2) }
        #expect(placeholderCells(in: first.buffer) == 8)
        #expect(first.pending.contains("a=t"), "its pixels are sent")
        #expect(first.pending.contains("f=32"), "with their alpha: a clear pixel shows what is behind")
        let second = KittyGraphics.withSupport(true) { screen.draw(Image(pixels: Self.sprite()).resizable(), width: 4, height: 2) }
        #expect(placeholderCells(in: second.buffer) == 8)
        #expect(!second.pending.contains("a=t"), "the same pixels again are not sent again")
    }

    @Test("Elsewhere it is drawn in half blocks")
    func drawsInHalfBlocksElsewhere() {
        let drawn = KittyGraphics.withSupport(false) {
            Screen().draw(Image(pixels: Self.sprite()).resizable().imageColorMode(.trueColor), width: 2, height: 1)
        }
        #expect(placeholderCells(in: drawn.buffer) == 0)
        #expect(drawn.buffer.lines.joined().contains { "▀▄".contains($0) }, "\(drawn.buffer.lines)")
    }

    @Test("Under .interpolation(.none), drawn larger, it is sent at the box's pixels, each pixel a sharp block")
    func enlargedSharp() throws {
        // Two cells across and one down: a 16 × 16-pixel box for the 2 × 2 sprite.
        let sharp = KittyGraphics.withSupport(true) {
            Screen().draw(Image(pixels: Self.sprite()).resizable().interpolation(.none), width: 2, height: 1)
        }
        #expect(sharp.pending.contains("s=16,v=16"), "\(sharp.pending.prefix(80))")
        let pixels = try #require(Self.payload(of: sharp.pending))
        try #require(pixels.count == 16 * 16 * 4)
        func pixel(_ x: Int, _ y: Int) -> RGBA {
            let index = (y * 16 + x) * 4
            return RGBA(r: pixels[index], g: pixels[index + 1], b: pixels[index + 2], a: pixels[index + 3])
        }
        // Every pixel of each 8 × 8 quarter is the sprite's pixel there, exactly.
        for y in 0..<16 {
            for x in 0..<16 {
                let expected = Self.sprite().pixel(at: x / 8, y / 8)
                if expected.a == 0 {
                    #expect(pixel(x, y).a == 0, "(\(x), \(y))")
                } else {
                    #expect(pixel(x, y) == expected, "(\(x), \(y))")
                }
            }
        }
        // Smoothed, it is sent as it is, and the terminal enlarges it.
        let smooth = KittyGraphics.withSupport(true) {
            Screen().draw(Image(pixels: Self.sprite()).resizable(), width: 2, height: 1)
        }
        #expect(smooth.pending.contains("s=2,v=2"), "\(smooth.pending.prefix(80))")
    }

    @Test("Images of the same pixels are equal, and of other pixels, or at another scale, are not")
    func equality() {
        let copy = RGBAImage(width: 2, height: 2, pixels: [Self.red, Self.green, Self.blue, Self.clear])
        let other = RGBAImage(width: 2, height: 2, pixels: [Self.red, Self.green, Self.blue, Self.red])
        let turned = RGBAImage(width: 1, height: 4, pixels: [Self.red, Self.green, Self.blue, Self.clear])
        #expect(Image(pixels: Self.sprite()) == Image(pixels: copy))
        #expect(Image(pixels: Self.sprite()) != Image(pixels: other))
        #expect(Image(pixels: Self.sprite()) != Image(pixels: turned))
        #expect(Image(pixels: Self.sprite()) != Image(pixels: Self.sprite(), scale: 2))
    }

    /// The pixels of the one transmission in `pending`, an uncompressed,
    /// unchunked `a=t` of RGBA.
    private static func payload(of pending: String) -> [UInt8]? {
        guard let start = pending.range(of: "a=t"),
            let semicolon = pending[start.upperBound...].firstIndex(of: ";"),
            let end = pending[semicolon...].firstIndex(of: "\u{1B}")
        else { return nil }
        let header = pending[start.lowerBound..<semicolon]
        guard !header.contains("o=z"), !header.contains("m=1") else { return nil }
        return Data(base64Encoded: String(pending[pending.index(after: semicolon)..<end])).map { [UInt8]($0) }
    }
}
