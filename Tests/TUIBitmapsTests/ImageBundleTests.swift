//  🖥️ TUI — A Terminal UI framework for Swift
//  ImageBundleTests.swift
//
//  `Image(_:bundle:)` and its labelled and decorative forms: a named image is
//  a plain image file among the bundle's resources.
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
@testable import TUIView

@MainActor
@Suite("Named images in a bundle")
struct ImageBundleTests {

    @Test("A name finds the image file of that name, with or without its extension")
    func findsTheFile() throws {
        let fixture = try BitmapFixture(width: 4, height: 4)
        let bundle = try #require(Bundle(path: (fixture.path as NSString).deletingLastPathComponent))
        let found = URL(fileURLWithPath: fixture.path).resolvingSymlinksInPath().path

        func resolved(_ name: String) -> String {
            URL(fileURLWithPath: Image.resourcePath(named: name, in: bundle)).resolvingSymlinksInPath().path
        }
        #expect(resolved("fixture") == found)
        #expect(resolved("fixture.bmp") == found)
        #expect(Image.resourcePath(named: "missing", in: bundle) == "missing")
    }

    @Test("The labelled and decorative forms name the same image")
    func formsAgree() throws {
        let fixture = try BitmapFixture(width: 4, height: 4)
        let bundle = try #require(Bundle(path: (fixture.path as NSString).deletingLastPathComponent))
        let plain = Image("fixture", bundle: bundle)
        #expect(plain == Image("fixture", bundle: bundle, label: Text("A fixture")))
        #expect(plain == Image(decorative: "fixture", bundle: bundle))
        #expect(plain != Image("missing", bundle: bundle))
    }

    private func makeScaledCatalogBundle(
        names: [(String, (r: UInt8, g: UInt8, b: UInt8))], width: Int = 8, height: Int = 8
    ) throws -> (url: URL, bundle: Bundle) {
        let root = URL(fileURLWithPath: TestFiles.path)
            .appendingPathComponent("tui-scaled-catalog-\(UUID().uuidString)", isDirectory: true)
        let catalog = root.appendingPathComponent("Assets.xcassets", isDirectory: true)
        try FileManager.default.createDirectory(at: catalog, withIntermediateDirectories: true)
        for (name, color) in names {
            let imageset = catalog.appendingPathComponent("\(name).imageset", isDirectory: true)
            try FileManager.default.createDirectory(at: imageset, withIntermediateDirectories: true)
            let fixture = try BitmapFixture(width: width, height: height, left: color, right: color)
            defer { withExtendedLifetime(fixture) {} }
            let fileName = "\(name.lowercased())@2x.bmp"
            try FileManager.default.copyItem(
                at: URL(fileURLWithPath: fixture.path),
                to: imageset.appendingPathComponent(fileName))
            let contents = """
                {
                  "images": [
                    { "filename": "\(fileName)", "idiom": "universal", "scale": "2x" }
                  ],
                  "info": { "author": "xcode", "version": 1 }
                }
                """
            try Data(contents.utf8).write(to: imageset.appendingPathComponent("Contents.json"))
        }
        let bundle = try #require(Bundle(path: root.path))
        return (root, bundle)
    }

    private func renderFrame<V: View>(
        _ view: V, tui: TUIContext, cache: URLImageCache, width: Int = 8, height: Int = 4
    ) -> FrameBuffer {
        var environment = EnvironmentValues()
        environment.applyRuntimeServices(from: tui)
        environment.urlImageCache = cache
        let context = RenderContext(
            availableWidth: width, availableHeight: height, environment: environment, tuiContext: tui)
        tui.lifecycle.beginRenderPass()
        tui.stateStorage.beginRenderPass()
        let buffer = renderToBuffer(view, context: context)
        tui.lifecycle.endRenderPass()
        tui.stateStorage.endRenderPass()
        return buffer
    }

    @Test("Scaled asset-catalogue images store pixels in URLImageCache and reload cleanly after eviction", .drawsInTruecolor)
    func scaledCatalogImagesRespectCacheByteLimit() throws {
        let side = 8
        let oneImageBytes = side * side * 4
        let cache = URLImageCache(byteLimit: oneImageBytes * 2)
        let (root, bundle) = try makeScaledCatalogBundle(
            names: [
                ("One", (255, 0, 0)),
                ("Two", (0, 255, 0)),
                ("Three", (0, 0, 255)),
                ("Four", (255, 255, 0)),
            ],
            width: side, height: side)
        defer { try? FileManager.default.removeItem(at: root) }

        let oneFile = try #require(AssetCatalog.imageFile(named: "One", in: bundle, for: .light))
        let oneKey = try #require(PlatformImageLoader.cacheKey(forFile: oneFile.path, reducedBy: 1))
        let firstDecoded = AssetCatalog.decodedImage(for: oneFile)
        #expect(AssetCatalog.decodedImage(for: oneFile) === firstDecoded)
        #expect(firstDecoded.pointSizing == .scale(2))

        let tui = TUIContext()
        var firstOneLines: [String] = []
        for name in ["One", "Two", "Three", "Four"] {
            let buffer = renderFrame(Image(name, bundle: bundle).resizable(), tui: tui, cache: cache)
            #expect(!buffer.lines.joined().stripped.isEmpty, "image \(name) drew nothing")
            #expect(cache.byteCount <= cache.byteLimit)
            if name == "One" { firstOneLines = buffer.lines }
        }
        // Revisiting an evicted image reloads and draws it synchronously on the first frame.
        #expect(cache.entry(oneKey) == nil, "One should have been evicted from the 2-image cache")
        let reloaded = renderFrame(Image("One", bundle: bundle).resizable(), tui: tui, cache: cache)
        #expect(reloaded.lines == firstOneLines)
        #expect(reloaded.lines.joined().contains("255;0;0"))
        #expect(cache.byteCount <= cache.byteLimit)
        // Wrapper identity stays stable across cache churn.
        #expect(AssetCatalog.decodedImage(for: oneFile) === firstDecoded)
    }

    /// `Image(url.path)` asks the catalogue before it reads the file, so the names
    /// are as many as the files an app has shown. Each was kept, as missing.
    @Test("A name no catalogue has is not kept, however many are asked")
    func missingNamesAreNotKept() throws {
        let (root, bundle) = try makeScaledCatalogBundle(names: [("Held", (1, 2, 3))], width: 2, height: 2)
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(AssetCatalog.imageFile(named: "Held", in: bundle, for: .light) != nil)
        let before = AssetCatalog.cachedEntryCount
        for index in 0..<2_000 {
            #expect(AssetCatalog.imageFile(named: "/photos/\(index).png", in: bundle, for: .light) == nil)
            #expect(AssetCatalog.colorSet(named: "tint-\(index)", in: bundle) == nil)
        }
        // The table is the process's, so a test beside this one may add a set it
        // found; none adds thousands.
        #expect(AssetCatalog.cachedEntryCount - before < 100)
        #expect(AssetCatalog.imageFile(named: "Held", in: bundle, for: .light) != nil)
    }

    @Test("On-screen scaled asset-catalogue images stay drawn after URLImageCache eviction until disappear", .drawsInTruecolor)
    func onScreenScaledCatalogImagesStayPinnedAcrossEviction() throws {
        let side = 8
        let oneImageBytes = side * side * 4
        let cache = URLImageCache(byteLimit: oneImageBytes)
        let (root, bundle) = try makeScaledCatalogBundle(
            names: [
                ("Red", (255, 0, 0)),
                ("Blue", (0, 0, 255)),
            ],
            width: side, height: side)
        defer { try? FileManager.default.removeItem(at: root) }

        let redPath = try #require(AssetCatalog.imageFile(named: "Red", in: bundle, for: .light)?.path)
        let redKey = try #require(PlatformImageLoader.cacheKey(forFile: redPath, reducedBy: 1))

        let tui = TUIContext()
        let pair = HStack(spacing: 0) {
            Image("Red", bundle: bundle).resizable().frame(width: 4, height: 2)
            Image("Blue", bundle: bundle).resizable().frame(width: 4, height: 2)
        }

        let firstFrame = renderFrame(pair, tui: tui, cache: cache)
        let firstJoined = firstFrame.lines.joined()
        #expect(firstJoined.contains("255;0;0"))
        #expect(firstJoined.contains("0;0;255"))
        #expect(cache.entry(redKey) == nil, "Blue should have evicted Red from the 1-image cache")
        #expect(cache.byteCount <= cache.byteLimit)

        // Second frame: Red was evicted from URLImageCache by Blue, yet stays pinned while visible.
        let secondFrame = renderFrame(pair, tui: tui, cache: cache)
        #expect(secondFrame.lines == firstFrame.lines)

        // Disappearing releases the pins without crashing and keeps the cache bounded.
        _ = renderFrame(EmptyView(), tui: tui, cache: cache)
        #expect(cache.byteCount <= cache.byteLimit)
    }
}
