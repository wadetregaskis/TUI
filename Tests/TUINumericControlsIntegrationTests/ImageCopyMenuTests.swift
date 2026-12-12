//  🖥️ TUI — A Terminal UI framework for Swift
//  ImageCopyMenuTests.swift
//
//  Loaded raster `Image` secondary-click "Copy Image" context menu: opens on
//  right-click or Ctrl-click without adding a keyboard focus stop, exports
//  `image/png` over OSC 5522, and yields to an enclosing `.contextMenu`. The
//  keyboard opens it with Shift+F10 through what the picture is drawn in: a
//  focused `.focusable()` view, or a list's cursor row.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Testing

@testable import TUIApp
@testable import TUIAppTestSupport
@testable import TUIBitmaps
@testable import TUICore
@testable import TUIFoundation
@testable import TUIImage
import TUILists
import TUIMenus
@testable import TUIStrings
@testable import TUITestSupport

@MainActor
@Suite("Image Copy Image menu and OSC 5522 PNG export")
struct ImageCopyMenuTests {
    private static func osc5522PNGPayload(from sequences: String) throws -> Data {
        var combined = Data()
        let mimeTag = "mime=" + Data("image/png".utf8).base64EncodedString()
        for packet in sequences.components(separatedBy: "\u{1B}]5522;").dropFirst() {
            let body = packet.components(separatedBy: "\u{1B}\\")[0]
            let parts = body.split(separator: ";", maxSplits: 1, omittingEmptySubsequences: false)
            if parts.count == 2, parts[0].hasSuffix(mimeTag),
                let chunk = Data(base64Encoded: String(parts[1]))
            {
                combined.append(chunk)
            }
        }
        return combined
    }

    private static var sampleImage: RGBAImage {
        var pixels: [RGBA] = []
        pixels.reserveCapacity(16)
        for index in 0..<16 {
            let r = UInt8((index * 15) % 256)
            let g = UInt8((index * 33) % 256)
            let b = UInt8((index * 61) % 256)
            pixels.append(RGBA(r: r, g: g, b: b, a: 255))
        }
        return RGBAImage(width: 4, height: 4, pixels: pixels)
    }

    @Test("Right-clicking a loaded raster Image opens Copy Image and writes image/png via OSC 5522")
    func rightClickCopyImageExportsPNG() throws {
        let writer = ClipboardWriter.stated(terminal: .honoured, isLocal: false, mime: true)
        let harness = InputChainHarness(width: 40, height: 12) { env in
            env.clipboardAccess = ClipboardAccess(writer: writer)
        }
        harness.tui.clipboardWriter = writer

        let sample = Self.sampleImage
        let imageView = Image(.url("tuikit-test://copy-menu"), decoded: _DecodedImage(sample))
            .terminalGraphics(false)
            .frame(width: 8, height: 4)

        _ = harness.frame(imageView)
        _ = harness.frame(imageView)

        // Plain images must remain non-focusable.
        #expect(harness.focusManager.sections.flatMap(\.focusables).isEmpty)

        // Secondary click inside the image opens the "Copy Image" menu.
        harness.mouse(MouseEvent(button: .right, phase: .pressed, x: 2, y: 1))
        harness.mouse(MouseEvent(button: .right, phase: .released, x: 2, y: 1))
        let openBuffer = harness.frame(imageView)
        let composited = openBuffer.compositingOverlays(
            maxWidth: 40, maxHeight: 12, palette: harness.context.environment.palette
        ).lines.map { $0.stripped }
        let copyLabel = LocalizationService.shared.string(for: LocalizationKey.Menu.copyImage)
        #expect(composited.contains { $0.contains(copyLabel) }, "expected Copy Image menu in \(composited)")

        // Pointer-opened context menus start with no row selected; Down moves to "Copy Image".
        _ = harness.press(KeyEvent(key: .down))
        _ = harness.frame(imageView)
        _ = harness.press(KeyEvent(key: .enter))
        _ = harness.frame(imageView)

        let sent = writer.takePendingSequences()
        #expect(sent.contains("\u{1B}]5522;type=write"))
        let decodedPNG = try Self.osc5522PNGPayload(from: sent)
        let decoded = try PlatformImageLoader().loadImage(from: decodedPNG)
        #expect(decoded.width == sample.width)
        #expect(decoded.height == sample.height)
        #expect(decoded.pixels == sample.pixels)
    }

    @Test("File-backed Copy Image reloads the full-resolution file when rendered reduced")
    func copyImageReloadsFullResolutionFile() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("tuikit-copy-full-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let file = dir.appendingPathComponent("full.png")
        var widePixels: [RGBA] = []
        widePixels.reserveCapacity(32 * 16)
        for index in 0..<(32 * 16) {
            let r = UInt8(index % 256)
            let g = UInt8((index * 7) % 256)
            let b = UInt8((index * 13) % 256)
            widePixels.append(RGBA(r: r, g: g, b: b, a: 255))
        }
        let wideImage = RGBAImage(width: 32, height: 16, pixels: widePixels)
        try wideImage.pngData().write(to: file)

        let writer = ClipboardWriter.stated(terminal: .honoured, isLocal: false, mime: true)
        let harness = InputChainHarness(width: 40, height: 12) { env in
            env.clipboardAccess = ClipboardAccess(writer: writer)
        }
        harness.tui.clipboardWriter = writer

        // Drawn tiny so reduction applies (32x16 in a 4x2 box).
        let imageView = Image(.file(file.path))
            .resizable()
            .terminalGraphics(false)
            .frame(width: 4, height: 2)

        _ = harness.frame(imageView)
        _ = harness.frame(imageView)

        harness.mouse(MouseEvent(button: .left, phase: .pressed, x: 1, y: 0, ctrl: true))
        harness.mouse(MouseEvent(button: .left, phase: .released, x: 1, y: 0, ctrl: true))
        _ = harness.frame(imageView)
        _ = harness.press(KeyEvent(key: .down))
        _ = harness.frame(imageView)
        _ = harness.press(KeyEvent(key: .enter))
        _ = harness.frame(imageView)

        let decodedPNG = try Self.osc5522PNGPayload(from: writer.takePendingSequences())
        let decoded = try PlatformImageLoader().loadImage(from: decodedPNG)
        #expect(decoded.width == 32)
        #expect(decoded.height == 16)
        #expect(decoded.pixels == wideImage.pixels)
    }

    @Test("An enclosing .contextMenu overrides Image's built-in Copy Image menu")
    func explicitContextMenuOverridesCopyImage() {
        let harness = InputChainHarness(width: 40, height: 12)
        var customRan = false
        let sample = Self.sampleImage
        let view = Image(.url("tuikit-test://custom-menu"), decoded: _DecodedImage(sample))
            .terminalGraphics(false)
            .frame(width: 8, height: 4)
            .contextMenu {
                Button("Custom Action") { customRan = true }
            }

        _ = harness.frame(view)
        _ = harness.frame(view)

        harness.mouse(MouseEvent(button: .right, phase: .pressed, x: 2, y: 1))
        harness.mouse(MouseEvent(button: .right, phase: .released, x: 2, y: 1))
        let composited = harness.frame(view).compositingOverlays(
            maxWidth: 40, maxHeight: 12, palette: harness.context.environment.palette
        ).lines.map { $0.stripped }
        let copyLabel = LocalizationService.shared.string(for: LocalizationKey.Menu.copyImage)
        #expect(composited.contains { $0.contains("Custom Action") }, "\(composited)")
        #expect(!composited.contains { $0.contains(copyLabel) }, "\(composited)")

        _ = harness.press(KeyEvent(key: .down))
        _ = harness.frame(view)
        _ = harness.press(KeyEvent(key: .enter))
        _ = harness.frame(view)
        #expect(customRan)
    }

    // MARK: - The keyboard's way

    /// A picture of ``sampleImage``, drawn in text, at `key`.
    private static func picture(_ key: String) -> some View {
        Image(.url("tuikit-test://\(key)"), decoded: _DecodedImage(sampleImage))
            .terminalGraphics(false)
            .frame(width: 8, height: 4)
    }

    /// A harness whose clipboard speaks OSC 5522, and its writer.
    private static func clipboardHarness() -> (InputChainHarness, ClipboardWriter) {
        let writer = ClipboardWriter.stated(terminal: .honoured, isLocal: false, mime: true)
        let harness = InputChainHarness(width: 40, height: 12) { env in
            env.clipboardAccess = ClipboardAccess(writer: writer)
        }
        harness.tui.clipboardWriter = writer
        return (harness, writer)
    }

    /// Whether `view`, drawn in `harness`, shows the Copy Image menu.
    private static func showsCopyImage(_ harness: InputChainHarness, _ view: some View) -> Bool {
        let copyLabel = LocalizationService.shared.string(for: LocalizationKey.Menu.copyImage)
        return harness.frame(view).compositingOverlays(
            maxWidth: 40, maxHeight: 12, palette: harness.context.environment.palette
        ).lines.contains { $0.stripped.contains(copyLabel) }
    }

    /// Shift+F10 on `view`, its Copy Image chosen with Return, and the
    /// picture that sent: the menu opened from the keyboard is on its first
    /// item.
    private static func copiedFromTheKeyboard(
        _ view: some View, harness: InputChainHarness, writer: ClipboardWriter
    ) throws -> RGBAImage {
        _ = harness.frame(view)
        _ = harness.frame(view)
        _ = harness.press(KeyEvent(key: .f10, shift: true))
        #expect(showsCopyImage(harness, view), "Shift+F10 opened no Copy Image menu")
        _ = harness.press(KeyEvent(key: .enter))
        _ = harness.frame(view)
        return try PlatformImageLoader().loadImage(from: osc5522PNGPayload(from: writer.takePendingSequences()))
    }

    @Test("Shift+F10 on a focused .focusable() view opens its picture's Copy Image")
    func keyboardOnAFocusableView() throws {
        let (harness, writer) = Self.clipboardHarness()
        let view = VStack { Self.picture("focusable") }.focusable()
        let copied = try Self.copiedFromTheKeyboard(view, harness: harness, writer: writer)
        #expect(copied.pixels == Self.sampleImage.pixels)
    }

    @Test("Shift+F10 on a list's cursor row opens its picture's Copy Image")
    func keyboardOnAListRow() throws {
        let (harness, writer) = Self.clipboardHarness()
        let view = List {
            HStack {
                Text("Row")
                Self.picture("row")
            }
        }
        let copied = try Self.copiedFromTheKeyboard(view, harness: harness, writer: writer)
        #expect(copied.pixels == Self.sampleImage.pixels)
    }

    @Test("Shift+F10 opens no Copy Image where the focused view holds two pictures")
    func keyboardNotForTwoPictures() {
        let (harness, _) = Self.clipboardHarness()
        let view = HStack {
            Self.picture("first")
            Self.picture("second")
        }
        .focusable()
        _ = harness.frame(view)
        _ = harness.frame(view)
        _ = harness.press(KeyEvent(key: .f10, shift: true))
        #expect(!Self.showsCopyImage(harness, view))
    }
}
