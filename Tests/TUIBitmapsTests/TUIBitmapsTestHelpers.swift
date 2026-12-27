//  🖥️ TUI — A Terminal UI framework for Swift
//  TUIBitmapsTestHelpers.swift
//
//  Shared test helpers for TUIBitmapsTests: single-page test app wrapper,
//  canonical terminal image signatures, and Kitty placeholder cell inspection.
//
//  Created by Wade Tregaskis
//  License: MIT

@testable import TUIApp
@testable import TUIBitmaps
@testable import TUICore
@testable import TUIFoundation
@testable import TUIImage
import TUIView

/// Single-window `App` wrapper for headless tests that render one view.
struct PageApp<Page: View>: App {
    let page: @MainActor () -> Page
    /// `App`'s requirement; these apps are built with ``init(_:)``.
    init() { self.page = { fatalError("built with init(_:)") } }
    init(@ViewBuilder _ page: @escaping @MainActor () -> Page) { self.page = page }
    var body: some Scene { WindowGroup { page() } }
}

/// Canonical `TerminalImageSignature` differing only where a test specifies.
func testImageSignature(
    _ label: String, pixelWidth: Int = 8, pixelHeight: Int = 8
) -> TerminalImageSignature {
    TerminalImageSignature(
        source: .file(label), rawWidth: 8, rawHeight: 8,
        pixelWidth: pixelWidth, pixelHeight: pixelHeight,
        colorMode: .trueColor, toneCurve: nil, edgeContrast: 0, dithering: .none,
        monoInk: RGBA(r: 255, g: 255, b: 255), monoPaper: RGBA(r: 0, g: 0, b: 0),
        terminalColors: .unknown)
}

/// Whether `escapes` name image `id` — exact match, not a prefix of a longer id.
func kittyEscapes(_ escapes: String, names id: KittyGraphics.ImageID) -> Bool {
    [",", ";", "\u{1B}"].contains { escapes.contains("i=\(id)\($0)") }
}

/// Reads back the Kitty placeholder cells of `line`.
func kittyPictureCells(
    in line: String, strippingMarkers: Bool = false
) -> [KittyGraphics.PlaceholderCell?] {
    let source = strippingMarkers ? PictureUnderTextMarker.extracting(line).line : line
    return FrameBuffer.cells(
        in: source, through: source.strippedLength, defaultForeground: .white, surface: .black
    ).map { cell in
        guard let cell, let ink = cell.foreground?.rgbComponents else { return nil }
        return KittyGraphics.placeholderCell(cell.character, foreground: ink)
    }
}
