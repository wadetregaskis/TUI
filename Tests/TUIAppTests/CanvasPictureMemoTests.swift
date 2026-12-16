//  🖥️ TUI — A Terminal UI framework for Swift
//  CanvasPictureMemoTests.swift
//
//  A canvas drawn as a picture is kept by the render memo like any other
//  drawing: its presence is said again on every hit, so its image stays in the
//  terminal while its cells are served, and goes when the view does.
//
//  Created by Wade Tregaskis
//  License: MIT

#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import Observation
import Testing

@testable import TUIApp
@testable import TUICore
@testable import TUIFoundation
@testable import TUITestSupport
@testable import TUIView

/// What the page shows, for a test to change between frames.
@Observable
@MainActor
private final class Page {
    var isThere = true
    var tick = 0
}

/// How many times a board's canvas drew.
@MainActor
private final class Draws {
    var count = 0
}

/// A board memoized by its value alone, as a game's board is.
private struct Board: View, @MainActor Equatable {
    let shade: UInt8
    let draws: Draws

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.shade == rhs.shade }

    var body: some View {
        Canvas { [draws] context, size in
            draws.count += 1
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.rgb(shade, 40, 200)))
            context.fill(Path(CGRect(x: 0, y: 0, width: 3, height: 2)), with: .color(.rgb(250, 200, shade)))
        }
        .frame(width: 8, height: 4)
    }
}

private struct PageApp<Content: View>: App {
    let page: @MainActor () -> Content
    /// `App`'s requirement; these apps are built with ``init(_:)``.
    init() { self.page = { fatalError("built with init(_:)") } }
    init(@ViewBuilder _ page: @escaping @MainActor () -> Content) { self.page = page }
    var body: some Scene { WindowGroup { page() } }
}

@MainActor
@Suite("A canvas picture is served from the render memo")
struct CanvasPictureMemoTests {
    private func draw(_ app: HeadlessApp, at millis: Int64) {
        KittyGraphics.withSupport(true) { app.frame(atNanos: millis * 1_000_000) }
    }

    @Test("Served on later frames, its image stays; gone, the image goes; back, it is sent again")
    func servedPictureStaysAndGoes() {
        let page = Page()
        let draws = Draws()
        let app = HeadlessApp(
            PageApp {
                VStack(spacing: 0) {
                    Text("tick \(page.tick)")
                    if page.isThere { Board(shade: 90, draws: draws).equatable() }
                }
            }, width: 20, height: 8)
        app.recordsGraphics = true
        draw(app, at: 0)
        #expect(app.graphicsWritten.contains("a=t") || app.graphicsWritten.contains("a=T"), "the board is a picture")
        let board = Array(app.screen[2...5])

        // The frame after the first draws it once more, as it does any view
        // whose first frame was not kept; from then on it is served.
        page.tick = 1
        draw(app, at: 17)
        app.clearGraphicsWritten()
        let drawn = draws.count
        for frame in 2...4 {
            page.tick = frame
            draw(app, at: Int64(frame) * 17)
        }
        #expect(draws.count == drawn, "the board was served from the memo")
        #expect(Array(app.screen[2...5]) == board)
        #expect(!app.graphicsWritten.contains("a=d"), "nothing deleted the picture its cells name")
        #expect(!app.graphicsWritten.contains("a=t"), "nor sent it again")

        // The lifecycle lets it go as the frame ends, and the terminal is told
        // with the next frame's deletes.
        page.isThere = false
        draw(app, at: 100)
        draw(app, at: 117)
        #expect(app.graphicsWritten.contains("a=d"), "gone, its image is given back")

        app.clearGraphicsWritten()
        page.isThere = true
        draw(app, at: 133)
        #expect(app.graphicsWritten.contains("a=t") || app.graphicsWritten.contains("a=T"), "back, it is sent again")
        // Under a new image id, which the cells' ink spells.
        #expect(app.screen[2...5].map(\.strippedLength) == board.map(\.strippedLength))
    }
}
