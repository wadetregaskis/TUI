//  🖥️ TUI — A Terminal UI framework for Swift
//  ImageMemoTests.swift
//
//  A loaded image is kept by the render memo like any other drawing: a frame
//  that changes nothing says its presence so a memo can say it again, so its
//  picture stays in the terminal while its cells are served, and goes when the
//  view does.
//
//  Created by Wade Tregaskis
//  License: MIT

import Foundation
import Observation
import Testing

@testable import TUIApp
@testable import TUIBitmaps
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

/// How many times a photo row's body ran.
@MainActor
private final class Bodies {
    var count = 0
}

/// A photo memoized by its name alone, as a list row's is.
private struct PhotoRow: View, @MainActor Equatable {
    let name: String
    let bodies: Bodies

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.name == rhs.name }

    var body: some View {
        bodies.count += 1
        var pixels: [RGBA] = []
        for row in 0..<16 {
            for column in 0..<16 {
                pixels.append(RGBA(r: UInt8(column * 16), g: UInt8(row * 16), b: 128))
            }
        }
        return Image(.url("tui-test://memo-\(name)"), decoded: _DecodedImage(RGBAImage(width: 16, height: 16, pixels: pixels)))
            .frame(width: 8, height: 4)
    }
}

/// An image from a URL, memoized by its URL alone.
private struct RemoteRow: View, @MainActor Equatable {
    let url: URL
    let cache: URLImageCache
    let bodies: Bodies

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.url == rhs.url }

    var body: some View {
        bodies.count += 1
        return AsyncImage(url: url) { image in
            image.frame(width: 8, height: 4)
        } placeholder: {
            Text("waiting")
        }
        .urlImageCache(cache)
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
@Suite("A loaded image is served from the render memo")
struct ImageMemoTests {
    private func draw(_ app: HeadlessApp, at millis: Int64) {
        KittyGraphics.withSupport(true) { app.frame(atNanos: millis * 1_000_000) }
    }

    @Test("Served on later frames, its picture stays; gone, the picture goes; back, it is sent again")
    func servedImageStaysAndGoes() {
        let page = Page()
        let bodies = Bodies()
        let app = HeadlessApp(
            PageApp {
                VStack(spacing: 0) {
                    Text("tick \(page.tick)")
                    if page.isThere { PhotoRow(name: "harbour", bodies: bodies).equatable() }
                }
            }, width: 20, height: 8)
        app.recordsGraphics = true
        draw(app, at: 0)
        #expect(app.graphicsWritten.contains("a=t") || app.graphicsWritten.contains("a=T"), "the photo is a picture")

        // The first frames settle what the photo loaded with; from then on it
        // is served.
        for frame in 1...2 {
            page.tick = frame
            draw(app, at: Int64(frame) * 17)
        }
        app.clearGraphicsWritten()
        let drawn = bodies.count
        let photo = app.screen
        for frame in 3...5 {
            page.tick = frame
            draw(app, at: Int64(frame) * 17)
        }
        #expect(bodies.count == drawn, "the photo was served from the memo")
        #expect(Array(app.screen.dropFirst(2)) == Array(photo.dropFirst(2)), "and drawn as it was")
        #expect(!app.graphicsWritten.contains("a=d"), "nothing deleted the picture its cells name")
        #expect(!app.graphicsWritten.contains("a=t"), "nor sent it again")

        // The lifecycle lets it go as the frame ends, and the terminal is told
        // with the next frame's deletes.
        page.isThere = false
        draw(app, at: 200)
        draw(app, at: 217)
        #expect(app.graphicsWritten.contains("a=d"), "gone, its picture is given back")

        app.clearGraphicsWritten()
        page.isThere = true
        draw(app, at: 233)
        #expect(app.graphicsWritten.contains("a=t") || app.graphicsWritten.contains("a=T"), "back, it is sent again")
    }

    @Test("An image from a URL, once loaded, is served on later frames and stays")
    func servedRemoteImageStays() async {
        let cache = URLImageCache()
        let address = "tui-test://memo-remote/\(UUID().uuidString).png"
        cache.set(address, image: RGBAImage(width: 4, height: 4, pixels: Array(repeating: RGBA(r: 255, g: 0, b: 0), count: 16)))
        let page = Page()
        let bodies = Bodies()
        let app = HeadlessApp(
            PageApp {
                VStack(spacing: 0) {
                    Text("tick \(page.tick)")
                    RemoteRow(url: URL(string: address)!, cache: cache, bodies: bodies).equatable()
                }
            }, width: 20, height: 8)
        var millis: Int64 = 0
        for _ in 0..<12 where app.screen.contains(where: { $0.contains("waiting") }) || millis == 0 {
            page.tick += 1
            draw(app, at: millis)
            await finishStartedTasks(of: app.lifecycle)
            millis += 17
        }
        #expect(!app.screen.contains { $0.contains("waiting") }, "the image loaded")

        // A frame more to settle what it loaded with; from then on it is served.
        for _ in 0..<2 {
            page.tick += 1
            draw(app, at: millis)
            millis += 17
        }
        let drawn = bodies.count
        let photo = Array(app.screen.dropFirst(2))
        for _ in 0..<3 {
            page.tick += 1
            draw(app, at: millis)
            millis += 17
        }
        #expect(bodies.count == drawn, "the image was served from the memo")
        #expect(Array(app.screen.dropFirst(2)) == photo, "and drawn as it was")
    }
}
