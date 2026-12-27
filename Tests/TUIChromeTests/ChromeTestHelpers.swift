//  🖥️ TUI — A Terminal UI framework for Swift
//  ChromeTestHelpers.swift
//
//  Shared test helpers and fixtures for TUIChromeTests.
//
//  Created by Wade Tregaskis
//  License: MIT

import TUIChrome
@testable import TUIFoundation
@testable import TUIStyling
@testable import TUITestSupport

/// Renders a notification host backed by `service` and returns the composited,
/// ANSI-stripped screen lines.
@MainActor
func notificationScreen(_ service: NotificationService, width: Int = 60, height: Int = 14) -> [String] {
    var context = RenderContext(
        availableWidth: width, availableHeight: height, tuiContext: TUIContext(),
        identity: ViewIdentity(path: "Root")
    ).isolatingRenderCache()
    context.environment.notificationService = service
    let buffer = renderToBuffer(Text("Base").notificationHost(), context: context)
    return buffer.compositingOverlays(
        maxWidth: width, maxHeight: height, palette: context.environment.palette
    ).lines.map(\.stripped)
}

/// Renders `view` and composites its overlays into ANSI-stripped lines.
@MainActor
func compositedChromeLines(_ view: some View, width: Int = 20, height: Int = 6) -> [String] {
    renderToBuffer(view, context: makeRenderContext(width: width, height: height))
        .compositingOverlays(maxWidth: width, maxHeight: height, palette: SystemPalette.green)
        .lines.map(\.stripped)
}

/// A 1-cell-wide column of `character` stacked `height` rows tall, used to
/// probe vertical alignment guides.
struct GuideColumn: View {
    let character: Character
    let height: Int

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<height, id: \.self) { _ in Text(String(character)) }
        }
    }
}

/// The first column index at which `character` appears in `buffer`.
func characterColumn(of character: Character, in buffer: FrameBuffer) -> Int? {
    for line in buffer.lines {
        if let index = Array(line.stripped).firstIndex(of: character) { return index }
    }
    return nil
}

/// The first row index on which `character` appears in `buffer`.
func characterRow(of character: Character, in buffer: FrameBuffer) -> Int? {
    buffer.lines.firstIndex { $0.stripped.contains(character) }
}
